class_name Skirmish
extends Arena

signal shell_burst(at: Vector3, kind: Ordnance.Kind)
signal battle_finished(attacker_won: bool, summary: String)

const BLUE: int = 0
const RED: int = 1
const SQUAD_SIZE: int = 4
const MAGAZINES: int = 6
const STORE: int = 24
const LOOT_RANGE: float = 1.6
const SHARE_RANGE: float = 3.0
const STORE_RANGE: float = 4.0
const RESCUE_RANGE: float = 20.0
const WITHDRAWN_TIME: float = 20.0
const BREAK_TIME: float = 8.0
const LAYOUT: String = "res://assets/layouts/skirmish.layout"
const DEPOT_LAYOUT: String = "res://assets/layouts/drafts/depot.layout"
const TINTS: Array[Color] = [Color(0.18, 0.32, 0.62), Color(0.62, 0.2, 0.16)]
const HEARTENING_RANGE: float = 12.0
const MORTAR_RANGE: float = 420.0
const MORTAR_BOMBS: int = 4
const WALL_LAYER: int = 1
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var rng_seed: int = 0
var cover: CoverField = CoverField.new()
var bots: Array[Bot] = []
var layout_path: String = LAYOUT
var objectives: Array[Layout.Objective] = []
var objective_owner: Array[int] = []
var objective_progress: Array[float] = []
var defender_team: int = -1
var orders: SquadOrders = SquadOrders.new()
var cover_offered: int = 0
var cover_checked: bool = false
var store: Array[int] = [STORE, STORE]
var result: String = ""
var shots_fired: Array[int] = [0, 0]
var casualties_count: Array[int] = [0, 0]
var rifle_casualties: Array[int] = [0, 0]
var mortar_casualties: Array[int] = [0, 0]
var killed_count: Array[int] = [0, 0]
var wounded_count: Array[int] = [0, 0]
var pinned_time: Array[float] = [0.0, 0.0]
var active_time: Array[float] = [0.0, 0.0]
var quiet_time: float = 0.0
var assault: Assault = Assault.new()
var elapsed_time: float = 0.0
var squad_size: int = SQUAD_SIZE

var mortars_enabled: bool = true
var fire_support: FieldSupport = FieldSupport.new()
var mortar_bombs: Array[int] = [MORTAR_BOMBS, MORTAR_BOMBS]
var battle: Battle = null
var campaign_war: War
var site_offset: Vector3
## Quarter turns of the layout, so that attackers come in from the road.
var site_turn: int = 0
var stands: Array[Layout.Stand] = []
var player_team: int = BLUE
var campaign_draining: bool = false
var world_queries: BotWorldQueries = BotWorldQueries.new()
var _callout_next: Dictionary[Vector2i, float] = {}
var _incoming_shells: Array[Dictionary] = []
var _last_hit_by_mortar: Dictionary[int, bool] = {}
var _flash_meshes: Array[Dictionary] = []
var _shots_this_tick: int = 0
var _launch_sound: AudioStreamWAV = Ordnance.make_launch_sound()
var _whistle_sound: AudioStreamWAV = Ordnance.make_whistle_sound()

var _battle_committed: bool = false
var _instances: BotInstances = BotInstances.new()
var _neighbours: SkirmishNeighbours = SkirmishNeighbours.new()
var _region: NavigationRegion3D = NavigationRegion3D.new()
var _spawns: Array[Vector3] = []
var _banner: Label = Label.new()
var _break_left: float = 0.0
var _withdrawn: Array[float] = [0.0, 0.0]
var _bot_ledger_ids: Dictionary[int, int] = {}
var _att_wave_queue: Array[Ledger.Entry] = []
var _def_wave_queue: Array[Ledger.Entry] = []
var _facts_label: Label
var _objective_markers: Array[MeshInstance3D] = []
var _layout_routes: Dictionary[String, Array] = {}


func _ready() -> void:
	if campaign_war == null:
		super()
	else:
		_build()
		set_physics_process(false)


func _build() -> void:
	if rng_seed == 0:
		rng.randomize()
	else:
		rng.seed = rng_seed
	_region.name = "Ground"
	add_child(_region)
	_solids = _region
	var kit: Kit = Kit.load_file()
	var layout: Layout = Layout.load_file(layout_path, kit)
	for problem: String in layout.errors:
		push_error("%s %s" % [layout_path, problem])
	layout.rotate_quarters(site_turn)
	layout.translate(site_offset)
	_spawns = layout.spawns
	defender_team = layout.defender
	objectives = layout.objectives
	_layout_routes = layout.routes
	objective_owner.clear()
	objective_progress.clear()
	for _obj: Layout.Objective in objectives:
		objective_owner.append(defender_team if defender_team >= 0 else RED)
		objective_progress.append(0.0)
	_build_ground(layout.ground, site_offset)
	_build_layout(layout, kit, cover)
	for road: PackedVector3Array in layout.roads:
		SiteSkin.road(self, road[0], road[1])
	for track: PackedVector3Array in layout.tracks:
		SiteSkin.track(self, track[0], track[1])
	for runway: PackedVector3Array in layout.runways:
		SiteSkin.runway(self, runway[0], runway[1])
	stands = layout.stands
	if campaign_war != null and not layout.roads.is_empty():
		# The land itself shows through: a settlement has no floor of its own.
		(_region.get_child(0).get_child(0) as MeshInstance3D).hide()
	world_queries.setup(_region, site_offset, layout.ground)
	if campaign_war == null:
		projectiles.active_battle = self
	cover_offered = cover.points.size()
	_bake()
	projectiles.passed.connect(_on_passed)
	if campaign_war == null:
		player.position = _spawns[BLUE] + Vector3(2.0, 0.0, 0.0)
		player.spawn_point = player.position
		player.spare_magazines = MAGAZINES
		player.weapon.spares = MAGAZINES
	_add_banner()
	_add_facts_label()
	if battle != null and campaign_war == null:
		player.no_respawn = true
		store = [battle.attacker_ammo_mags, battle.defender_ammo_mags]
		mortar_bombs = [battle.attacker_mortar_bombs, battle.defender_mortar_bombs]
		_spawn_staging_truck()
	_spawn_objective_markers()
	if campaign_war == null:
		_form_squads()


func _process(_delta: float) -> void:
	_instances.draw()


func _physics_process(delta: float) -> void:
	# The navigation map is ready a frame or two after baking.
	if not cover_checked and _navigation_ready():
		cover_checked = true
		cover.prune(reachable)
	world_queries.refresh_bodies(bots, player.position)
	var bots_started: int = Time.get_ticks_usec()
	_neighbours.begin_tick(bots, player, player_team, world_queries, delta)
	_shots_this_tick = 0
	for bot: Bot in bots:
		if not campaign_draining:
			bot.step(delta)
		if bot.soldier.is_fit():
			var t: int = bot.soldier.team
			active_time[t] += delta
			if bot.nerve.is_pinned():
				pinned_time[t] += delta
	_neighbours.end_tick()
	world_queries.bot_usec = Time.get_ticks_usec() - bots_started + world_queries.body_usec
	if campaign_war != null:
		for bot: Bot in bots:
			bot.soldier.record.morale = bot.nerve.morale()
	_step_shells(delta)
	_step_flashes(delta)
	if mortars_enabled and result == "" and not campaign_draining:
		fire_support.step(self, delta)
	_supply_player()
	if _shots_this_tick == 0:
		quiet_time += delta
	_step_objectives(delta)
	_step_orders(delta)
	_update_facts()
	elapsed_time += delta
	_judge(delta)


func restart() -> void:
	fire_support.clear()
	_callout_next.clear()
	world_queries.invalidate()
	for bot: Bot in bots:
		cover.release(bot.soldier.soldier_id())
		remove_child(bot.soldier)
		bot.soldier.queue_free()
	bots.clear()
	store = [STORE, STORE]
	_withdrawn = [0.0, 0.0]
	for shell: Dictionary in _incoming_shells:
		var m: MeshInstance3D = shell.get("mesh", null) as MeshInstance3D
		if m != null and is_instance_valid(m):
			m.queue_free()
	_incoming_shells.clear()
	_last_hit_by_mortar.clear()
	mortar_bombs = [MORTAR_BOMBS, MORTAR_BOMBS]
	shots_fired = [0, 0]
	casualties_count = [0, 0]
	rifle_casualties = [0, 0]
	mortar_casualties = [0, 0]
	killed_count = [0, 0]
	wounded_count = [0, 0]
	pinned_time = [0.0, 0.0]
	active_time = [0.0, 0.0]
	quiet_time = 0.0
	assault.reset()
	elapsed_time = 0.0
	result = ""
	_banner.text = ""
	player.revive()
	_form_squads()


func casualty_for(helper: Bot) -> Soldier:
	var team: int = helper.soldier.team
	var found: Soldier = null
	var nearest: float = RESCUE_RANGE
	for slot: int in _neighbours.slots_at(helper.soldier.position, RESCUE_RANGE, bots.size()):
		var bot: Bot = bots[slot]
		var other: Soldier = bot.soldier
		if other.team != team or not other.down or not other.is_alive() or other.bleeding <= 0.0:
			continue
		var distance: float = helper.soldier.position.distance_to(other.position)
		if distance < nearest and not _tended(other):
			found = other
			nearest = distance
	return found if found == null or _fit(team) >= 2 else null


func rearm(bot: Bot) -> void:
	var soldier: Soldier = bot.soldier
	for slot: int in _neighbours.slots_at(soldier.position, SHARE_RANGE, bots.size()):
		var other: Bot = bots[slot]
		if other == bot or other.soldier.team != soldier.team or other.weapon.spares <= 0:
			continue
		var distance: float = soldier.position.distance_to(other.soldier.position)
		var given: int = 0
		if not other.soldier.is_fit() and distance < LOOT_RANGE:
			given = other.weapon.spares
		elif distance < SHARE_RANGE and other.weapon.spares >= 2:
			given = other.weapon.spares >> 1
		if given > 0:
			other.weapon.spares -= given
			bot.weapon.spares += given
			return
	if soldier.position.distance_to(_spawns[soldier.team]) < STORE_RANGE:
		bot.weapon.spares += _draw(soldier.team, MAGAZINES - bot.weapon.spares)


func spawn_of(team: int) -> Vector3:
	return _spawns[team]


func path(from: Vector3, to: Vector3) -> PackedVector3Array:
	var map: RID = get_world_3d().navigation_map
	return NavigationServer3D.map_get_path(map, from, to, true)


## Height of the floor under or just above a point, or NAN over a drop.
func floor_height(at: Vector3) -> float:
	if world_queries.covers(at, at):
		var floor_hit: Dictionary = world_queries.hit(
			at + Vector3.UP * 0.6, at + Vector3.DOWN * 0.8, 1
		)
		return (floor_hit["position"] as Vector3).y if not floor_hit.is_empty() else NAN
	if not world_queries.allow_ground_query():
		return NAN
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		at + Vector3.UP * 0.6, at + Vector3.DOWN * 0.8, WALL_LAYER, [player.get_rid()]
	)
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	return (result["position"] as Vector3).y if result else NAN


func _navigation_ready() -> bool:
	var map: RID = get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return false
	var owner_of_spawn: RID = NavigationServer3D.map_get_closest_point_owner(map, _spawns[RED])
	return owner_of_spawn == _region.get_rid() and reachable(_spawns[RED])


func reachable(point: Vector3) -> bool:
	var route: PackedVector3Array = path(_spawns[BLUE], point)
	if route.is_empty():
		return false
	var miss: Vector3 = route[route.size() - 1] - point
	return Vector2(miss.x, miss.z).length() < 0.3 and absf(miss.y) < 0.7


func clear_line(from: Vector3, to: Vector3) -> bool:
	if world_queries.covers(from, to):
		return world_queries.clear_sight(from, to)
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, to, WALL_LAYER, [player.get_rid()]
	)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


func visible_enemy(watcher: Soldier) -> Node3D:
	return _neighbours.visible_enemy(watcher, bots, player, clear_line, player_team)


func friend_in_the_way(shooter: Soldier, from: Vector3, to: Vector3) -> bool:
	if world_queries.covers(from, to):
		var native_hit: Dictionary = world_queries.hit(from, to)
		var native_part: SoldierPart = native_hit.get("collider") as SoldierPart
		if native_part != null and native_part.get_parent() != shooter:
			return (native_part.get_parent() as Soldier).team == shooter.team
	var mask: int = WALL_LAYER | Soldier.LIVE_LAYER
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, mask)
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return false
	var hit: Object = result["collider"]
	if hit == player:
		return shooter.team == player_team
	var part: SoldierPart = hit as SoldierPart
	return part != null and (part.get_parent() as Soldier).team == shooter.team


func heart(soldier: Soldier) -> float:
	return _neighbours.heart(soldier, bots, player, HEARTENING_RANGE, player_team)


func _on_passed(from: Vector3, to: Vector3, energy: float, shooter: RID, side: int) -> void:
	world_queries.apply_suppression(self, from, to, energy, shooter, side)


func crowding(soldier: Soldier, spacing: float) -> Vector3:
	return _neighbours.crowding(soldier, spacing, bots, player)


func shot(
	soldier: Soldier, muzzle: Vector3, velocity: Vector3, weapon: Weapon, aim_pos: Vector3
) -> void:
	shots_fired[soldier.team] += 1
	_shots_this_tick += 1
	projectiles.fire(muzzle, velocity, weapon, RID(), soldier.team, muzzle.distance_to(aim_pos))


## Stage 3: Calls an indirect-fire shell from range onto `target_pos` along a full ballistic arc.
## Each shell's own speed decides whether it is heard before impact.
func call_mortar(
	target_pos: Vector3,
	team: int,
	kind: Ordnance.Kind = Ordnance.Kind.MORTAR_81,
	flight_distance: float = MORTAR_RANGE,
	azimuth_rad: float = 0.0,
	launch_origin: Vector3 = Vector3.INF
) -> void:
	var dir_h: Vector3 = Vector3(cos(azimuth_rad), 0.0, sin(azimuth_rad)).normalized()
	var launch_pos: Vector3 = target_pos - dir_h * flight_distance
	if launch_origin.is_finite():
		launch_pos = launch_origin
	var flight_time: float = clampf(flight_distance / 42.0, 2.6, 14.0)
	var velocity: Vector3 = Ordnance.solve_arc_velocity(
		launch_pos, target_pos, flight_time, Ordnance.SHELL_DRAG[kind]
	)
	var mesh: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.36
	mesh.mesh = sphere
	mesh.position = launch_pos
	add_child(mesh)
	projectiles.audio.schedule(_launch_sound, launch_pos, 500.0, -4.0)
	var shell_data: Dictionary = {
		"pos": launch_pos,
		"vel": velocity,
		"target": target_pos,
		"team": team,
		"kind": kind,
		"distance": flight_distance,
		"azimuth": azimuth_rad,
		"warned": false,
		"mesh": mesh,
		"physical": launch_origin.is_finite(),
	}
	_incoming_shells.append(shell_data)


func callout(bot: Bot, cue: int) -> void:
	if not projectiles.audio.is_processing():
		return
	var team: SquadOrders.FireTeam = orders.team_of(bot.soldier.soldier_id())
	if team == null:
		return
	var key := Vector2i(team.id, cue)
	if elapsed_time < _callout_next.get(key, 0.0):
		return
	_callout_next[key] = elapsed_time + 7.0
	var clip: AudioStream = CombatAudio.CALLOUTS[cue]
	projectiles.audio.schedule(clip, bot.soldier.position + Vector3.UP, 29.0, -8.0)


func _pick_mortar_target(team: int) -> Vector3:
	for bot: Bot in bots:
		if (
			bot.soldier.team == team
			and bot.soldier.is_fit()
			and not bot.support_post
			and not bot.nerve.broken
			and not bot.nerve.surrendered
			and bot.target != null
			and is_instance_valid(bot.target)
		):
			return (bot.target.get_parent() as Node3D).global_position
	return Vector3.INF


func _step_shells(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for shell: Dictionary in _incoming_shells:
		var kind: Ordnance.Kind = shell["kind"]
		var pos: Vector3 = shell["pos"]
		var vel: Vector3 = shell["vel"]
		var target_pos: Vector3 = shell["target"]
		var next: Array[Vector3] = Ballistics.advance(pos, vel, Ordnance.SHELL_DRAG[kind], delta)
		var previous: Vector3 = pos
		pos = next[0]
		vel = next[1]
		shell["pos"] = pos
		shell["vel"] = vel
		var mesh: MeshInstance3D = shell.get("mesh", null) as MeshInstance3D
		if mesh != null and is_instance_valid(mesh):
			mesh.position = pos
		var dist_left: float = pos.distance_to(target_pos)
		var descending: bool = vel.y < 0.0
		var warning: float = Ordnance.warning_for_speed(vel.length(), dist_left)
		if descending and not bool(shell["warned"]) and warning > 0.2 and dist_left < 220.0:
			shell["warned"] = true
			Ordnance.play_sound_at(self, _whistle_sound, target_pos + Vector3.UP * 8.0, 28.0)
			for bot: Bot in bots:
				if bot.soldier.is_fit() and bot.soldier.position.distance_to(target_pos) < 30.0:
					bot.nerve.hear_shell(0.25)
		var blocked: bool = bool(shell.get("physical", false)) and not clear_line(previous, pos)
		if blocked or (descending and pos.y <= target_pos.y):
			if mesh != null and is_instance_valid(mesh):
				mesh.queue_free()
			_detonate_shell(shell, pos, vel.length())
		else:
			kept.append(shell)
	_incoming_shells = kept


func _spawn_flash(at: Vector3) -> void:
	var flash: MeshInstance3D = Ordnance.make_flash_mesh(at)
	add_child(flash)
	_flash_meshes.append({"node": flash, "life": 0.25})


func _step_flashes(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for item: Dictionary in _flash_meshes:
		var node: MeshInstance3D = item["node"]
		var life: float = float(item["life"]) - delta
		if life <= 0.0:
			if is_instance_valid(node):
				node.queue_free()
		else:
			item["life"] = life
			var scale_val: float = 1.0 + (0.25 - life) * 5.0
			node.scale = Vector3.ONE * scale_val
			kept.append(item)
	_flash_meshes = kept


func _detonate_shell(shell: Dictionary, impact_pos: Vector3, impact_speed: float) -> void:
	var burst_pos: Vector3 = impact_pos
	var kind: Ordnance.Kind = shell["kind"]
	var flight_distance: float = shell["distance"]
	var azimuth: float = shell["azimuth"]
	var origin: Vector3 = burst_pos + Vector3.UP * Ordnance.BURST_HEIGHT
	_spawn_flash(burst_pos)
	SiteSkin.scorch(self, burst_pos)
	projectiles.audio.burst(burst_pos)
	for bot: Bot in bots:
		if not bot.soldier.is_alive():
			continue
		var body: Soldier = bot.soldier
		var head: SoldierPart = body.part("Head")
		var chest: SoldierPart = body.part("Chest")
		var legs: SoldierPart = body.part("Hips")
		var los_head: bool = clear_line(origin, head.global_position)
		var los_chest: bool = clear_line(origin, chest.global_position)
		var los_legs: bool = clear_line(origin, legs.global_position)
		var posture: Ordnance.Posture = Ordnance.Posture.STANDING
		if body.down or bot.state == Bot.State.HIDE:
			posture = Ordnance.Posture.PRONE
		elif los_head and not los_chest:
			posture = Ordnance.Posture.TRENCH
		var hit_part: SoldierPart = null
		if los_chest:
			hit_part = chest
		elif los_legs:
			hit_part = legs
		elif los_head:
			hit_part = head
		var res: Dictionary = Ordnance.evaluate_hit(
			kind,
			burst_pos,
			body.position,
			posture,
			hit_part != null,
			flight_distance,
			azimuth,
			impact_speed
		)
		var dist: float = body.position.distance_to(origin)
		if float(res["suppression_energy"]) > 0.0:
			bot.nerve.near_miss(
				minf(dist * 0.15, Nerve.RADIUS - 0.1), float(res["suppression_energy"])
			)
		var hits: float = float(res["hits"])
		if hit_part != null and hits > 0.0 and rng.randf() < (1.0 - exp(-hits)):
			var bid: int = body.soldier_id()
			_last_hit_by_mortar[bid] = true
			var push: Vector3 = (hit_part.global_position - origin).normalized() * 6.0
			body.hurt(hit_part, float(res["damage"]), push, hit_part.global_position)
			_last_hit_by_mortar.erase(bid)
	if player.is_alive():
		var p_chest: Vector3 = player.chest_marker.global_position
		if clear_line(origin, p_chest):
			var p_res: Dictionary = Ordnance.evaluate_hit(
				kind,
				burst_pos,
				player.position,
				Ordnance.Posture.PRONE if player.prone else Ordnance.Posture.STANDING,
				true,
				flight_distance,
				azimuth,
				impact_speed
			)
			var p_hits: float = float(p_res["hits"])
			if p_hits > 0.0 and rng.randf() < (1.0 - exp(-p_hits)):
				player.hurt_at(float(p_res["damage"]), p_chest)
	shell_burst.emit(burst_pos, kind)


func _bake() -> void:
	var mesh: NavigationMesh = NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.agent_radius = 0.5
	mesh.agent_height = 1.75
	mesh.agent_max_climb = 0.25
	_region.navigation_mesh = mesh
	_region.bake_navigation_mesh(false)


func faction_tint(team: int) -> Color:
	return (
		TINTS[team]
		if campaign_war == null or battle == null
		else Theatre.COLORS[_side_faction(team)]
	)


func _side_faction(team: int) -> int:
	return team if battle == null else (battle.attacker if team == BLUE else battle.defender)


func _spawn(team: int, slot: int) -> void:
	var soldier: Soldier = Soldier.new()
	soldier.team = team
	soldier.tint = faction_tint(team)
	soldier.armed = true
	soldier.can_go_down = true
	var offset: Vector3
	if squad_size <= 4:
		offset = Vector3((slot - 1.5) * 4.0, 0.0, 0.0)
	else:
		var cols: int = mini(squad_size, 8)
		var col: int = slot % cols
		var row: int = slot / cols
		offset = Vector3(
			(float(col) - float(cols - 1) * 0.5) * 2.2,
			0.0,
			(float(row) - 0.5) * 2.2 * (1.0 if team == BLUE else -1.0)
		)
	soldier.position = _spawns[team] + offset
	soldier.rotation.y = 0.0 if team == RED else PI
	add_child(soldier)
	if world_queries.active():
		soldier.detach_hit_parts(world_queries.allow_ragdoll.bind(soldier))
		_instances.add_body(soldier, self)
		world_queries.invalidate()
	var bot: Bot = Bot.new(soldier, self, cover)
	bot.weapon.spares = MAGAZINES
	bots.append(bot)
	soldier.downed.connect(_on_casualty.bind(bot))
	soldier.died.connect(_on_casualty.bind(bot))


func _on_casualty(bot: Bot) -> void:
	if bot.counted:
		return
	bot.counted = true
	casualties_count[bot.soldier.team] += 1
	if _last_hit_by_mortar.get(bot.soldier.soldier_id(), false):
		mortar_casualties[bot.soldier.team] += 1
	else:
		rifle_casualties[bot.soldier.team] += 1
	if bot.soldier.is_alive():
		wounded_count[bot.soldier.team] += 1
	else:
		killed_count[bot.soldier.team] += 1
	cover.release(bot.soldier.soldier_id())
	var shock: float = 1.0 / float(maxi(squad_size, 1))
	for other: Bot in bots:
		if other != bot and other.soldier.team == bot.soldier.team and other.soldier.is_fit():
			other.nerve.casualty(shock)
	# Wave reinforcement from the same ledger (never from nothing).
	var queue: Array[Ledger.Entry] = (
		_att_wave_queue if bot.soldier.team == BLUE else _def_wave_queue
	)
	if campaign_war == null and battle != null and not queue.is_empty():
		var next_entry: Ledger.Entry = queue.pop_front()
		_spawn(bot.soldier.team, 0)
		_apply_entry(bots[-1], next_entry)


func _form_squads() -> void:
	_bot_ledger_ids.clear()
	_att_wave_queue.clear()
	_def_wave_queue.clear()
	orders = SquadOrders.new()
	orders.route_offset = site_offset
	var blue_ids: Array[int] = []
	var red_ids: Array[int] = []
	var att_entries: Array[Ledger.Entry] = []
	var def_entries: Array[Ledger.Entry] = []
	if battle != null and battle.attacker_ledger != null and battle.defender_ledger != null:
		for e: Ledger.Entry in battle.attacker_ledger.entries:
			if e.is_fit():
				att_entries.append(e)
		for e: Ledger.Entry in battle.defender_ledger.entries:
			if e.is_fit():
				def_entries.append(e)
	var n_blue: int = mini(squad_size - 1, att_entries.size()) if battle != null else squad_size - 1
	var n_red: int = mini(squad_size, def_entries.size()) if battle != null else squad_size
	for i: int in n_blue:
		_spawn(BLUE, i)
		if battle != null:
			var e: Ledger.Entry = att_entries[i]
			_apply_entry(bots[-1], e)
		blue_ids.append(bots[-1].soldier.soldier_id())
	for i: int in range(n_blue, att_entries.size()):
		_att_wave_queue.append(att_entries[i])
	for i: int in n_red:
		_spawn(RED, i)
		if battle != null:
			var e: Ledger.Entry = def_entries[i]
			_apply_entry(bots[-1], e)
		red_ids.append(bots[-1].soldier.soldier_id())
	for i: int in range(n_red, def_entries.size()):
		_def_wave_queue.append(def_entries[i])
	if campaign_war != null:
		for team: int in [BLUE, RED]:
			var ledger: Ledger = battle.attacker_ledger if team == BLUE else battle.defender_ledger
			for entry: Ledger.Entry in ledger.entries:
				if entry.health_state == Ledger.HealthState.DOWN and entry.pose_site == battle.node:
					_spawn(team, 0)
					_apply_entry(bots[-1], entry)
					bots[-1].counted = true
					bots[-1].soldier.restore_down_pose()
	_spawn_reserves(blue_ids, red_ids)
	orders.form_teams(BLUE, blue_ids, _layout_routes, objectives, defender_team == BLUE)
	orders.form_teams(RED, red_ids, _layout_routes, objectives, defender_team == RED)
	fire_support.form(self)
	if battle != null:
		fire_support.restore(battle.runtime.get("support", {}))


## Extra bodies that start on the field join the fire teams like everyone else.
func _spawn_reserves(_blue_ids: Array[int], _red_ids: Array[int]) -> void:
	pass


func _apply_entry(bot: Bot, entry: Ledger.Entry) -> void:
	if campaign_war != null:
		bot.soldier.record = entry
		bot.nerve = entry.nerve
		bot.nerve.temper = entry.temper
		bot.weapon = entry.weapon
		if entry.bot_rng == null:
			entry.bot_rng = bot.rng
		bot.rng = entry.bot_rng
		if entry.has_pose and entry.pose_site == battle.node:
			bot.soldier.position = entry.position
			bot.soldier.rotation.y = entry.facing
			for key: String in entry.tactics:
				bot.set(key, entry.tactics[key])
			bot.soldier.set_motion(bot._crouch, bot._stride, 0.0)
		return
	_bot_ledger_ids[bot.soldier.soldier_id()] = entry.id
	bot.soldier.health = entry.health
	bot.nerve.temper = entry.temper
	bot.weapon.spares = maxi(entry.mags_left - 1, 0)


## Writes dead, wounded, remaining mags, and morale back into the Battle ledgers.
func write_back_battle() -> void:
	if battle == null:
		return
	for bot: Bot in bots:
		var bid: int = bot.soldier.soldier_id()
		if not _bot_ledger_ids.has(bid):
			continue
		var entry_id: int = _bot_ledger_ids[bid]
		var target_ledger: Ledger = (
			battle.attacker_ledger if bot.soldier.team == BLUE else battle.defender_ledger
		)
		if target_ledger != null:
			var total_mags: int = bot.weapon.spares + (1 if bot.weapon.ammo > 0 else 0)
			target_ledger.absorb(
				entry_id, bot.soldier.health, bot.soldier.down, total_mags, bot.nerve.morale()
			)


func _step_orders(delta: float) -> void:
	var contested: String = ""
	for i: int in objectives.size():
		if objective_progress[i] > 0.0 and objective_owner[i] == defender_team:
			contested = objectives[i].name.to_lower()
			break
	orders.set_pinning(bots)
	orders.tick(delta, contested)
	assault.direct(self)


func order_goal_for(soldier: Soldier) -> Vector3:
	var ft: SquadOrders.FireTeam = orders.team_of(soldier.soldier_id())
	if ft == null or objectives.is_empty():
		return _spawns[1 - soldier.team]
	var obj_pos: Vector3 = objectives[0].at
	for obj: Layout.Objective in objectives:
		if obj.name.to_lower() == ft.objective:
			obj_pos = obj.at
			break
	return orders.goal_for(soldier.soldier_id(), soldier.position, obj_pos)


func _fit(team: int) -> int:
	var count: int = int(team == player_team and player.is_alive())
	for bot: Bot in bots:
		count += int(
			bot.soldier.team == team and bot.soldier.is_fit() and not bot.nerve.surrendered
		)
	return count


func _tended(casualty: Soldier) -> bool:
	return bots.any(func(bot: Bot) -> bool: return bot.casualty == casualty)


func _supply_count(team: int, mortar: bool = false) -> int:
	if campaign_war == null:
		return mortar_bombs[team] if mortar else store[team]
	var node: int = battle.from_node if team == BLUE else battle.node
	var price: float = 0.5 if mortar else 0.05
	return int(campaign_war.bases[node].stock[War.Good.SUPPLIES] / price)


func _draw(team: int, wanted: int, mortar: bool = false) -> int:
	var given: int = clampi(wanted, 0, _supply_count(team, mortar))
	if campaign_war != null:
		var node: int = battle.from_node if team == BLUE else battle.node
		var price: float = 0.5 if mortar else 0.05
		campaign_war.bases[node].stock[War.Good.SUPPLIES] = maxf(
			campaign_war.bases[node].stock[War.Good.SUPPLIES] - given * price, 0.0
		)
	elif mortar:
		mortar_bombs[team] -= given
	else:
		store[team] -= given
	return given


func _supply_player() -> void:
	var weapon: Weapon = player.weapon
	if player_team < 0 or not player.is_alive() or weapon.spares < 0 or weapon.spares >= MAGAZINES:
		return
	for bot: Bot in bots:
		if (
			not bot.soldier.is_fit()
			and bot.soldier.team == player_team
			and player.position.distance_to(bot.soldier.position) < LOOT_RANGE
		):
			var taken: int = mini(bot.weapon.spares, MAGAZINES - weapon.spares)
			bot.weapon.spares -= taken
			weapon.spares += taken
	if player.position.distance_to(_spawns[player_team]) < STORE_RANGE:
		weapon.spares += _draw(player_team, MAGAZINES - weapon.spares)


func is_encircled(soldier: Soldier) -> bool:
	return _neighbours.is_encircled(soldier, bots)


func _beaten(team: int, delta: float) -> bool:
	var fit: int = 0
	var broken: int = 0
	var dry: int = 0
	for bot: Bot in bots:
		if bot.soldier.team == team and bot.soldier.is_fit() and not bot.nerve.surrendered:
			if bot.support_post and _supply_count(team, true) == 0:
				continue
			fit += 1
			broken += int(bot.nerve.broken)
			dry += int(bot.weapon.is_dry())
	if team == player_team and player.is_alive():
		fit += 1
		dry += int(player.weapon.is_dry())
	_withdrawn[team] = _withdrawn[team] + delta if fit > 0 and broken == fit else 0.0
	var spent: bool = dry == fit and _supply_count(team) == 0
	return fit == 0 or spent or _withdrawn[team] >= WITHDRAWN_TIME


func _step_objectives(delta: float) -> void:
	if objectives.is_empty() or result != "":
		return
	var attacker: int = 1 - defender_team if defender_team >= 0 else BLUE
	for i: int in objectives.size():
		if objective_owner[i] == attacker:
			continue
		# Outside-in: require earlier objectives to be taken first.
		if i > 0 and objective_owner[i - 1] != attacker:
			break
		var counts: Vector2i = Assault.presence(self, i)
		if counts.x > counts.y:
			objective_progress[i] += delta
			if objective_progress[i] >= Assault.OBJECTIVE_TIME:
				objective_owner[i] = attacker
				_update_objective_marker(i)
				_banner.text = (
					"%s holds %s (%d/%d)"
					% [
						Theatre.NAMES[_side_faction(attacker)],
						objectives[i].name,
						i + 1,
						objectives.size()
					]
				)
		else:
			objective_progress[i] = maxf(objective_progress[i] - delta * 0.5, 0.0)


func _judge(delta: float) -> void:
	if result != "":
		if battle != null:
			return
		_break_left -= delta
		if _break_left <= 0.0:
			restart()
		return
	if not objectives.is_empty() and defender_team >= 0:
		var attacker: int = 1 - defender_team
		var all_taken: bool = true
		for owner: int in objective_owner:
			if owner != attacker:
				all_taken = false
				break
		if all_taken:
			result = "%s takes the objective" % Theatre.NAMES[_side_faction(attacker)]
			_finish_or_pause(true)
			return
	assault.step(self, delta)
	if assault.has_failed():
		result = "%s holds the ground" % Theatre.NAMES[_side_faction(defender_team)]
		_finish_or_pause(false)
		return
	var blue: bool = _beaten(BLUE, delta)
	var red: bool = _beaten(RED, delta)
	if not blue and not red:
		return
	if blue and red:
		result = "Both sides are spent"
	else:
		result = "%s holds the ground" % Theatre.NAMES[_side_faction(RED if blue else BLUE)]
	_finish_or_pause(not blue and red)


func _finish_or_pause(attacker_won: bool) -> void:
	if campaign_war != null:
		if not _battle_committed:
			_battle_committed = true
			_banner.text = result
			battle_finished.emit(attacker_won, result)
		return
	if battle != null:
		if not _battle_committed:
			_battle_committed = true
			write_back_battle()
			var summary: String = (
				"%s | K:%d W:%d | Ammo left B:%d R:%d "
				% [
					result,
					killed_count[0] + killed_count[1],
					wounded_count[0] + wounded_count[1],
					store[BLUE],
					store[RED],
				]
			)
			_banner.text = summary
			battle_finished.emit(attacker_won, summary)
		return
	_break_left = BREAK_TIME
	_banner.text = result


func _add_banner() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	_banner.name = "Result"
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.add_theme_font_size_override(&"font_size", 34)
	_banner.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_banner.add_theme_constant_override(&"outline_size", 6)
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_banner.offset_top = 120.0
	layer.add_child(_banner)
	add_child(layer)


func _spawn_staging_truck() -> void:
	var parked: Truck = Truck.new()
	parked.name = "StagingTruck"
	parked.freeze = true
	parked.position = _spawns[BLUE] + Vector3(0.0, 0.0, 6.5)
	parked.rotation.y = PI
	add_child(parked)


func _spawn_objective_markers() -> void:
	_objective_markers.clear()
	for i: int in objectives.size():
		var m: MeshInstance3D = Ordnance.make_beacon_mesh(
			objectives[i].at, TINTS[objective_owner[i]]
		)
		add_child(m)
		_objective_markers.append(m)


func _update_objective_marker(index: int) -> void:
	if index < 0 or index >= _objective_markers.size():
		return
	var mat: StandardMaterial3D = (
		(_objective_markers[index].mesh as BoxMesh).material as StandardMaterial3D
	)
	mat.albedo_color = faction_tint(objective_owner[index])
	mat.emission = mat.albedo_color


func _add_facts_label() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	add_child(layer)
	var panel: VBoxContainer = FieldInterface.panel(layer, Control.PRESET_CENTER_TOP, "Fight")
	_facts_label = FieldInterface.label(panel, "", 13, FieldInterface.ACCENT)
	if campaign_war != null:
		layer.hide()


func _update_facts() -> void:
	# The campaign has its own guide; these counts are for the test fields.
	if campaign_war != null:
		return
	_facts_label.get_parent().get_parent().get_parent().show()
	var attacker: String = Theatre.NAMES[_side_faction(BLUE)]
	var defender: String = Theatre.NAMES[_side_faction(RED)]
	_facts_label.text = (
		"%s %d (ammo %d, mortar %d)  |  %s %d"
		% [
			attacker,
			_fit(BLUE),
			_supply_count(BLUE),
			_supply_count(BLUE, true),
			defender,
			_fit(RED)
		]
	)
