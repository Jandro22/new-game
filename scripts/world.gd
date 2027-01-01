class_name CampaignWorld
extends RoadTrip
## One world coordinate system, one player and one war clock.

const LOCAL_RANGE: float = 160.0
const LEAVE_RANGE: float = 225.0
const REMOTE_STEP: float = 60.0
const STANDOFF: float = 78.0
const EXIT_SPEED: float = 0.65
const PARK_SETTLE: float = 0.35
const SAVE_PATH: String = "user://world.save"

var depot: CampaignDepot
var depot_node: int
var encounter: Battle
var _depot_at: Vector2
var _datum: float
var _next_remote: float
var _finished: bool = false
var _parking: bool = false
var _parked_for: float = 0.0
var _dismounted: bool = false
var _parked_motion: Array[Vector3] = []


func _build() -> void:
	InputActions.register()
	if continent == null:
		continent = Continent.open()
	if war == null:
		war = War.start(SupplyNet.build(continent), 7)
		war.advance(BEGUN)
	depot_node = _choose_depot()
	target_override = depot_node
	_depot_at = war.net.nodes[depot_node].at
	_datum = continent.land.height(_depot_at)
	shared_war = true
	war.attacks_enabled = true
	player.weapon.spares = 6
	player.no_respawn = true
	super()
	_build_depot()


func _choose_depot() -> int:
	for node: int in range(Theatre.FACTIONS, war.bases.size()):
		if war.net.types[node] == Theatre.Type.DEPOT and war.bases[node].faction == 1:
			if not war.route(0, Journey.Ride.TRUCK, 0, node).is_empty():
				return node
	# Use a road-accessible enemy position if no enemy depot has formed yet.
	for node: int in range(Theatre.FACTIONS, war.bases.size()):
		if war.bases[node].faction == 1:
			if not war.route(0, Journey.Ride.TRUCK, 0, node).is_empty():
				return node
	return _pick_target()


func _build_depot() -> void:
	depot = CampaignDepot.new(player, projectiles)
	depot.name = "Depot"
	depot.layout_path = Skirmish.DEPOT_LAYOUT
	depot.squad_size = 16
	depot.rng_seed = 7
	depot.campaign_war = war
	depot.battle_finished.connect(_finish_encounter)
	add_child(depot)


func _set_land_origin(_stretch_index: int) -> void:
	landscape.origin = _depot_at
	landscape.position.y = -_datum
	landscape.foundation = _depot_at
	landscape.foundation_height = _datum - 0.1
	var last_leg: PackedVector3Array = landscape.roads.line(
		passage.chain.slice(passage.chain.size() - 2), landscape.origin
	)
	var end: Vector3 = last_leg[-1]
	if Vector2(end.x, end.z).length() > STANDOFF:
		landscape.approach_start = _depot_at + Vector2(end.x, end.z)
		landscape.approach_height = end.y


func _draw_line(stretch: int) -> void:
	super(stretch)
	var line: PackedVector3Array = driver.line
	for i: int in line.size():
		line[i].y -= _datum
	if stretch + _ends.size() == passage.chain.size() - 1:
		_extend_approach(line)
	driver.set_line(line, truck.position)


func _extend_approach(line: PackedVector3Array) -> void:
	var end: Vector3 = line[-1]
	var from: Vector2 = Vector2(end.x, end.z)
	if from.length() <= STANDOFF:
		return
	var gate: Vector2 = from.normalized() * STANDOFF
	var steps: int = ceili(from.distance_to(gate) / RoadShape.SPACING)
	for i: int in range(1, steps + 1):
		var at: Vector2 = from.lerp(gate, float(i) / steps)
		var height: float = lerpf(end.y, -0.1, from.distance_to(at) / (from.length() * 0.72))
		line.append(Vector3(at.x, height, at.y))
	_ends[-1] = line.size() - 1


func _recentre() -> void:
	# The depot and route share this fixed origin.
	pass


func _spawn_squad_riders() -> void:
	# Roster members appear only in their active encounter.
	pass


func _spawn_roadside_detail() -> void:
	pass


func _process(_delta: float) -> void:
	var anchor: Vector3 = player.position if seat < 0 else truck.position
	landscape.follow(anchor)
	if not _settled and landscape.is_ready(anchor):
		_settled = true
		truck.freeze = false
		if not _parked_motion.is_empty():
			truck.linear_velocity = _parked_motion[0]
			truck.angular_velocity = _parked_motion[1]
			_parked_motion.clear()
	if _settled and not player.is_physics_processing():
		player.set_physics_process(true)
	_show_status()


func _physics_process(delta: float) -> void:
	if _asleep:
		return
	war.advance(war.now + delta)
	if _settled:
		if seat == 0:
			_parking = false
			_parked_for = 0.0
			_steer_by_hand()
		elif not _dismounted:
			_drive_to_staging(delta)
		else:
			truck.throttle = 0.0
			truck.hand_brake = true
		_track()
	_update_encounter()


func _drive_to_staging(delta: float) -> void:
	if not _parking:
		driver.drive(truck)
		if _stretch + _ends.size() == passage.chain.size() - 1 and driver.metres_left() <= 20.0:
			_parking = true
		return
	truck.throttle = -1.0 if truck.speed() > 1.0 else 0.0
	truck.hand_brake = true
	if truck.linear_velocity.length() <= EXIT_SPEED and truck.angular_velocity.length() < 0.2:
		_parked_for += delta
	else:
		_parked_for = 0.0
	if _parked_for >= PARK_SETTLE:
		if seat < 0 or _try_dismount():
			_dismounted = true
			passage.progress = passage.times[-1]
			hud.say("Truck parked outside the depot. Approach on foot.", 8.0)


func _get_out() -> void:
	var driving: bool = seat == 0
	if _try_dismount():
		if driving:
			_dismounted = true
			truck.throttle = 0.0
			truck.hand_brake = true
	else:
		hud.say("Wait for the truck to stop and check that the exit is clear.", 3.0)


func _try_dismount() -> bool:
	if truck.linear_velocity.length() > EXIT_SPEED:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var excluded: Array[RID] = [player.get_rid()]
	for offset: Vector3 in [Vector3(2.5, 0, 2.0), Vector3(-2.5, 0, 2.0), Vector3(0, 0, 5.0)]:
		var side: Vector3 = truck.to_global(offset)
		var floor_ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			side + Vector3.UP * 1.4,
			side + Vector3.DOWN * 0.9,
			1,
			[truck.get_rid(), player.get_rid()]
		)
		var floor_hit: Dictionary = space.intersect_ray(floor_ray)
		if floor_hit.is_empty() or (floor_hit["normal"] as Vector3).y < 0.7:
			continue
		var foot: Vector3 = floor_hit["position"] + Vector3.UP * 0.05
		var space_check: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
		space_check.shape = player._capsule
		space_check.transform.origin = foot + Vector3.UP * player._capsule.height * 0.5
		space_check.collision_mask = player.collision_mask
		space_check.exclude = excluded
		if space.intersect_shape(space_check, 1).is_empty():
			seat = -1
			player.stand_up(foot)
			return true
	return false


func _update_encounter() -> void:
	var at: Vector2 = Vector2(player.position.x, player.position.z)
	if encounter == null and not _finished and at.length() < LOCAL_RANGE:
		var defender: War.Base = war.bases[depot_node]
		if defender.faction > 0 and defender.ledger != null and defender.ledger.fit_count() > 0:
			_start_encounter()
	if encounter == null:
		return
	depot.campaign_draining = at.length() > LEAVE_RANGE
	depot.mortars_enabled = not depot.campaign_draining
	if (
		depot._campaign_live
		and at.length() > LEAVE_RANGE
		and not projectiles._live.any(
			func(bullet: ProjectileWorld.Projectile) -> bool: return bullet.side >= 0
		)
		and depot._incoming_shells.is_empty()
	):
		depot.focus_campaign(false)
		_next_remote = war.now + REMOTE_STEP
	elif not depot._campaign_live and at.length() < LOCAL_RANGE:
		depot.focus_campaign(true)
	if not depot._campaign_live and war.now >= _next_remote:
		_next_remote = war.now + REMOTE_STEP
		if war.resolve_contact(encounter.from_node, encounter.node):
			_end_encounter()


func _start_encounter() -> void:
	encounter = Battle.new()
	encounter.node = depot_node
	encounter.from_node = 0
	encounter.attacker = war.bases[0].faction
	encounter.defender = war.bases[depot_node].faction
	encounter.attacker_ledger = war.bases[0].ledger
	encounter.defender_ledger = war.bases[depot_node].ledger
	war.local_engagement = Vector2i(0, depot_node)
	depot.battle = encounter


func _finish_encounter(attacker_won: bool, _summary: String) -> void:
	if attacker_won:
		war.capture(depot_node, encounter.attacker, encounter.from_node)
	war.sync_troops_stock(encounter.from_node)
	war.sync_troops_stock(depot_node)
	_end_encounter.call_deferred()


func _end_encounter() -> void:
	if encounter == null:
		return
	depot.focus_campaign(false)
	encounter = null
	depot.battle = null
	_finished = true
	war.local_engagement = Vector2i(-1, -1)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F5:
			hud.say("World saved." if save_game() == OK else "Could not save world.", 3.0)
			return
		if event.keycode == KEY_F9:
			hud.say("World loaded." if load_game() == OK else "Could not load world.", 3.0)
			return
	super(event)


func save_game(path_name: String = SAVE_PATH) -> Error:
	if _asleep:
		return ERR_BUSY
	var live: bool = depot._campaign_live
	for bot: Bot in depot.bots:
		depot.remember_bot(bot)
	var bullets: Array[Dictionary] = []
	for bullet: ProjectileWorld.Projectile in projectiles._live:
		(
			bullets
			. append(
				{
					"origin": bullet.origin,
					"position": bullet.position,
					"previous": bullet.previous,
					"velocity": bullet.velocity,
					"drag": bullet.drag,
					"mass": bullet.mass,
					"age": bullet.age,
					"player": bullet.shooter == player.get_rid(),
					"side": bullet.side,
				}
			)
		)
	var shells: Array[Dictionary] = []
	for shell: Dictionary in depot._incoming_shells:
		var values: Dictionary = shell.duplicate()
		values.erase("mesh")
		shells.append(values)
	var snapshot: Dictionary = (
		WorldSave
		. new()
		. pack(
			{
				"war": war,
				"depot": depot_node,
				"contact": encounter != null,
				"live": live,
				"finished": _finished,
				"remote": _next_remote,
				"progress": passage.progress,
				"owner": passage.start_owner,
				"chain": passage.chain,
				"times": passage.times,
				"seat": seat,
				"parking": _parking,
				"parked_for": _parked_for,
				"dismounted": _dismounted,
				"player": player.transform,
				"velocity": player.velocity,
				"health": player.health,
				"yaw": player.yaw,
				"pitch": player.pitch,
				"weapon": player.weapon,
				"truck": truck.transform,
				"linear": truck.linear_velocity if _parked_motion.is_empty() else _parked_motion[0],
				"angular":
				truck.angular_velocity if _parked_motion.is_empty() else _parked_motion[1],
				"gear": truck.gear,
				"rpm": truck.rpm,
				"fuel": truck.fuel_burnt,
				"brake": truck.hand_brake,
				"bullets": bullets,
				"shells": shells,
				"rng": depot.rng,
				"objectives": depot.objective_owner,
				"progress_by_objective": depot.objective_progress,
				"orders": depot.orders,
				"elapsed": depot.elapsed_time,
				"cooldowns": depot._mortar_cooldown,
				"cover_claims": depot.cover._claims,
				"withdrawn": depot._withdrawn,
			}
		)
	)
	if snapshot.is_empty():
		return ERR_INVALID_DATA
	var file: FileAccess = FileAccess.open(path_name + ".tmp", FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_var(snapshot)
	var error: Error = file.get_error()
	file.close()
	if error != OK:
		return error
	return DirAccess.rename_absolute(path_name + ".tmp", path_name)


func load_game(path_name: String = SAVE_PATH) -> Error:
	if _asleep:
		return ERR_BUSY
	var file: FileAccess = FileAccess.open(path_name, FileAccess.READ)
	if file == null:
		return FileAccess.get_open_error()
	var encoded: Variant = file.get_var(false)
	if not encoded is Dictionary:
		return ERR_INVALID_DATA
	var state: Dictionary = WorldSave.new().unpack(encoded)
	if not state.get("war") is War or state.get("depot") != depot_node:
		return ERR_INVALID_DATA
	if state["chain"].size() < 2 or state["chain"].size() != state["times"].size():
		return ERR_INVALID_DATA
	depot.focus_campaign(false)
	var restored: War = state["war"]
	restored.net = war.net
	war = restored
	depot.campaign_war = war
	passage.war = war
	passage.chain = state["chain"]
	passage.times = state["times"]
	passage.start_owner = state["owner"]
	passage.progress = state["progress"]
	_draw_line(int(passage.place().x))
	truck.transform = state["truck"]
	driver.set_line(driver.line, truck.position)
	truck.freeze = true
	_parked_motion.assign([state["linear"], state["angular"]])
	truck.gear = state["gear"]
	truck.rpm = state["rpm"]
	truck.fuel_burnt = state["fuel"]
	truck.hand_brake = state["brake"]
	truck._parked = Vector3.INF
	player.stand_up((state["player"] as Transform3D).origin)
	player.transform = state["player"]
	player.velocity = state["velocity"]
	player.health = state["health"]
	player.weapon = state["weapon"]
	seat = state["seat"]
	_parking = state["parking"]
	_parked_for = state["parked_for"]
	_dismounted = state["dismounted"]
	if seat >= 0:
		_take_seat(seat)
	player.yaw = state["yaw"]
	player.pitch = state["pitch"]
	_settled = false
	player.set_physics_process(false)
	player.reset_physics_interpolation()
	truck.reset_physics_interpolation()
	encounter = null
	depot.battle = null
	depot.result = ""
	depot._battle_committed = false
	_finished = state["finished"]
	_next_remote = state["remote"]
	if state["contact"]:
		_start_encounter()
		if state["live"]:
			depot.focus_campaign(true)
	depot.orders = state["orders"]
	depot.rng = state["rng"]
	depot.elapsed_time = state["elapsed"]
	depot._mortar_cooldown.assign(state["cooldowns"])
	depot._withdrawn.assign(state["withdrawn"])
	depot.cover._claims.assign(state["cover_claims"])
	depot.objective_owner.assign(state["objectives"])
	depot.objective_progress.assign(state["progress_by_objective"])
	for i: int in depot.objective_owner.size():
		depot._update_objective_marker(i)
	for shell: Dictionary in depot._incoming_shells:
		var mesh: Node = shell.get("mesh")
		if is_instance_valid(mesh):
			mesh.queue_free()
	depot._incoming_shells.assign(state["shells"])
	projectiles._live.clear()
	for values: Dictionary in state["bullets"]:
		var bullet: ProjectileWorld.Projectile = ProjectileWorld.Projectile.new()
		for key: String in values:
			if key != "player":
				bullet.set(key, values[key])
		bullet.shooter = player.get_rid() if values["player"] else RID()
		projectiles._live.append(bullet)
	return OK
