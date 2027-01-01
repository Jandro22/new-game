class_name Skirmish
extends Arena
## Two squads fight across a field of walls. The player is one of the blue squad. Nobody comes back
## until the fight is over.

signal shell_burst(at: Vector3, kind: Ordnance.Kind)
signal battle_finished(attacker_won: bool, summary: String)

const BLUE: int = 0
const RED: int = 1
const SQUAD_SIZE: int = 4
## Magazines carried beyond the loaded one, and how many wait at each spawn.
const MAGAZINES: int = 6
const STORE: int = 24
## How close to take magazines from a casualty, from a squadmate or from the store.
const LOOT_RANGE: float = 1.6
const SHARE_RANGE: float = 3.0
const STORE_RANGE: float = 4.0
## How far someone will go for a wounded squadmate.
const RESCUE_RANGE: float = 20.0
## A squad that has all fallen back this long has given up the ground.
const WITHDRAWN_TIME: float = 20.0
## The pause between one fight and the next.
const BREAK_TIME: float = 8.0
const LAYOUT: String = "res://assets/layouts/skirmish.layout"
const DEPOT_LAYOUT: String = "res://assets/layouts/drafts/depot.layout"
const TINTS: Array[Color] = [Color(0.18, 0.32, 0.62), Color(0.62, 0.2, 0.16)]
## How close a steady fighter, or the player, must be to put heart into someone.
const HEARTENING_RANGE: float = 12.0
## How far back from spawn a mortar tube sits, its dispersion radius (m), and bombs per side.
const MORTAR_RANGE: float = 420.0
const MORTAR_CEP: float = 10.0
const MORTAR_BOMBS: int = 4
## The physics layer of walls, crates and the player.
const WALL_LAYER: int = 1
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Set before adding to the tree to repeat a fight; 0 picks a new one each time.
var rng_seed: int = 0
var cover: CoverField = CoverField.new()
var bots: Array[Bot] = []
## Set before adding to the tree to fight over another layout.
var layout_path: String = LAYOUT
## Objectives loaded from the layout, their current owner, and capture progress (s).
var objectives: Array[Layout.Objective] = []
var objective_owner: Array[int] = []
var objective_progress: Array[float] = []
var defender_team: int = -1
var orders: SquadOrders = SquadOrders.new()
## How many cover points the layout offered, before unreachable ones were dropped.
var cover_offered: int = 0
## True once navigation is up and the cover points have been checked.
var cover_checked: bool = false
## Magazines left at each side's spawn.
var store: Array[int] = [STORE, STORE]
## What ended the fight, or empty while it goes on.
var result: String = ""
## Stage 4 empirical metrics measured directly from the live firefight.
var shots_fired: Array[int] = [0, 0]
var casualties_count: Array[int] = [0, 0]
var rifle_casualties: Array[int] = [0, 0]
var mortar_casualties: Array[int] = [0, 0]
var killed_count: Array[int] = [0, 0]
var wounded_count: Array[int] = [0, 0]
var pinned_time: Array[float] = [0.0, 0.0]
var active_time: Array[float] = [0.0, 0.0]
var quiet_time: float = 0.0
var elapsed_time: float = 0.0
## Configurable squad size per side so larger fights can run low on ammunition.
var squad_size: int = SQUAD_SIZE

## Set false only when a caller explicitly wants a rifle-only skirmish.
var mortars_enabled: bool = true
var mortar_bombs: Array[int] = [MORTAR_BOMBS, MORTAR_BOMBS]
## Optional Battle and continent terrain context so the depot sits in the real world mesh.
var battle: Battle = null
var world_continent: Continent = null
var world_at: Vector2 = Vector2.ZERO
var _incoming_shells: Array[Dictionary] = []
var _last_hit_by_mortar: Dictionary[int, bool] = {}
var _mortar_cooldown: Array[float] = [14.0, 14.0]
var _flash_meshes: Array[Dictionary] = []
var _shots_this_tick: int = 0
var _launch_sound: AudioStreamWAV = Ordnance.make_launch_sound()
var _whistle_sound: AudioStreamWAV = Ordnance.make_whistle_sound()
var _burst_sound: AudioStreamWAV = Ordnance.make_burst_sound()

var _battle_committed: bool = false
var _region: NavigationRegion3D = NavigationRegion3D.new()
var _sound: AudioStreamWAV = WeaponView.make_shot()
var _spawns: Array[Vector3] = []
var _banner: Label = Label.new()
var _break_left: float = 0.0
var _withdrawn: Array[float] = [0.0, 0.0]
var _bot_ledger_ids: Dictionary[int, int] = {}
var _att_wave_queue: Array[Ledger.Entry] = []
var _def_wave_queue: Array[Ledger.Entry] = []
var _facts_label: Label = Label.new()
var _objective_markers: Array[MeshInstance3D] = []
var _layout_routes: Dictionary[String, Array] = {}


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
	_spawns = layout.spawns
	defender_team = layout.defender
	objectives = layout.objectives
	_layout_routes = layout.routes
	objective_owner.clear()
	objective_progress.clear()
	for _obj: Layout.Objective in objectives:
		objective_owner.append(defender_team if defender_team >= 0 else RED)
		objective_progress.append(0.0)
	_build_ground(layout.ground)
	_build_layout(layout, kit, cover)
	cover_offered = cover.points.size()
	_bake()
	projectiles.passed.connect(_on_passed)
	player.position = _spawns[BLUE] + Vector3(2.0, 0.0, 0.0)
	player.spawn_point = player.position
	player.spare_magazines = MAGAZINES
	player.weapon.spares = MAGAZINES
	_add_banner()
	_add_facts_label()
	if battle != null:
		player.no_respawn = true
		store = [battle.attacker_ammo_mags, battle.defender_ammo_mags]
		mortar_bombs = [battle.attacker_mortar_bombs, battle.defender_mortar_bombs]
		_spawn_staging_truck()
	if world_continent != null:
		var landscape: Landscape = Landscape.new()
		landscape.name = "WorldTerrain"
		landscape.roads = RoadNet.on(world_continent)
		landscape.position = Vector3(
			-world_at.x, -world_continent.land.height(world_at) - 0.5, -world_at.y
		)
		add_child(landscape)
		landscape.follow(Vector3(world_at.x, 0.0, world_at.y))
	_spawn_objective_markers()
	_form_squads()


func _physics_process(delta: float) -> void:
	# The navigation map is ready a frame or two after baking.
	if not cover_checked and _navigation_ready():
		cover_checked = true
		cover.prune(reachable)
	_shots_this_tick = 0
	for bot: Bot in bots:
		bot.step(delta)
		if bot.soldier.is_fit():
			var t: int = bot.soldier.team
			active_time[t] += delta
			if bot.nerve.is_pinned():
				pinned_time[t] += delta
	_step_shells(delta)
	_step_flashes(delta)
	if mortars_enabled and result == "":
		_step_mortar_calls(delta)
	_supply_player()
	if _shots_this_tick == 0:
		quiet_time += delta
	_step_objectives(delta)
	_step_orders(delta)
	_update_facts()
	elapsed_time += delta
	_judge(delta)


## Clears the field and starts again.
func restart() -> void:
	for bot: Bot in bots:
		cover.release(bot.soldier.get_instance_id())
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
	_mortar_cooldown = [14.0, 14.0]
	shots_fired = [0, 0]
	casualties_count = [0, 0]
	rifle_casualties = [0, 0]
	mortar_casualties = [0, 0]
	killed_count = [0, 0]
	wounded_count = [0, 0]
	pinned_time = [0.0, 0.0]
	active_time = [0.0, 0.0]
	quiet_time = 0.0
	elapsed_time = 0.0
	result = ""
	_banner.text = ""
	player.revive()
	_form_squads()


## A wounded squadmate this bot could go to, or null.
func casualty_for(helper: Bot) -> Soldier:
	var team: int = helper.soldier.team
	# The last one standing keeps fighting.
	if _fit(team) < 2:
		return null
	var found: Soldier = null
	var nearest: float = RESCUE_RANGE
	for bot: Bot in bots:
		var other: Soldier = bot.soldier
		if other.team != team or not other.down or not other.is_alive() or other.bleeding <= 0.0:
			continue
		var distance: float = helper.soldier.position.distance_to(other.position)
		if distance < nearest and not _tended(other):
			found = other
			nearest = distance
	return found


## Magazines for a bot that has run out of spares: off a casualty, from a mate, or from the store.
func rearm(bot: Bot) -> void:
	var soldier: Soldier = bot.soldier
	for other: Bot in bots:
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
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		at + Vector3.UP * 0.6, at + Vector3.DOWN * 0.8, WALL_LAYER, [player.get_rid()]
	)
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	return (result["position"] as Vector3).y if result else NAN


## True once this area's own navigation is live. A replaced area's can linger for a moment.
func _navigation_ready() -> bool:
	var map: RID = get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0:
		return false
	var owner_of_spawn: RID = NavigationServer3D.map_get_closest_point_owner(map, _spawns[RED])
	return owner_of_spawn == _region.get_rid() and reachable(_spawns[RED])


## Whether a soldier can walk from blue's spawn to stand at a point.
func reachable(point: Vector3) -> bool:
	var route: PackedVector3Array = path(_spawns[BLUE], point)
	if route.is_empty():
		return false
	var miss: Vector3 = route[route.size() - 1] - point
	return Vector2(miss.x, miss.z).length() < 0.3 and absf(miss.y) < 0.7


## Whether nothing solid and still lies between two points.
func clear_line(from: Vector3, to: Vector3) -> bool:
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		from, to, WALL_LAYER, [player.get_rid()]
	)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## The nearest enemy the soldier can see from standing height: a body part or the player.
func visible_enemy(watcher: Soldier) -> Node3D:
	var eye: Vector3 = watcher.position + Vector3.UP * Bot.STAND_EYE
	var seen: Node3D = null
	var nearest: float = INF
	var candidates: Array[Array] = []
	for bot: Bot in bots:
		var other: Soldier = bot.soldier
		if other.team != watcher.team and other.is_fit() and not bot.nerve.surrendered:
			candidates.append([other.part("Chest"), other.part("Head")])
	if watcher.team != BLUE and player.is_alive():
		candidates.append([player.chest_marker, player.head_marker])
	for points: Array in candidates:
		var distance: float = eye.distance_to((points[0] as Node3D).global_position)
		if distance >= nearest:
			continue
		for point: Node3D in points:
			if clear_line(eye, point.global_position):
				seen = point
				nearest = distance
				break
	return seen


func friend_in_the_way(shooter: Soldier, from: Vector3, to: Vector3) -> bool:
	var mask: int = WALL_LAYER | Soldier.LIVE_LAYER
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, mask)
	var result: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	if result.is_empty():
		return false
	var hit: Object = result["collider"]
	if hit == player:
		return shooter.team == BLUE
	var part: SoldierPart = hit as SoldierPart
	return part != null and (part.get_parent() as Soldier).team == shooter.team


## The nerve a soldier borrows from a steady fighter or the player close by.
func heart(soldier: Soldier) -> float:
	var lift: float = 0.0
	if (
		soldier.team == BLUE
		and player.is_alive()
		and player.position.distance_to(soldier.position) < HEARTENING_RANGE
	):
		lift = 0.2
	for bot: Bot in bots:
		var other: Soldier = bot.soldier
		if (
			other != soldier
			and other.team == soldier.team
			and other.is_fit()
			and bot.nerve.temper == Nerve.Temper.FIGHTER
			and not bot.nerve.broken
			and not bot.nerve.is_pinned()
			and other.position.distance_to(soldier.position) < HEARTENING_RANGE
		):
			return 0.3
	return lift


## Rounds passing close frighten the other side.
func _on_passed(from: Vector3, to: Vector3, energy: float, shooter: RID, side: int) -> void:
	var team: int = BLUE if side == -1 and shooter == player.get_rid() else side
	if team != BLUE and player.is_alive():
		var p_head: Vector3 = player.head_marker.global_position
		var p_closest: Vector3 = Geometry3D.get_closest_point_to_segment(p_head, from, to)
		if not p_closest.is_equal_approx(from):
			var p_dist: float = p_head.distance_to(p_closest)
			if p_dist < Nerve.RADIUS:
				player.suppress(
					(1.0 - p_dist / Nerve.RADIUS) * sqrt(energy / Nerve.ROUND_ENERGY) * 0.25
				)
	for bot: Bot in bots:
		if bot.soldier.team == team or not bot.soldier.is_fit():
			continue
		var head: Vector3 = bot.soldier.part("Head").global_position
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(head, from, to)
		# Closest at the very start means the stretch before this one already counted it.
		if not closest.is_equal_approx(from):
			bot.nerve.near_miss(head.distance_to(closest), energy)


## A push away from anyone standing too close.
func crowding(soldier: Soldier, spacing: float) -> Vector3:
	var push: Vector3 = Vector3.ZERO
	var others: Array[Vector3] = [player.position]
	for bot: Bot in bots:
		if bot.soldier != soldier and bot.soldier.is_fit():
			others.append(bot.soldier.position)
	for other: Vector3 in others:
		var away: Vector3 = soldier.position - other
		# People on another floor are not in the way.
		if absf(away.y) > 1.5:
			continue
		away.y = 0.0
		var distance: float = away.length()
		if distance > 0.001 and distance < spacing:
			push += away / distance * (spacing - distance)
	return push


func shot(soldier: Soldier, muzzle: Vector3, velocity: Vector3, weapon: Weapon) -> void:
	shots_fired[soldier.team] += 1
	_shots_this_tick += 1
	projectiles.fire(muzzle, velocity, weapon, RID(), soldier.team)
	var sound: AudioStreamPlayer3D = soldier.get_node("Shot") as AudioStreamPlayer3D
	sound.pitch_scale = rng.randf_range(0.9, 1.1)
	sound.play()


## Stage 3: Calls an indirect-fire shell from range onto `target_pos` along a full ballistic arc.
## Each shell's own speed decides whether it is heard before impact.
func call_mortar(
	target_pos: Vector3,
	team: int,
	kind: Ordnance.Kind = Ordnance.Kind.MORTAR_81,
	flight_distance: float = MORTAR_RANGE,
	azimuth_rad: float = 0.0
) -> void:
	var dir_h: Vector3 = Vector3(cos(azimuth_rad), 0.0, sin(azimuth_rad)).normalized()
	var launch_pos: Vector3 = target_pos - dir_h * flight_distance
	var flight_time: float = clampf(flight_distance / 42.0, 4.0, 14.0)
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
	_play_sound_at(_launch_sound, launch_pos, 35.0)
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
	}
	_incoming_shells.append(shell_data)


func _step_mortar_calls(delta: float) -> void:
	for team: int in 2:
		if mortar_bombs[team] <= 0:
			continue
		_mortar_cooldown[team] -= delta
		if _mortar_cooldown[team] > 0.0:
			continue
		_mortar_cooldown[team] = rng.randf_range(16.0, 24.0)
		var target_pos: Vector3 = _pick_mortar_target(team)
		if target_pos != Vector3.INF:
			mortar_bombs[team] -= 1
			var scatter: Vector2 = Vector2.from_angle(rng.randf() * TAU) * rng.randf() * MORTAR_CEP
			var aimed: Vector3 = target_pos + Vector3(scatter.x, 0.0, scatter.y)
			var back: Vector3 = _spawns[team] - aimed
			var az: float = atan2(-back.z, -back.x)
			call_mortar(aimed, team, Ordnance.Kind.MORTAR_81, MORTAR_RANGE, az)


## Requires a live spotter on `team` who currently sees an enemy.
func _pick_mortar_target(team: int) -> Vector3:
	for bot: Bot in bots:
		if (
			bot.soldier.team == team
			and bot.soldier.is_fit()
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
			_play_sound_at(_whistle_sound, target_pos + Vector3.UP * 8.0, 28.0)
			for bot: Bot in bots:
				if bot.soldier.is_fit() and bot.soldier.position.distance_to(target_pos) < 30.0:
					bot.nerve.hear_shell(0.25)
		if descending and pos.y <= target_pos.y:
			if mesh != null and is_instance_valid(mesh):
				mesh.queue_free()
			_detonate_shell(shell, pos, vel.length())
		else:
			kept.append(shell)
	_incoming_shells = kept


func _play_sound_at(stream: AudioStreamWAV, at: Vector3, unit_size: float) -> void:
	var player_audio: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	player_audio.stream = stream
	player_audio.unit_size = unit_size
	player_audio.position = at
	add_child(player_audio)
	player_audio.finished.connect(player_audio.queue_free)
	player_audio.play()


func _spawn_flash(at: Vector3) -> void:
	var flash: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 1.6
	sphere.height = 3.2
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.55, 0.15, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.1)
	sphere.material = mat
	flash.mesh = sphere
	flash.position = at + Vector3.UP * 0.6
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
	_play_sound_at(_burst_sound, burst_pos, 45.0)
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
			var bid: int = body.get_instance_id()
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
				Ordnance.Posture.STANDING,
				true,
				flight_distance,
				azimuth,
				impact_speed
			)
			var p_hits: float = float(p_res["hits"])
			if p_hits > 0.0 and rng.randf() < (1.0 - exp(-p_hits)):
				player.hurt(float(p_res["damage"]))
	shell_burst.emit(burst_pos, kind)


func _bake() -> void:
	var mesh: NavigationMesh = NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	mesh.agent_radius = 0.5
	mesh.agent_height = 1.75
	mesh.agent_max_climb = 0.25
	_region.navigation_mesh = mesh
	_region.bake_navigation_mesh(false)


func _spawn(team: int, slot: int) -> void:
	var soldier: Soldier = Soldier.new()
	soldier.team = team
	soldier.tint = TINTS[team]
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
	var sound: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	sound.name = "Shot"
	sound.stream = _sound
	sound.unit_size = 12.0
	sound.max_polyphony = 3
	sound.position = Vector3(0.0, 1.6, 0.4)
	soldier.add_child(sound)
	add_child(soldier)
	var bot: Bot = Bot.new(soldier, self, cover)
	bot.weapon.spares = MAGAZINES
	bots.append(bot)
	soldier.downed.connect(_on_casualty.bind(bot))
	soldier.died.connect(_on_casualty.bind(bot))


## Once for each soldier, whether they go down first or die outright.
func _on_casualty(bot: Bot) -> void:
	if bot.counted:
		return
	bot.counted = true
	casualties_count[bot.soldier.team] += 1
	if _last_hit_by_mortar.get(bot.soldier.get_instance_id(), false):
		mortar_casualties[bot.soldier.team] += 1
	else:
		rifle_casualties[bot.soldier.team] += 1
	if bot.soldier.is_alive():
		wounded_count[bot.soldier.team] += 1
	else:
		killed_count[bot.soldier.team] += 1
	cover.release(bot.soldier.get_instance_id())
	var shock: float = 1.0 / float(maxi(squad_size, 1))
	for other: Bot in bots:
		if other != bot and other.soldier.team == bot.soldier.team and other.soldier.is_fit():
			other.nerve.casualty(shock)
	# Wave reinforcement from the same ledger (never from nothing).
	var queue: Array[Ledger.Entry] = (
		_att_wave_queue if bot.soldier.team == BLUE else _def_wave_queue
	)
	if battle != null and not queue.is_empty():
		var next_entry: Ledger.Entry = queue.pop_front()
		_spawn(bot.soldier.team, 0)
		_apply_entry(bots[-1], next_entry)


func _form_squads() -> void:
	_bot_ledger_ids.clear()
	_att_wave_queue.clear()
	_def_wave_queue.clear()
	orders = SquadOrders.new()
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
		blue_ids.append(bots[-1].soldier.get_instance_id())
	for i: int in range(n_blue, att_entries.size()):
		_att_wave_queue.append(att_entries[i])
	for i: int in n_red:
		_spawn(RED, i)
		if battle != null:
			var e: Ledger.Entry = def_entries[i]
			_apply_entry(bots[-1], e)
		red_ids.append(bots[-1].soldier.get_instance_id())
	for i: int in range(n_red, def_entries.size()):
		_def_wave_queue.append(def_entries[i])
	orders.form_teams(BLUE, blue_ids, _layout_routes, objectives, defender_team == BLUE)
	orders.form_teams(RED, red_ids, _layout_routes, objectives, defender_team == RED)


func _apply_entry(bot: Bot, entry: Ledger.Entry) -> void:
	_bot_ledger_ids[bot.soldier.get_instance_id()] = entry.id
	bot.soldier.health = entry.health
	bot.nerve.temper = entry.temper
	bot.weapon.spares = maxi(entry.mags_left - 1, 0)


## Writes dead, wounded, remaining mags, and morale back into the Battle ledgers.
func write_back_battle() -> void:
	if battle == null:
		return
	for bot: Bot in bots:
		var bid: int = bot.soldier.get_instance_id()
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
	for ft: SquadOrders.FireTeam in orders.teams:
		var pinned_count: int = 0
		var fit_count: int = 0
		for bot: Bot in bots:
			if bot.soldier.is_fit() and bot.soldier.get_instance_id() in ft.member_ids:
				fit_count += 1
				if bot.nerve.is_pinned():
					pinned_count += 1
		ft.pinned = fit_count > 0 and pinned_count * 2 >= fit_count
	orders.tick(delta, contested)


## Ordered goal point from the soldier's fire team, or fallback spawn/objective.
func order_goal_for(soldier: Soldier) -> Vector3:
	var ft: SquadOrders.FireTeam = orders.team_of(soldier.get_instance_id())
	if ft == null or objectives.is_empty():
		return _spawns[1 - soldier.team]
	var obj_pos: Vector3 = objectives[0].at
	for obj: Layout.Objective in objectives:
		if obj.name.to_lower() == ft.objective:
			obj_pos = obj.at
			break
	return orders.goal_for(soldier.get_instance_id(), soldier.position, obj_pos)


## How many of a side can still fight, the player included.
func _fit(team: int) -> int:
	var count: int = int(team == BLUE and player.is_alive())
	for bot: Bot in bots:
		count += int(
			bot.soldier.team == team and bot.soldier.is_fit() and not bot.nerve.surrendered
		)
	return count


func _tended(casualty: Soldier) -> bool:
	return bots.any(func(bot: Bot) -> bool: return bot.casualty == casualty)


func _draw(team: int, wanted: int) -> int:
	var given: int = clampi(wanted, 0, store[team])
	store[team] -= given
	return given


## The player tops up at the store, and takes magazines off the fallen by walking over them.
func _supply_player() -> void:
	var weapon: Weapon = player.weapon
	if not player.is_alive() or weapon.spares < 0 or weapon.spares >= MAGAZINES:
		return
	for bot: Bot in bots:
		if (
			not bot.soldier.is_fit()
			and bot.soldier.team == BLUE
			and player.position.distance_to(bot.soldier.position) < LOOT_RANGE
		):
			var taken: int = mini(bot.weapon.spares, MAGAZINES - weapon.spares)
			bot.weapon.spares -= taken
			weapon.spares += taken
	if player.position.distance_to(_spawns[BLUE]) < STORE_RANGE:
		weapon.spares += _draw(BLUE, MAGAZINES - weapon.spares)


## True when fit enemies occupy at least two different sides around the soldier (within 22 m).
func is_encircled(soldier: Soldier) -> bool:
	var dirs: Array[Vector3] = []
	for bot: Bot in bots:
		if bot.soldier.team == soldier.team or not bot.soldier.is_fit() or bot.nerve.surrendered:
			continue
		var to_enemy: Vector3 = bot.soldier.position - soldier.position
		to_enemy.y = 0.0
		if to_enemy.length() < 22.0 and to_enemy.length() > 0.1:
			dirs.append(to_enemy.normalized())
	for i: int in dirs.size():
		for j: int in range(i + 1, dirs.size()):
			if dirs[i].dot(dirs[j]) < 0.2:
				return true
	return false


## Whether a side can no longer hold: nobody fit, all fallen back, or out of rounds.
func _beaten(team: int, delta: float) -> bool:
	var fit: int = 0
	var broken: int = 0
	var dry: int = 0
	for bot: Bot in bots:
		if bot.soldier.team == team and bot.soldier.is_fit() and not bot.nerve.surrendered:
			fit += 1
			broken += int(bot.nerve.broken)
			dry += int(bot.weapon.is_dry())
	if team == BLUE and player.is_alive():
		fit += 1
		dry += int(player.weapon.is_dry())
	_withdrawn[team] = _withdrawn[team] + delta if fit > 0 and broken == fit else 0.0
	var spent: bool = dry == fit and store[team] == 0
	return fit == 0 or spent or _withdrawn[team] >= WITHDRAWN_TIME


## Updates attack/defend objectives from the outside in.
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
		var pos: Vector3 = objectives[i].at
		var att_count: int = int(
			attacker == BLUE and player.is_alive() and player.position.distance_to(pos) < 16.0
		)
		var def_count: int = int(
			attacker != BLUE and player.is_alive() and player.position.distance_to(pos) < 16.0
		)
		for bot: Bot in bots:
			if (
				not bot.soldier.is_fit()
				or bot.nerve.surrendered
				or bot.soldier.position.distance_to(pos) > 16.0
			):
				continue
			if bot.soldier.team == attacker:
				att_count += 1
			else:
				def_count += 1
		if att_count > def_count:
			objective_progress[i] += delta
			if objective_progress[i] >= 8.0:
				objective_owner[i] = attacker
				_update_objective_marker(i)
				_banner.text = (
					"Blue holds %s (%d/%d)" % [objectives[i].name, i + 1, objectives.size()]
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
			result = "Blue takes the depot"
			_finish_or_pause(true)
			return
	var blue: bool = _beaten(BLUE, delta)
	var red: bool = _beaten(RED, delta)
	if not blue and not red:
		return
	if blue and red:
		result = "Both sides are spent"
	else:
		result = "Red holds the ground" if blue else "Blue holds the ground"
	_finish_or_pause(not blue and red)


func _finish_or_pause(attacker_won: bool) -> void:
	if battle != null:
		if not _battle_committed:
			_battle_committed = true
			write_back_battle()
			var summary: String = (
				"%s | K:%d W:%d | Ammo left B:%d R:%d | Press Enter/F1 to continue"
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
		var marker: MeshInstance3D = MeshInstance3D.new()
		var box: BoxMesh = BoxMesh.new()
		box.size = Vector3(0.6, 5.5, 0.6)
		var mat: StandardMaterial3D = StandardMaterial3D.new()
		mat.albedo_color = TINTS[objective_owner[i]]
		mat.emission_enabled = true
		mat.emission = TINTS[objective_owner[i]]
		box.material = mat
		marker.mesh = box
		marker.position = objectives[i].at + Vector3(0.0, 2.75, 0.0)
		add_child(marker)
		_objective_markers.append(marker)


func _update_objective_marker(index: int) -> void:
	if index < 0 or index >= _objective_markers.size():
		return
	var mat: StandardMaterial3D = (
		(_objective_markers[index].mesh as BoxMesh).material as StandardMaterial3D
	)
	if mat != null:
		mat.albedo_color = TINTS[objective_owner[index]]
		mat.emission = TINTS[objective_owner[index]]


func _add_facts_label() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	_facts_label.name = "Facts"
	_facts_label.add_theme_font_size_override(&"font_size", 16)
	_facts_label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_facts_label.add_theme_constant_override(&"outline_size", 4)
	_facts_label.position = Vector2(16.0, 16.0)
	layer.add_child(_facts_label)
	add_child(layer)


func _update_facts() -> void:
	var place: String = "DEPOT" if not objectives.is_empty() else "SKIRMISH"
	var holder: String = "RED" if defender_team == RED else "BLUE"
	var convoy: String = (
		"CONVOY: YES" if (battle != null and battle.convoy_coming) else "CONVOY: NO"
	)
	_facts_label.text = (
		"%s (%s) | Blue %d (ammo %d, mortar %d) | Red %d | %s"
		% [place, holder, _fit(BLUE), store[BLUE], mortar_bombs[BLUE], _fit(RED), convoy]
	)
