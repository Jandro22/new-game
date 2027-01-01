class_name Skirmish
extends Arena
## Two squads fight across a field of walls. The player is one of the blue squad. Nobody comes back
## until the fight is over.

signal shell_burst(at: Vector3, kind: Ordnance.Kind)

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
const TINTS: Array[Color] = [Color(0.18, 0.32, 0.62), Color(0.62, 0.2, 0.16)]
## How close a steady fighter, or the player, must be to put heart into someone.
const HEARTENING_RANGE: float = 12.0
## The physics layer of walls, crates and the player.
const WALL_LAYER: int = 1
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Set before adding to the tree to repeat a fight; 0 picks a new one each time.
var rng_seed: int = 0
var cover: CoverField = CoverField.new()
var bots: Array[Bot] = []
## Set before adding to the tree to fight over another layout.
var layout_path: String = LAYOUT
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
var killed_count: Array[int] = [0, 0]
var wounded_count: Array[int] = [0, 0]
var pinned_time: Array[float] = [0.0, 0.0]
var active_time: Array[float] = [0.0, 0.0]
var elapsed_time: float = 0.0

var _incoming_shells: Array[Dictionary] = []

var _region: NavigationRegion3D = NavigationRegion3D.new()
var _sound: AudioStreamWAV = WeaponView.make_shot()
var _spawns: Array[Vector3] = []
var _banner: Label = Label.new()
var _break_left: float = 0.0
var _withdrawn: Array[float] = [0.0, 0.0]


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
	_form_squads()


func _physics_process(delta: float) -> void:
	# The navigation map is ready a frame or two after baking.
	if not cover_checked and _navigation_ready():
		cover_checked = true
		cover.prune(reachable)
	for bot: Bot in bots:
		bot.step(delta)
		if bot.soldier.is_fit():
			var t: int = bot.soldier.team
			active_time[t] += delta
			if bot.nerve.is_pinned():
				pinned_time[t] += delta
	_step_shells(delta)
	_supply_player()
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
	_incoming_shells.clear()
	shots_fired = [0, 0]
	casualties_count = [0, 0]
	killed_count = [0, 0]
	wounded_count = [0, 0]
	pinned_time = [0.0, 0.0]
	active_time = [0.0, 0.0]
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
		if other.team != watcher.team and other.is_fit():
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
	projectiles.fire(muzzle, velocity, weapon, RID(), soldier.team)
	var sound: AudioStreamPlayer3D = soldier.get_node("Shot") as AudioStreamPlayer3D
	sound.pitch_scale = rng.randf_range(0.9, 1.1)
	sound.play()


## Stage 3: Calls an indirect-fire shell onto `target_pos`. Subsonic mortars emit an acoustic
## warning before impact so bots can react; supersonic howitzers arrive unannounced.
func call_mortar(
	target_pos: Vector3,
	team: int,
	kind: Ordnance.Kind = Ordnance.Kind.MORTAR_81,
	flight_distance: float = 1500.0,
	azimuth_rad: float = 0.0
) -> void:
	var warning: float = Ordnance.warning_seconds(kind, flight_distance)
	var flight_time: float = maxf(warning + 0.5, 0.8)
	(
		_incoming_shells
		. append(
			{
				"target": target_pos,
				"team": team,
				"kind": kind,
				"distance": flight_distance,
				"azimuth": azimuth_rad,
				"warning": warning,
				"warned": false,
				"time_left": flight_time,
			}
		)
	)


func _step_shells(delta: float) -> void:
	var kept: Array[Dictionary] = []
	for shell: Dictionary in _incoming_shells:
		shell["time_left"] = float(shell["time_left"]) - delta
		var target_pos: Vector3 = shell["target"]
		var need_warn: bool = (
			not bool(shell["warned"])
			and float(shell["warning"]) > 0.0
			and float(shell["time_left"]) <= float(shell["warning"])
		)
		if need_warn:
			shell["warned"] = true
			for bot: Bot in bots:
				if bot.soldier.is_fit() and bot.soldier.position.distance_to(target_pos) < 25.0:
					bot.nerve.near_miss(1.5, Nerve.ROUND_ENERGY * 0.5)
		if float(shell["time_left"]) <= 0.0:
			_detonate_shell(shell)
		else:
			kept.append(shell)
	_incoming_shells = kept


func _detonate_shell(shell: Dictionary) -> void:
	var burst_pos: Vector3 = shell["target"]
	var kind: Ordnance.Kind = shell["kind"]
	var flight_distance: float = shell["distance"]
	var azimuth: float = shell["azimuth"]
	var origin: Vector3 = burst_pos + Vector3.UP * Ordnance.BURST_HEIGHT
	for bot: Bot in bots:
		if not bot.soldier.is_alive():
			continue
		var body: Soldier = bot.soldier
		var chest: SoldierPart = body.part("Chest")
		var posture: Ordnance.Posture = Ordnance.Posture.STANDING
		if body.down:
			posture = Ordnance.Posture.PRONE
		elif bot.state == Bot.State.HIDE:
			posture = Ordnance.Posture.PRONE
		var los: bool = clear_line(origin, chest.global_position)
		var res: Dictionary = Ordnance.evaluate_hit(
			kind, burst_pos, body.position, posture, los, flight_distance, azimuth
		)
		var dist: float = body.position.distance_to(origin)
		if float(res["suppression_energy"]) > 0.0:
			bot.nerve.near_miss(
				minf(dist * 0.15, Nerve.RADIUS - 0.1), float(res["suppression_energy"])
			)
		var hits: float = float(res["hits"])
		if hits > 0.0 and rng.randf() < (1.0 - exp(-hits)):
			var push: Vector3 = (chest.global_position - origin).normalized() * 6.0
			body.hurt(chest, float(res["damage"]), push, chest.global_position)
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
	soldier.position = _spawns[team] + Vector3((slot - 1.5) * 4.0, 0.0, 0.0)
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
	if bot.soldier.is_alive():
		wounded_count[bot.soldier.team] += 1
	else:
		killed_count[bot.soldier.team] += 1
	cover.release(bot.soldier.get_instance_id())
	for other: Bot in bots:
		if other != bot and other.soldier.team == bot.soldier.team and other.soldier.is_fit():
			other.nerve.casualty(1.0 / SQUAD_SIZE)


func _form_squads() -> void:
	for i: int in SQUAD_SIZE - 1:
		_spawn(BLUE, i)
	for i: int in SQUAD_SIZE:
		_spawn(RED, i)


## How many of a side can still fight, the player included.
func _fit(team: int) -> int:
	var count: int = int(team == BLUE and player.is_alive())
	for bot: Bot in bots:
		count += int(bot.soldier.team == team and bot.soldier.is_fit())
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


## Whether a side can no longer hold: nobody fit, all fallen back for good, or out of rounds.
func _beaten(team: int, delta: float) -> bool:
	var fit: int = 0
	var broken: int = 0
	var dry: int = 0
	for bot: Bot in bots:
		if bot.soldier.team == team and bot.soldier.is_fit():
			fit += 1
			broken += int(bot.nerve.broken)
			dry += int(bot.weapon.is_dry())
	if team == BLUE and player.is_alive():
		fit += 1
		dry += int(player.weapon.is_dry())
	_withdrawn[team] = _withdrawn[team] + delta if fit > 0 and broken == fit else 0.0
	var spent: bool = dry == fit and store[team] == 0
	return fit == 0 or spent or _withdrawn[team] >= WITHDRAWN_TIME


func _judge(delta: float) -> void:
	if result != "":
		_break_left -= delta
		if _break_left <= 0.0:
			restart()
		return
	var blue: bool = _beaten(BLUE, delta)
	var red: bool = _beaten(RED, delta)
	if not blue and not red:
		return
	if blue and red:
		result = "Both sides are spent"
	else:
		result = "Red holds the ground" if blue else "Blue holds the ground"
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
