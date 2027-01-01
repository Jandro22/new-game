class_name Skirmish
extends Arena
## Two squads fight across a field of walls. The player is one of the blue squad.

const BLUE: int = 0
const RED: int = 1
const SQUAD_SIZE: int = 4
const RESPAWN_TIME: float = 6.0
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

var _region: NavigationRegion3D = NavigationRegion3D.new()
var _sound: AudioStreamWAV = WeaponView.make_shot()
var _spawns: Array[Vector3] = []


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
	for i: int in SQUAD_SIZE - 1:
		_spawn(BLUE, i)
	for i: int in SQUAD_SIZE:
		_spawn(RED, i)


func _physics_process(delta: float) -> void:
	# The navigation map is ready a frame or two after baking.
	if not cover_checked and _navigation_ready():
		cover_checked = true
		cover.prune(reachable)
	for bot: Bot in bots:
		bot.step(delta)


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
		if other.team != watcher.team and other.is_alive():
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
			and other.is_alive()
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
		if bot.soldier.team == team or not bot.soldier.is_alive():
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
		if bot.soldier != soldier and bot.soldier.is_alive():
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
	projectiles.fire(muzzle, velocity, weapon, RID(), soldier.team)
	var sound: AudioStreamPlayer3D = soldier.get_node("Shot") as AudioStreamPlayer3D
	sound.pitch_scale = rng.randf_range(0.9, 1.1)
	sound.play()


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
	bots.append(bot)
	soldier.died.connect(_on_died.bind(bot, slot))


func _on_died(bot: Bot, slot: int) -> void:
	cover.release(bot.soldier.get_instance_id())
	for other: Bot in bots:
		if other != bot and other.soldier.team == bot.soldier.team and other.soldier.is_alive():
			other.nerve.casualty(1.0 / SQUAD_SIZE)
	var timer: Timer = Timer.new()
	timer.one_shot = true
	timer.wait_time = RESPAWN_TIME
	timer.autostart = true
	bot.soldier.add_child(timer)
	timer.timeout.connect(
		func() -> void:
			bots.erase(bot)
			var team: int = bot.soldier.team
			remove_child(bot.soldier)
			bot.soldier.queue_free()
			_spawn(team, slot)
	)
