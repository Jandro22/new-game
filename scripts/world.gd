class_name CampaignWorld
extends RoadTrip
## One world coordinate system, one player and one war clock.

const LOCAL_RANGE: float = 270.0
const LEAVE_RANGE: float = 330.0
const DISTANT_RANGE: float = 480.0
const SITE_RANGE: float = 700.0
const EXIT_SPEED: float = 0.65
const PARK_SETTLE: float = 0.35
const ASSAULT_DELAY: float = 25.0
## The truck stops this far short of a settlement's middle, behind the attackers' start.
const STAGING_DISTANCE: float = 138.0
const SAVE_PATH: String = "user://world-v2.save"

var depot: CampaignDepot
var depot_node: int
var encounter: Battle
var deployment: Battle
var player_record: Ledger.Entry
## Who rode in with the player, and so whose leader the player follows.
var squad_ids: PackedInt64Array = []
var guide: FieldGuide
var air: AirPresence
var sites: CampaignSites
var site_node: int = -1
var _abandoned: Array[Truck] = []
var _site_sign: Label3D
var _map: CampaignMap
var _origin: Vector2
var _landing_departure: Vector3 = Vector3.INF
var _sky: SkyClock = SkyClock.new()
var _road_life: RoadLife
var _datum: float
var _parking: bool = false
var _parked_for: float = 0.0
var _dismounted: bool = false
var _distant: DistantEncounter = DistantEncounter.new()
var _distant_operation: Battle
var _parked_motion: Array[Vector3] = []


func _build() -> void:
	if not ClassDB.class_exists(&"BotCombatCore"):
		push_error(
			"The campaign requires BotCombatCore. Run tools/build-bot-core.ps1 and import the project."
		)
		get_tree().quit(1)
		return
	InputActions.register()
	if continent == null:
		continent = Continent.open()
	if war == null:
		war = War.start(SupplyNet.build(continent), 7)
		var deployment_truck: War.Vehicle = war._nearest_idle(0, Journey.Ride.TRUCK, 0)
		if deployment_truck != null:
			deployment_truck.state = War.State.ABOARD
		war.advance(BEGUN)
		if deployment_truck != null:
			deployment_truck.state = War.State.IDLE
	depot_node = _choose_depot()
	target_override = depot_node
	_origin = war.net.nodes[0].at
	sites = CampaignSites.new(continent, war.net)
	_datum = sites.pads[0].z
	shared_war = true
	war.attacks_enabled = true
	war.use_intel = true
	deployment = CampaignDeployment.muster(war, depot_node)
	for faction: int in Theatre.FACTIONS:
		Battle.plan_front(war, faction)
	_enlist_player()
	player.no_respawn = true
	player.incapacitated.connect(_on_player_death)
	seat = -1
	super()
	if deployment != null and deployment.vehicle != null:
		passage.ignore_vehicle_id = deployment.vehicle.id
	_show_site(0)
	_start_at_landing()
	_map = CampaignMap.new()
	_map.war = war
	_map.destination_requested.connect(_route_to)
	add_child(_map)
	guide = FieldGuide.new(self)
	add_child(guide)
	air = AirPresence.new(self)
	add_child(air)
	_map.wing = air.wing
	war.captured.connect(_on_site_captured)
	_road_life = RoadLife.new(self)
	add_child(_road_life)


## Begin inside the friendly landing area, with the squad's truck waiting nearby.
func _start_at_landing() -> void:
	var start: Vector3 = depot.spawn_of(Skirmish.RED)
	var first: Vector3 = driver.line[0]
	var forward: Vector3 = MovementModel.horizontal(first - start).normalized()
	if forward.is_zero_approx():
		forward = Vector3.FORWARD
	var pickup: Vector3 = start + forward * 8.0
	truck.transform = Transform3D(Basis.looking_at(forward), pickup + Vector3.UP * 0.35)
	truck.reset_physics_interpolation()
	_landing_departure = pickup
	_draw_line(0)
	player.position = start + forward.cross(Vector3.UP) * 3.0 + Vector3.UP * 0.1
	player.spawn_point = player.position
	player.yaw = atan2(-forward.x, -forward.z)
	player.set_physics_process(false)
	hud.radio.notice("Landing zone. Board your truck with F when you're ready.", 8.0)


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


func _show_site(node: int) -> void:
	if node == site_node:
		return
	if depot != null:
		depot.set_physics_process(false)
		if projectiles.passed.is_connected(depot._on_passed):
			projectiles.passed.disconnect(depot._on_passed)
		remove_child(depot)
		depot.queue_free()
	site_node = node
	depot = CampaignDepot.new(player, projectiles)
	depot.name = "Site%d" % node
	depot.layout_path = CampaignSites.LAYOUTS[war.net.types[node] + 1]
	depot.site_offset = sites.centre(node, _origin, _datum)
	# The attacked side of the settlement (+Z) faces the road from Blue's landing zone.
	depot.site_turn = AirForce.site_turn(war.net, node)
	depot.squad_size = 16
	depot.assault.delay = ASSAULT_DELAY
	depot.rng_seed = 7 + node
	depot.campaign_war = war
	depot.battle_finished.connect(_finish_encounter)
	depot.player_weapon_changed.connect(func(taken: Weapon) -> void: player_record.weapon = taken)
	add_child(depot)
	Scars.restore(depot, war, node, landscape.origin)
	if not projectiles.cratered.is_connected(_on_cratered):
		projectiles.cratered.connect(_on_cratered)
		landscape.set_craters(war.craters)
	_site_sign = Label3D.new()
	_site_sign.position = depot.site_offset + Vector3(0, 6, 0)
	_site_sign.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# The HUD names the site; a sign the size of a house only got in the way.
	_site_sign.visible = false
	_site_sign.pixel_size = 0.09
	_site_sign.font_size = 32
	depot.add_child(_site_sign)
	_update_site_sign()


## Remembers a new hole and re-shapes the land around it.
func _on_cratered(at: Vector3, radius: float) -> void:
	var globe: Vector2 = landscape.origin + Vector2(at.x, at.z)
	war.craters.append(Vector3(globe.x, globe.y, radius))
	if war.craters.size() > Craters.MOST:
		war.craters.remove_at(0)
	landscape.set_craters(war.craters, globe)


## A point of the sky, given as map x, z and height above the ground, in scene space.
func air_position(at: Vector3) -> Vector3:
	var globe := Vector2(at.x, at.y)
	var ground: float = maxf(continent.land.height(globe), 1.35)
	var local: Vector2 = globe - _origin
	return Vector3(local.x, ground - _datum + at.z, local.y)


## The map x, z under a point in scene space.
func map_position(at: Vector3) -> Vector2:
	return _origin + Vector2(at.x, at.z)


func _update_site_sign() -> void:
	var faction: int = war.bases[site_node].faction
	var holder: String = Theatre.NAMES[faction] if faction >= 0 else "Neutral"
	_site_sign.text = "%s  |  %s" % [war.net.name_of(site_node).capitalize(), holder]
	if encounter != null:
		_site_sign.text += "  |  Under attack"


func _set_land_origin(_stretch_index: int) -> void:
	landscape.origin = _origin
	landscape.position.y = -_datum
	landscape.roads.set_pads(sites.pads)
	landscape.approach_start = Vector2.INF
	landscape.approach_end = Vector3.INF
	var last_leg: PackedVector3Array = landscape.roads.line(
		passage.chain.slice(passage.chain.size() - 2), landscape.origin
	)
	var end: Vector3 = last_leg[-1]
	var target: Vector4 = sites.pads[depot_node]
	var target_local := Vector2(target.x, target.y) - _origin
	if (
		passage.target == depot_node
		and Vector2(end.x, end.z).distance_to(target_local) > target.w - 2.0
	):
		landscape.approach_start = _origin + Vector2(end.x, end.z)
		landscape.approach_height = end.y
		landscape.approach_end = Vector3(target.x, target.z - 0.1, target.y)


func _draw_line(stretch: int) -> void:
	super(stretch)
	var line: PackedVector3Array = driver.line
	for i: int in line.size():
		line[i].y -= _datum
	if stretch == 0 and _landing_departure.is_finite():
		var first: Vector3 = line[0]
		var count: int = maxi(ceili(_landing_departure.distance_to(first) / RoadShape.SPACING), 1)
		var approach: PackedVector3Array = []
		for i: int in count:
			approach.append(_landing_departure.lerp(first, float(i) / count))
		approach.append_array(line)
		line = approach
		for i: int in _ends.size():
			_ends[i] += count
	if stretch + _ends.size() == passage.chain.size() - 1:
		_extend_approach(line)
	if stretch + _ends.size() == passage.chain.size() - 1:
		_stop_short(line)
	driver.set_line(line, truck.position)


## Settlements are built where the road ends, so the ride ends before it gets there.
func _stop_short(line: PackedVector3Array) -> void:
	var centre: Vector3 = sites.centre(passage.target, _origin, _datum)
	var middle := Vector2(centre.x, centre.z)
	while line.size() > 8:
		var end: Vector3 = line[line.size() - 1]
		if Vector2(end.x, end.z).distance_to(middle) >= STAGING_DISTANCE:
			break
		line.remove_at(line.size() - 1)
	for i: int in _ends.size():
		_ends[i] = mini(_ends[i], line.size() - 1)


func _extend_approach(line: PackedVector3Array) -> void:
	var end: Vector3 = line[-1]
	var centre: Vector3 = sites.centre(passage.target, _origin, _datum)
	var from: Vector2 = Vector2(end.x - centre.x, end.z - centre.z)
	var standoff: float = sites.pads[passage.target].w - 2.0
	if from.length() <= standoff:
		return
	var gate: Vector2 = from.normalized() * standoff
	var steps: int = ceili(from.distance_to(gate) / RoadShape.SPACING)
	for i: int in range(1, steps + 1):
		var at: Vector2 = from.lerp(gate, float(i) / steps)
		var height: float = lerpf(
			end.y, centre.y - 0.1, from.distance_to(at) / (from.length() * 0.72)
		)
		line.append(Vector3(centre.x + at.x, height, centre.z + at.y))
	_ends[-1] = line.size() - 1


func _recentre() -> void:
	# The depot and route share this fixed origin.
	pass


func _enlist_player() -> void:
	player_record = Ledger.Entry.new()
	war._register_soldier(player_record)
	Loadout.fit_sidearm(player_record.weapon)
	player.weapon = player_record.weapon


func _spawn_squad_riders(saved_ids: PackedInt64Array = PackedInt64Array()) -> void:
	if deployment == null or (saved_ids.is_empty() and deployment.phase != Battle.Phase.APPROACH):
		return
	for entry: Ledger.Entry in deployment.attacker_ledger.entries:
		if _riders.size() >= 6:
			break
		if not entry.is_fit() or (not saved_ids.is_empty() and entry.id not in saved_ids):
			continue
		var slot: int = _riders.size()
		var rider: Soldier = Soldier.new()
		rider.record = entry
		rider.tint = Theatre.COLORS[0]
		rider.armed = true
		rider.can_go_down = true
		rider.position = Vector3(
			-0.65 if slot % 2 == 0 else 0.65, 1.35, 2.7 - floorf(slot / 2.0) * 1.22
		)
		rider.rotation.y = PI * 0.5 if slot % 2 == 0 else -PI * 0.5
		rider.set_seated(true)
		truck.add_child(rider)
		_riders.append(rider)
		if entry.id not in squad_ids:
			squad_ids.append(entry.id)


func riders() -> Array[Soldier]:
	return _riders


func dismounted() -> bool:
	return _dismounted


func _dismount_squad() -> void:
	for index: int in _riders.size():
		var rider: Soldier = _riders[index]
		var entry: Ledger.Entry = rider.record
		var out: Vector3 = truck.to_global(
			Vector3(3.0 + (index % 2) * 1.5, 0.0, 2.0 + floorf(index / 2.0))
		)
		var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			out + Vector3.UP * 2.0, out - Vector3.UP * 2.0, 1, [truck.get_rid(), player.get_rid()]
		)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
		if not hit.is_empty() and deployment != null:
			entry.position = hit["position"]
			entry.facing = truck.rotation.y + PI
			entry.pose_site = deployment.node
			entry.has_pose = true
		truck.remove_child(rider)
		rider.queue_free()
	_riders.clear()


func _on_player_death() -> void:
	player_record.health = 0.0
	player_record.health_state = Ledger.HealthState.DEAD
	hud.radio.say("man_down", true)


func _redeploy() -> void:
	if player.is_alive() or _asleep:
		return
	_release_distant()
	var target: int = _choose_depot()
	var replacement: Passage = Passage.plan(war, continent, 0, 0, target)
	if replacement == null:
		hud.radio.notice("No open road from Blue's landing zone.", 5.0)
		return
	if encounter != null:
		_release_encounter(true)
	for rider: Soldier in _riders:
		rider.queue_free()
	_riders.clear()
	squad_ids.clear()
	guide.leader = SquadLeader.new()
	truck.hand_brake = true
	truck.throttle = 0.0
	_abandoned.append(truck)
	player.stand_up(player.position)
	truck = Truck.new()
	truck.passengers = Truck.SEATS
	truck.freeze = true
	add_child(truck)
	passage = replacement
	_landing_departure = Vector3.INF
	deployment = CampaignDeployment.muster(war, target)
	_parking = false
	_dismounted = false
	_parked_for = 0.0
	_go_to_passage()
	player.spawn_point = truck.position
	_enlist_player()
	player.revive()
	_take_seat(1)
	_spawn_squad_riders()
	hud.radio.say("replacement")


func _spawn_roadside_detail() -> void:
	pass


func _process(delta: float) -> void:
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
	var globe: Vector2 = _origin + Vector2(anchor.x, anchor.z)
	var wetness: float = clampf(continent.land.field_at(continent.land.rain, globe) / 2.4, 0.0, 1.0)
	_sky.update(delta, war, projectiles, self, globe, _datum + anchor.y, wetness)
	_show_status()


func _physics_process(delta: float) -> void:
	if _asleep:
		return
	player_record.health = player.health
	war.advance(war.now + delta)
	if hud.choosing and hud.road_decision:
		truck.throttle = 0.0
		truck.hand_brake = true
		return
	if _road_dismount_pending:
		_finish_road_dismount()
		return
	truck.player_drives = seat == 0
	if truck.harm.news != "":
		if seat >= 0:
			hud.radio.notice(truck.harm.news, 4.0)
		truck.harm.news = ""
	if truck.immobile() and seat >= 0:
		_bail_out()
	if _settled:
		if seat == 0:
			_parking = false
			_parked_for = 0.0
			_steer_by_hand()
		elif not _dismounted and (seat >= 0 or _parking):
			_drive_to_staging(delta)
		else:
			truck.throttle = 0.0
			truck.hand_brake = true
		_track()
	_update_encounter(delta)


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
			_dismount_squad()
			passage.progress = passage.times[-1]
			hud.radio.say("dismount")


## A knocked-out truck is left where it stops, and the squad goes on foot.
func _bail_out() -> void:
	if not _try_dismount():
		return
	hud.radio.notice("The truck has had it. Bail out!", 5.0)
	if not _dismounted:
		_dismounted = true
		_dismount_squad()


func _get_out() -> void:
	var driving: bool = seat == 0
	if _try_dismount():
		if driving:
			_dismounted = true
			truck.throttle = 0.0
			truck.hand_brake = true
	else:
		hud.radio.say("blocked")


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


func _sleep(seconds: float) -> void:
	if _road_life != null and not _road_life._party.is_empty():
		hud.radio.notice("Enemy patrol nearby. Stay awake.", 4.0)
		return
	_release_distant()
	if encounter != null:
		if _combat_in_flight():
			hud.radio.say("no_sleep")
			return
		_release_encounter(true)
	await super(seconds)
	if passage.has_arrived() and seat >= 0:
		_parking = true


func _passage_woke(why: Passage.Wake) -> void:
	super(why)
	if why == Passage.Wake.CONVOY_HALTED and passage.ignore_vehicle_id >= 0:
		var vehicle: War.Vehicle = war.vehicles[passage.ignore_vehicle_id]
		if vehicle.state == War.State.LOST:
			truck.damage(100.0)
	if passage.contact_vehicle_id >= 0:
		_road_life._noticed_convoys[passage.contact_vehicle_id] = true
	if why == Passage.Wake.AMBUSH_CONTACT and passage.contact_patrol != null:
		_road_life._materialize_patrol(passage.contact_patrol)


func _update_encounter(delta: float = 0.0) -> void:
	var at: Vector2 = Vector2(player.position.x, player.position.z)
	var globe: Vector2 = _origin + at
	if encounter != null:
		var centre: Vector3 = depot.site_offset
		var distance: float = at.distance_to(Vector2(centre.x, centre.z))
		if encounter.phase != Battle.Phase.FIGHT:
			_release_encounter(false)
		else:
			depot.campaign_draining = distance > LEAVE_RANGE
			depot.mortars_enabled = not depot.campaign_draining
			if distance <= LEAVE_RANGE or _combat_in_flight():
				return
			_release_encounter(true)
	var node: int = sites.nearest(globe, SITE_RANGE)
	if node < 0:
		_release_distant()
		depot.clear_garrison()
		return
	_show_site(node)
	var pad: Vector4 = sites.pads[node]
	var distance: float = globe.distance_to(Vector2(pad.x, pad.y))
	var contact: Battle
	for operation: Battle in war.operations.values():
		if operation.node == node and operation.phase == Battle.Phase.FIGHT:
			contact = operation
			break
	if contact == null or distance > DISTANT_RANGE:
		_release_distant()
	elif distance <= LOCAL_RANGE and (contact != deployment or _riders.is_empty()):
		_release_distant()
		_focus_encounter(contact)
	elif contact != deployment or _riders.is_empty():
		if _distant_operation != contact:
			_release_distant()
			_distant_operation = contact
		war.local_engagement = Vector2i(contact.from_node, contact.node)
		_distant.advance(contact, depot, war, delta)
	if encounter == null:
		depot.show_garrison(war.bases[node], contact == null and distance <= LOCAL_RANGE)
	_update_site_sign()


func _release_distant() -> void:
	if _distant_operation == null:
		return
	_distant_operation = null
	_distant.reset()
	if encounter == null:
		war.local_engagement = Vector2i(-1, -1)


func _combat_in_flight() -> bool:
	return (
		not depot._incoming_shells.is_empty()
		or not projectiles.grenades.live.is_empty()
		or projectiles._live.any(
			func(bullet: ProjectileWorld.Projectile) -> bool: return bullet.side >= 0
		)
	)


func _focus_encounter(operation: Battle) -> void:
	depot.clear_garrison()
	encounter = operation
	war.local_engagement = Vector2i(operation.from_node, operation.node)
	depot.battle = operation
	depot.player_team = (
		Skirmish.BLUE
		if operation.attacker == 0
		else (Skirmish.RED if operation.defender == 0 else -1)
	)
	depot.result = ""
	depot._battle_committed = false
	depot.campaign_draining = false
	depot.mortars_enabled = true
	depot.restore_encounter(operation.runtime)
	depot.focus_campaign(true)
	if operation.runtime.has("orders"):
		var previous: SquadOrders = operation.runtime["orders"]
		depot.orders.restore_progress(previous)
	_update_site_sign()


func _finish_encounter(attacker_won: bool, _summary: String) -> void:
	if encounter == null:
		return
	encounter.finish(war, attacker_won)
	_release_encounter.call_deferred(false)


func _release_encounter(remember: bool) -> void:
	if encounter == null:
		return
	if remember:
		encounter.runtime = depot.encounter_state()
	depot.focus_campaign(false)
	depot.battle = null
	depot.clear_shells()
	encounter = null
	war.local_engagement = Vector2i(-1, -1)
	_update_site_sign()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F3:
			_redeploy()
			return
		if event.keycode == KEY_F2:
			_map.toggle()
			return
		if event.keycode == KEY_F5:
			hud.radio.notice("World saved." if save_game() == OK else "Could not save world.", 3.0)
			return
		if event.keycode == KEY_F9:
			hud.radio.notice("World loaded." if load_game() == OK else "Could not load world.", 3.0)
			return
	super(event)


func _on_site_captured(_node: int, _faction: int) -> void:
	_map.refresh()


func _route_to(node: int) -> void:
	if not _riders.is_empty():
		hud.radio.say("assigned")
		return
	var at: Vector2 = _origin + Vector2(truck.position.x, truck.position.z)
	var source: int = sites.nearest(at, 220.0)
	if source < 0:
		hud.radio.say("no_base")
		return
	var planned: Passage = Passage.plan(war, continent, 0, source, node)
	if planned == null or planned.chain.size() < 2:
		hud.radio.say("no_route")
		return
	planned.progress = 0.0
	passage = planned
	_landing_departure = Vector3.INF
	_parking = false
	_parked_for = 0.0
	_dismounted = false
	_draw_line(0)
	hud.radio.say("route_set")


func save_game(path_name: String = SAVE_PATH) -> Error:
	if _asleep:
		return ERR_BUSY
	if encounter != null:
		encounter.runtime = depot.encounter_state()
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
					"cracked": bullet.cracked,
				}
			)
		)
	var shells: Array[Dictionary] = []
	for shell: Dictionary in depot._incoming_shells:
		var values: Dictionary = shell.duplicate()
		values.erase("mesh")
		shells.append(values)
	var parked: Array[Transform3D] = []
	var wrecks: Array = []
	for vehicle: Truck in _abandoned:
		parked.append(vehicle.transform)
		wrecks.append([vehicle.integrity, vehicle.harm.snapshot(vehicle)])
	var riders: PackedInt64Array = []
	for rider: Soldier in _riders:
		riders.append(rider.soldier_id())
	var snapshot: Dictionary = (
		WorldSave
		. new()
		. pack(
			{
				"war": war,
				"player_id": player_record.id,
				"deployment": deployment.id if deployment != null else -1,
				"abandoned": parked,
				"wrecks": wrecks,
				"riders": riders,
				"squad": squad_ids,
				"depot": depot_node,
				"origin": _origin,
				"datum": _datum,
				"landing_departure": _landing_departure,
				"site": site_node,
				"contact": encounter.id if encounter != null else -1,
				"progress": passage.progress,
				"owner": passage.start_owner,
				"target": passage.target,
				"chain": passage.chain,
				"times": passage.times,
				"points": passage.points,
				"ignore_vehicle_id": passage.ignore_vehicle_id,
				"seat": seat,
				"parking": _parking,
				"parked_for": _parked_for,
				"dismounted": _dismounted,
				"player": player.transform,
				"velocity": player.velocity,
				"health": player.health,
				"condition": player.condition.snapshot(),
				"prone": player.prone,
				"crouched": player.crouched,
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
				"integrity": truck.integrity,
				"harm": truck.harm.snapshot(truck),
				"bullets": bullets,
				"shells": shells,
				"grenades": depot.projectiles.grenades.live,
				"rng": depot.rng,
				"objectives": depot.objective_owner,
				"progress_by_objective": depot.objective_progress,
				"orders": depot.orders,
				"elapsed": depot.elapsed_time,
				"support": depot.fire_support.snapshot(),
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
	depot.clear_garrison()
	_release_distant()
	var restored: War = state["war"]
	restored.net = war.net
	war = restored
	_map.war = war
	war.captured.connect(_on_site_captured)
	depot.campaign_war = war
	passage.war = war
	air.rebuild()
	_map.wing = air.wing
	passage.chain = state["chain"]
	passage.times = state["times"]
	passage.points = state.get("points", PackedVector2Array())
	passage.ignore_vehicle_id = state.get("ignore_vehicle_id", -1)
	if passage.points.size() != passage.chain.size():
		passage.points.clear()
		for point: int in passage.chain:
			passage.points.append(continent.land.point_of(point))
	passage.start_owner = state["owner"]
	passage.target = state["target"]
	passage.progress = state["progress"]
	# Earlier saves used the destination depot as their fixed scene origin.
	_origin = state.get("origin", war.net.nodes[depot_node].at)
	_datum = state.get("datum", sites.pads[depot_node].z)
	landscape.move_to(_origin)
	_set_land_origin(int(passage.place().x))
	_landing_departure = state.get("landing_departure", Vector3.INF)
	_draw_line(int(passage.place().x))
	truck.transform = state["truck"]
	driver.set_line(driver.line, truck.position)
	truck.freeze = true
	_parked_motion.assign([state["linear"], state["angular"]])
	truck.gear = state["gear"]
	truck.rpm = state["rpm"]
	truck.fuel_burnt = state["fuel"]
	truck.integrity = state.get("integrity", 100.0)
	truck.harm.restore(truck, state.get("harm", {}))
	truck.hand_brake = state["brake"]
	truck._parked = Vector3.INF
	player.stand_up((state["player"] as Transform3D).origin)
	player.transform = state["player"]
	player.velocity = state["velocity"]
	player.health = state["health"]
	player.condition.restore(state.get("condition", {}))
	player_record = war.soldiers.get(state.get("player_id", -1))
	if player_record == null:
		_enlist_player()
		player_record.weapon = state["weapon"]
	player.weapon = player_record.weapon
	player.collision_layer = (1 | BotWorldQueries.DYNAMIC_LAYER) if player.is_alive() else 0
	deployment = war.operations.get(state.get("deployment", -1))
	for rider: Soldier in _riders:
		truck.remove_child(rider)
		rider.queue_free()
	_riders.clear()
	squad_ids = state.get("squad", PackedInt64Array())
	guide.leader = SquadLeader.new()
	for vehicle: Truck in _abandoned:
		vehicle.queue_free()
	_abandoned.clear()
	for placement: Transform3D in state.get("abandoned", []):
		var parked: Truck = Truck.new()
		parked.transform = placement
		parked.freeze = true
		add_child(parked)
		_abandoned.append(parked)
		var wrecks: Array = state.get("wrecks", [])
		if _abandoned.size() <= wrecks.size():
			var left: Array = wrecks[_abandoned.size() - 1]
			parked.harm.restore(parked, left[1])
			parked.damage(100.0 - left[0])
	_road_life.clear()
	seat = state["seat"]
	_parking = state["parking"]
	_parked_for = state["parked_for"]
	if not _dismounted:
		_spawn_squad_riders(state.get("riders", PackedInt64Array()))
	_dismounted = state["dismounted"]
	if seat >= 0:
		_take_seat(seat)
	player.yaw = state["yaw"]
	player.pitch = state["pitch"]
	if seat < 0:
		player.restore_pose(state.get("prone", false), state.get("crouched", false))
	_settled = false
	player.set_physics_process(false)
	player.reset_physics_interpolation()
	truck.reset_physics_interpolation()
	encounter = null
	depot.battle = null
	depot.result = ""
	depot._battle_committed = false
	# The site is built afresh, so that its damage and what lies on it match the save.
	site_node = -1
	_show_site(state["site"])
	landscape.set_craters(war.craters)
	war.local_engagement = Vector2i(-1, -1)
	var operation: Battle = war.operations.get(state["contact"])
	if operation != null:
		_focus_encounter(operation)
	depot.orders = state["orders"]
	depot.orders.ensure_command()
	depot.rng = state["rng"]
	depot.elapsed_time = state["elapsed"]
	depot.fire_support.restore(state.get("support", {}))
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
	depot.projectiles.grenades.restore(state.get("grenades", []))
	projectiles._live.clear()
	for values: Dictionary in state["bullets"]:
		var bullet: ProjectileWorld.Projectile = ProjectileWorld.Projectile.new()
		for key: String in values:
			if key != "player":
				bullet.set(key, values[key])
		bullet.shooter = player.get_rid() if values["player"] else RID()
		projectiles._live.append(bullet)
	return OK
