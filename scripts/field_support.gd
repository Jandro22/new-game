class_name FieldSupport
extends RefCounted
## Tactical batteries need fit ledger soldiers at the firing position and draw existing supply.

const PERIOD: Array[float] = [22.0, 49.0]
const SCATTER: Array[float] = [3.4, 5.0]
## A battery keeps this many drone flights; a lost airframe costs one and a long wait.
const BATTERIES: int = 4
const DRONE_SIZE: float = 0.5

var stations: Array[Dictionary] = []
var _drones: Array[MeshInstance3D] = []
var _sorties: Array[float] = [0.0, 0.0]
var _charges: Array[int] = [BATTERIES, BATTERIES]
var _watching: bool = false
var _next_sortie: Array[float] = [20.0, 26.0]


func clear() -> void:
	for station: Dictionary in stations:
		for member: Bot in station.crew:
			member.support_post = false
		station.model.queue_free()
	stations.clear()
	for drone: MeshInstance3D in _drones:
		drone.queue_free()
	_drones.clear()
	_sorties = [0.0, 0.0]
	_next_sortie = [20.0, 26.0]
	_charges = [BATTERIES, BATTERIES]


## The other side's drone, if one is up.
func drone_against(team: int) -> MeshInstance3D:
	var other: int = 1 - team
	if other >= _drones.size() or not is_instance_valid(_drones[other]):
		return null
	return _drones[other] if _drones[other].visible else null


func _on_passed(from: Vector3, to: Vector3, _energy: float, _by: RID, side: int) -> void:
	for team: int in _drones.size():
		var drone: MeshInstance3D = _drones[team]
		if side == team or not drone.visible:
			continue
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(drone.position, from, to)
		if closest.distance_to(drone.position) < DRONE_SIZE:
			drone.hide()
			_sorties[team] = 0.0
			_next_sortie[team] += 90.0


func form(arena: Skirmish) -> void:
	clear()
	if not arena.mortars_enabled:
		return
	if not _watching and arena.projectiles != null:
		_watching = true
		arena.projectiles.passed.connect(_on_passed)
	for team: int in 2:
		var crew: Array[Bot] = []
		for bot: Bot in arena.bots:
			if bot.soldier.team == team and bot.reserve_until == 0.0 and bot.soldier.is_fit():
				crew.append(bot)
		if crew.size() < 5:
			continue
		_place(arena, [crew[-1], crew[-2]], Ordnance.Kind.MORTAR_81, Vector3(-1.5, 0.0, 1.3))
		if crew.size() >= 14:
			_place(arena, [crew[-3], crew[-4]], Ordnance.Kind.HOWITZER_105, Vector3(1.5, 0.0, 2.2))


func _place(arena: Skirmish, crew: Array[Bot], kind: Ordnance.Kind, offset: Vector3) -> void:
	var at: Vector3 = arena.spawn_of(crew[0].soldier.team) + offset
	var height: float = arena.floor_height(at)
	if is_nan(height) or absf(at.y - height) > 0.65:
		at = crew[0].soldier.position
	else:
		at.y = height
	var model := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.10 if kind == Ordnance.Kind.MORTAR_81 else 0.19
	mesh.bottom_radius = mesh.top_radius + 0.035
	mesh.height = 0.95 if kind == Ordnance.Kind.MORTAR_81 else 1.8
	model.mesh = mesh
	model.material_override = _material(Color("#464c38"))
	model.name = "Mortar" if kind == Ordnance.Kind.MORTAR_81 else "FieldGun"
	model.position = at + Vector3.UP * 0.53
	model.rotation.z = 0.33 if kind == Ordnance.Kind.MORTAR_81 else 0.96
	arena.add_child(model)
	var posts: Array[Vector3] = [at + Vector3.RIGHT * 0.74, at + Vector3.LEFT * 0.74]
	for index: int in crew.size():
		var member: Bot = crew[index]
		if arena.campaign_war == null or not member.soldier.record.has_pose:
			member.soldier.position = posts[index]
		member.support_post = member.soldier.position.distance_to(posts[index]) < 1.6
	(
		stations
		. append(
			{
				"crew": crew,
				"model": model,
				"kind": kind,
				"posts": posts,
				"moving": [false, false],
				"team": crew[0].soldier.team,
				"next": arena.elapsed_time + 12.0 + int(kind) * 19.0,
			}
		)
	)


func snapshot() -> Dictionary:
	var schedules: Dictionary[int, float] = {}
	for station: Dictionary in stations:
		schedules[_key(station)] = station.next
	return {
		"next": schedules,
		"sorties": _sorties.duplicate(),
		"drone_next": _next_sortie.duplicate(),
		"charges": _charges.duplicate(),
	}


func restore(data: Dictionary) -> void:
	if data.is_empty():
		return
	var schedules: Dictionary = data.get("next", {})
	for station: Dictionary in stations:
		station.next = schedules.get(_key(station), station.next)
	_sorties.assign(data.get("sorties", _sorties))
	_next_sortie.assign(data.get("drone_next", _next_sortie))
	_charges.assign(data.get("charges", _charges))


static func _key(station: Dictionary) -> int:
	return int(station.team) * 2 + int(station.kind)


func step(arena: Skirmish, delta: float) -> void:
	for team: int in 2:
		_sorties[team] = maxf(_sorties[team] - delta, 0.0)
		if _sorties[team] > 0.0:
			_update_drone(arena, team)
		elif team < _drones.size():
			_drones[team].hide()
	for station: Dictionary in stations:
		var team: int = station.team
		var kind: Ordnance.Kind = station.kind
		var model: MeshInstance3D = station.model
		var charge: int = 2 if kind == Ordnance.Kind.HOWITZER_105 else 1
		if not _crew_ready(station, arena._supply_count(team, true) >= charge):
			continue
		if arena.elapsed_time < station.next:
			continue
		var target: Vector3 = arena._pick_mortar_target(team)
		if not target.is_finite():
			target = _spot(arena, team)
		if not target.is_finite() or target.distance_to(model.position) < 15.0:
			continue
		var scatter := Vector2.from_angle(arena.rng.randf() * TAU)
		scatter *= arena.rng.randf() * SCATTER[kind]
		target += Vector3(scatter.x, 0.0, scatter.y)
		var ground: float = arena.floor_height(target)
		if not is_nan(ground):
			target.y = ground
		if arena.projectiles.atmosphere.daylight() < 0.3 and _flare(arena, target):
			arena._draw(team, charge, true)
			station.next = arena.elapsed_time + PERIOD[kind]
			continue
		var launch: Vector3 = model.position + Vector3.UP * 0.55
		var offset: Vector3 = target - launch
		arena._draw(team, charge, true)
		station.next = arena.elapsed_time + PERIOD[kind]
		arena.call_mortar(target, team, kind, offset.length(), atan2(offset.z, offset.x), launch)


## At night a tube lights the enemy up first, if nothing is burning over them already.
func _flare(arena: Skirmish, over: Vector3) -> bool:
	var air: Atmosphere = arena.projectiles.atmosphere
	for flare: Dictionary in air.flares:
		if over.distance_to(flare.at) < Atmosphere.FLARE_RADIUS:
			return false
	air.add_flare(over)
	var light := OmniLight3D.new()
	light.position = over + Vector3.UP * 25.0
	light.omni_range = Atmosphere.FLARE_RADIUS * 1.4
	light.light_energy = 6.0
	light.light_color = Color(1.0, 0.92, 0.75)
	arena.add_child(light)
	var fall: Tween = light.create_tween()
	fall.tween_property(light, "position:y", over.y + 4.0, Atmosphere.FLARE_LIFE)
	fall.tween_callback(light.queue_free)
	return true


func _crew_ready(station: Dictionary, has_ammo: bool) -> bool:
	var crew: Array[Bot] = station.crew
	var able: bool = has_ammo
	for member: Bot in crew:
		able = able and member.soldier.is_fit() and not member.nerve.surrendered
	var ready: bool = able
	for index: int in crew.size():
		var member: Bot = crew[index]
		var post: Vector3 = station.posts[index]
		member.support_post = able and member.soldier.position.distance_to(post) < 1.6
		if able and not member.support_post and not member.nerve.broken:
			if not station.moving[index] or member.state != Bot.State.MOVE:
				member.run_to(post)
				station.moving[index] = true
		ready = (
			ready
			and member.support_post
			and not member.nerve.broken
			and not member.nerve.is_pinned()
		)
	return ready


func _spot(arena: Skirmish, team: int) -> Vector3:
	if _sorties[team] <= 0.0:
		if arena.elapsed_time < _next_sortie[team] or _charges[team] <= 0:
			return Vector3.INF
		_charges[team] -= 1
		_sorties[team] = 14.0
		_next_sortie[team] = arena.elapsed_time + 68.0
	_update_drone(arena, team)
	var drone: MeshInstance3D = _drones[team]
	for bot: Bot in arena.bots:
		if bot.soldier.team == team or not bot.soldier.is_fit():
			continue
		var head: Vector3 = bot.soldier.part("Head").global_position
		if (
			drone.position.distance_squared_to(head) < 2500.0
			and arena.clear_line(drone.position, head)
			and arena.projectiles.atmosphere.can_see(drone.position, head)
		):
			return bot.soldier.position
	return Vector3.INF


func _update_drone(arena: Skirmish, team: int) -> void:
	while _drones.size() <= team:
		var drone := MeshInstance3D.new()
		var frame := BoxMesh.new()
		frame.size = Vector3(0.75, 0.14, 0.48)
		drone.mesh = frame
		drone.material_override = _material(Color("#384139"))
		drone.name = "ObservationDrone"
		arena.add_child(drone)
		drone.visible = false
		_drones.append(drone)
	var side: float = float(team * 2 - 1)
	# It circles over wherever the other side was last found, drifting with the wind.
	var center: Vector3 = _enemy_centre(arena, team) + arena.projectiles.atmosphere.wind * 0.3
	var arc: float = arena.elapsed_time * 0.43 + side * PI * 0.5
	var drone: MeshInstance3D = _drones[team]
	drone.position = center + Vector3(cos(arc) * 23.0, 17.0, sin(arc) * 23.0)
	drone.rotation.y = -arc
	drone.show()


func _enemy_centre(arena: Skirmish, team: int) -> Vector3:
	var total: Vector3 = Vector3.ZERO
	var count: int = 0
	for bot: Bot in arena.bots:
		if bot.soldier.team != team and bot.soldier.is_fit():
			total += bot.soldier.position
			count += 1
	return total / count if count > 0 else arena.spawn_of(1 - team)


static func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	return material
