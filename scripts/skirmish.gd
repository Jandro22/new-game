class_name Skirmish
extends Arena
## Two squads fight across a field of walls. The player is one of the blue squad.

const BLUE: int = 0
const RED: int = 1
const SQUAD_SIZE: int = 4
const RESPAWN_TIME: float = 6.0
const FIELD: Vector2 = Vector2(48.0, 64.0)
const SPAWNS: Array[Vector3] = [Vector3(0.0, 0.0, 25.0), Vector3(0.0, 0.0, -25.0)]
const TINTS: Array[Color] = [Color(0.18, 0.32, 0.62), Color(0.62, 0.2, 0.16)]
## Waist-high walls to fight from, mirrored so neither side has the better ground.
const LOW_WALLS: Array[Vector3] = [
	Vector3(-9.0, 0.0, 16.0),
	Vector3(2.0, 0.0, 14.0),
	Vector3(12.0, 0.0, 17.0),
	Vector3(-15.0, 0.0, 7.0),
	Vector3(-3.0, 0.0, 6.0),
	Vector3(9.0, 0.0, 7.0),
	Vector3(-9.0, 0.0, 0.0),
	Vector3(16.0, 0.0, 0.0),
]
const LOW_SIZE: Vector3 = Vector3(3.6, 1.5, 0.4)
const TALL_WALLS: Array[Vector3] = [Vector3(-18.0, 0.0, 0.0)]
const TALL_SIZE: Vector3 = Vector3(4.0, 2.8, 0.5)
## The physics layer of walls, crates and the player.
const WALL_LAYER: int = 1
## A raised deck in the middle to fight over, with a ramp up from each side's end.
const DECK_CENTRE: Vector3 = Vector3(4.0, 0.0, 0.0)
const DECK_SIZE: Vector3 = Vector3(8.0, 2.0, 6.0)
const RAMP_WIDTH: float = 3.0
const RAMP_RUN: float = 4.5

var rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Set before adding to the tree to repeat a fight; 0 picks a new one each time.
var rng_seed: int = 0
var cover: CoverField = CoverField.new()
var bots: Array[Bot] = []

var _region: NavigationRegion3D = NavigationRegion3D.new()
var _sound: AudioStreamWAV = WeaponView.make_shot()
var _cover_checked: bool = false


func _build() -> void:
	if rng_seed == 0:
		rng.randomize()
	else:
		rng.seed = rng_seed
	_region.name = "Ground"
	add_child(_region)
	_solids = _region
	_build_ground(FIELD)
	var index: int = 0
	for at: Vector3 in LOW_WALLS:
		_wall("LowWall%d" % index, at, LOW_SIZE)
		if at.z != 0.0:
			_wall("LowWallFar%d" % index, Vector3(at.x, 0.0, -at.z), LOW_SIZE)
		index += 1
	for at: Vector3 in TALL_WALLS:
		_wall("TallWall%d" % index, at, TALL_SIZE)
		index += 1
	_build_deck()
	_bake()
	player.position = SPAWNS[BLUE] + Vector3(2.0, 0.0, 0.0)
	player.spawn_point = player.position
	for i: int in SQUAD_SIZE - 1:
		_spawn(BLUE, i)
	for i: int in SQUAD_SIZE:
		_spawn(RED, i)


func _physics_process(delta: float) -> void:
	# The navigation map is ready a frame or two after baking.
	if not _cover_checked and _reachable(SPAWNS[RED]):
		_cover_checked = true
		cover.prune(_reachable)
	for bot: Bot in bots:
		bot.step(delta)


func spawn_of(team: int) -> Vector3:
	return SPAWNS[team]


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


## Whether a soldier can walk from blue's spawn to stand at a point.
func _reachable(point: Vector3) -> bool:
	var route: PackedVector3Array = path(SPAWNS[BLUE], point)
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
	projectiles.fire(muzzle, velocity, weapon, RID())
	var sound: AudioStreamPlayer3D = soldier.get_node("Shot") as AudioStreamPlayer3D
	sound.pitch_scale = rng.randf_range(0.9, 1.1)
	sound.play()


func _build_deck() -> void:
	var color: Color = Color(0.45, 0.5, 0.58)
	var deck: StaticBody3D = _block(
		"Deck", DECK_SIZE, DECK_CENTRE + Vector3.UP * DECK_SIZE.y * 0.5, color
	)
	deck.set_meta(&"material", &"concrete")
	var reach: float = DECK_SIZE.z * 0.5 + RAMP_RUN
	for side: float in [1.0, -1.0]:
		var foot: Vector3 = DECK_CENTRE + Vector3(0.0, 0.0, side * reach)
		var ramp: StaticBody3D = _ramp(
			"RampBlue" if side > 0.0 else "RampRed",
			foot,
			RAMP_RUN,
			DECK_SIZE.y,
			color,
			side < 0.0,
			RAMP_WIDTH
		)
		ramp.set_meta(&"material", &"concrete")
	# Parapets either side of each ramp head, to fight from.
	var length: float = (DECK_SIZE.x - RAMP_WIDTH) * 0.5
	var index: int = 0
	for x: float in [-1.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			var at: Vector3 = (
				DECK_CENTRE
				+ Vector3(
					x * (DECK_SIZE.x - length) * 0.5, DECK_SIZE.y, z * (DECK_SIZE.z * 0.5 - 0.2)
				)
			)
			_wall("Parapet%d" % index, at, Vector3(length, LOW_SIZE.y, 0.4))
			index += 1


func _wall(node_name: String, at: Vector3, size: Vector3) -> void:
	var centre: Vector3 = at + Vector3.UP * size.y * 0.5
	_cover(node_name, size, centre, &"concrete")
	cover.add_wall(centre, size)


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
	soldier.position = SPAWNS[team] + Vector3((slot - 1.5) * 4.0, 0.0, 0.0)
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
