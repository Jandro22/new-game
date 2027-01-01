class_name AirPresence
extends Node3D
## Draws the air force around the player: aircraft on their stands at this site, and any in the
## sky near enough to see. The war and AirForce say where they are.

const SIGHT: float = 3500.0
const STEP_EVERY: float = 1.0
## By kind: bombs or rockets dropped in one pass on the fight at hand, and how far apart.
const SALVO: Array[int] = [0, 0, 4, 5, 0, 2, 0]
const SPACING: float = 7.0
## Nothing is aimed this close to the dropping side's own soldiers.
const DANGER_CLOSE: float = 25.0
const RELEASE: Vector3 = Vector3(60.0, 90.0, 0.0)
const FLAK_EVERY: float = 0.7

var wing: AirForce
var _world: CampaignWorld
var _flying: Dictionary[String, AircraftModel] = {}
var _parked: Array[Node3D] = []
var _parked_key: String = ""
var _until_step: float = 0.0
## Wrecks on their way down, with their velocity.
var _falling: Dictionary[AircraftModel, Vector3] = {}
var _until_flak: float = 0.0
var _rng := RandomNumberGenerator.new()


func _init(world: CampaignWorld) -> void:
	_world = world
	name = "AirPresence"
	rebuild()


## A fresh wing for the world's current war. The wing is not saved; sorties start over.
func rebuild() -> void:
	wing = AirForce.new(_world.war, 7)
	wing.struck.connect(_on_struck)
	wing.downed.connect(_on_downed)
	_clear_parked()


func _process(delta: float) -> void:
	_until_step -= delta
	if _until_step <= 0.0:
		_until_step = STEP_EVERY
		wing.live_node = _world.encounter.node if _world.encounter != null else -1
		wing.step()
		_park()
	_fly(delta)
	_fall(delta)
	_flak(delta)


## What stands on the ground at a site, as [kind, faction] pairs.
func grounded(node: int) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for frame: AirForce.Airframe in wing.frames:
		if not frame.airborne and not frame.lost and frame.home == node:
			found.append(Vector2i(frame.kind, frame.faction))
	for vehicle: War.Vehicle in _world.war.vehicles:
		if (
			vehicle.mode == Journey.Ride.PLANE
			and vehicle.at == node
			and vehicle.state not in [War.State.MOVING, War.State.LOST]
		):
			found.append(Vector2i(Aircraft.Kind.TRANSPORT, vehicle.faction))
	return found


func _park() -> void:
	var site: CampaignDepot = _world.depot
	if site == null or site.stands.is_empty():
		_clear_parked()
		return
	var here: Array[Vector2i] = grounded(_world.site_node)
	var key: String = "%d %s" % [site.get_instance_id(), here]
	if key == _parked_key:
		return
	_clear_parked()
	_parked_key = key
	var free: Array[Layout.Stand] = site.stands.duplicate()
	for unit: Vector2i in here:
		var kind := unit.x as Aircraft.Kind
		for i: int in free.size():
			if free[i].size == Aircraft.stand(kind):
				_parked.append(_stand(kind, unit.y, free[i]))
				free.remove_at(i)
				break


func _stand(kind: Aircraft.Kind, faction: int, at: Layout.Stand) -> Node3D:
	var model := AircraftModel.new(kind, Theatre.COLORS[faction])
	add_child(model)
	model.position = at.at
	model.rotation.y = at.yaw
	var body := StaticBody3D.new()
	body.set_meta(&"material", &"steel")
	var shape := BoxShape3D.new()
	shape.size = Aircraft.BODY[kind]
	var collider := CollisionShape3D.new()
	collider.shape = shape
	collider.position.y = shape.size.y * 0.5 + 0.3
	body.add_child(collider)
	model.add_child(body)
	return model


func _clear_parked() -> void:
	for model: Node3D in _parked:
		remove_child(model)
		model.queue_free()
	_parked.clear()
	_parked_key = ""


func _fly(delta: float) -> void:
	var seen: Dictionary[String, bool] = {}
	for frame: AirForce.Airframe in wing.frames:
		if not frame.airborne:
			continue
		var age: float = _world.war.now - frame.since
		var here: Vector3 = AirForce.place(frame, age)
		_show(
			"a%d" % frame.id,
			frame.kind,
			frame.faction,
			here,
			AirForce.place(frame, age + 0.5),
			seen
		)
	for vehicle: War.Vehicle in _world.war.vehicles:
		if vehicle.mode != Journey.Ride.PLANE or vehicle.state != War.State.MOVING:
			continue
		var here: Vector3 = _cargo_place(vehicle)
		var bound: Vector2 = _world.war.net.nodes[vehicle.route[-1].to].at
		var ahead: Vector2 = Vector2(here.x, here.y).move_toward(bound, 60.0)
		_show(
			"t%d" % vehicle.id,
			Aircraft.Kind.TRANSPORT,
			vehicle.faction,
			here,
			Vector3(ahead.x, ahead.y, here.z),
			seen
		)
	for key: String in _flying.keys():
		if not seen.has(key):
			_flying[key].queue_free()
			_flying.erase(key)
		else:
			_flying[key].spin(delta)


## A cargo plane on the map, climbing after takeoff and letting down before landing.
func _cargo_place(vehicle: War.Vehicle) -> Vector3:
	var at: Vector2 = _world.war.where(vehicle)
	var from: Vector2 = _world.war.net.nodes[vehicle.at].at
	var bound: Vector2 = _world.war.net.nodes[vehicle.route[-1].to].at
	var clear: float = minf(at.distance_to(from), at.distance_to(bound)) / AirForce.CLIMB
	return Vector3(at.x, at.y, Aircraft.HEIGHT[Aircraft.Kind.TRANSPORT] * minf(clear, 1.0))


func _show(
	key: String,
	kind: Aircraft.Kind,
	faction: int,
	here: Vector3,
	next: Vector3,
	seen: Dictionary[String, bool]
) -> void:
	var at: Vector3 = _world.air_position(here)
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null or camera.global_position.distance_to(at) > SIGHT:
		return
	seen[key] = true
	if not _flying.has(key):
		var model := AircraftModel.new(kind, Theatre.COLORS[faction])
		model.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		add_child(model)
		_flying[key] = model
	var shown: AircraftModel = _flying[key]
	shown.position = at
	var course: Vector3 = _world.air_position(next) - at
	var flat := Vector2(course.x, course.z)
	if flat.length() > 0.5:
		shown.rotation = Vector3(atan2(course.y, flat.length()), atan2(-course.x, -course.z), 0.0)


## Where a pass falls: an enemy of the aircraft with none of its own side close by.
func target_for(team: int) -> Vector3:
	var field: CampaignDepot = _world.depot
	var open: Array[Vector3] = []
	var friends: Array[Vector3] = []
	for bot: Bot in field.bots:
		if bot.soldier.is_fit() and bot.soldier.team == team:
			friends.append(bot.soldier.position)
	if field.player_team == team:
		friends.append(field.player.position)
	for bot: Bot in field.bots:
		if bot.soldier.team == team or not bot.soldier.is_fit():
			continue
		var at: Vector3 = bot.soldier.position
		if friends.all(func(own: Vector3) -> bool: return own.distance_to(at) > DANGER_CLOSE):
			open.append(at)
	return Vector3.INF if open.is_empty() else open[_rng.randi() % open.size()]


func _on_struck(frame: AirForce.Airframe) -> void:
	var battle: Battle = _world.encounter
	if battle == null:
		return
	var team: int = Skirmish.BLUE if frame.faction == battle.attacker else Skirmish.RED
	var target: Vector3 = target_for(team)
	if not target.is_finite():
		return
	var age: float = _world.war.now - frame.since
	var from: Vector3 = _world.air_position(AirForce.place(frame, age))
	var run := Vector3(target.x - from.x, 0.0, target.z - from.z).normalized()
	var kind: Ordnance.Kind = (
		Ordnance.Kind.HOWITZER_105
		if frame.kind == Aircraft.Kind.BOMBER
		else Ordnance.Kind.MORTAR_81
	)
	for i: int in SALVO[frame.kind]:
		var at: Vector3 = target + run * (i - SALVO[frame.kind] * 0.5) * SPACING
		var release: Vector3 = at - run * RELEASE.x + Vector3.UP * (RELEASE.y + i * 6.0)
		_world.depot.call_mortar(
			at, team, kind, release.distance_to(at), atan2(run.z, run.x), release
		)
	var ours: bool = _world.depot.player_team == team
	if _world.depot.player_team >= 0:
		_world.hud.radio.say("air_ours" if ours else "air_theirs", not ours)


func _on_downed(frame: AirForce.Airframe, at: Vector3) -> void:
	var key: String = "a%d" % frame.id
	var wreck: AircraftModel = _flying.get(key)
	_flying.erase(key)
	var camera: Camera3D = get_viewport().get_camera_3d()
	var here: Vector3 = _world.air_position(at)
	if wreck == null:
		if camera == null or camera.global_position.distance_to(here) > SIGHT:
			return
		wreck = AircraftModel.new(frame.kind, Theatre.COLORS[frame.faction])
		add_child(wreck)
		wreck.position = here
	var nose: Vector3 = -wreck.basis.z * Aircraft.SPEED[frame.kind] * 0.5
	_falling[wreck] = nose
	_puff(here, 6.0, Color(1.0, 0.55, 0.15), 0.6)
	_world.hud.radio.say("air_down")


func _fall(delta: float) -> void:
	for wreck: AircraftModel in _falling.keys():
		var speed: Vector3 = _falling[wreck] + Vector3.DOWN * Ballistics.GRAVITY * delta
		_falling[wreck] = speed
		wreck.position += speed * delta
		wreck.rotate_object_local(Vector3.FORWARD, delta * 2.5)
		_puff(wreck.position, 2.0, Color(0.12, 0.12, 0.12), 1.5)
		var map: Vector2 = _world.map_position(wreck.position)
		if wreck.position.y > _world.air_position(Vector3(map.x, map.y, 0.0)).y:
			continue
		_puff(wreck.position, 9.0, Color(1.0, 0.5, 0.12), 0.8)
		_world.projectiles.audio.burst(wreck.position)
		_falling.erase(wreck)
		wreck.queue_free()


## Anti-aircraft bursts around whatever is circling a fight.
func _flak(delta: float) -> void:
	_until_flak -= delta
	if _until_flak > 0.0:
		return
	_until_flak = FLAK_EVERY
	for frame: AirForce.Airframe in wing.frames:
		var key: String = "a%d" % frame.id
		var age: float = _world.war.now - frame.since
		var over: bool = age >= frame.circle.x and age < frame.circle.y
		if frame.node < 0 or not over or not _flying.has(key) or _rng.randf() > 0.6:
			continue
		var miss := Vector3(
			_rng.randf_range(-30, 30), _rng.randf_range(-18, 18), _rng.randf_range(-30, 30)
		)
		_puff(_flying[key].position + miss, 3.0, Color(0.1, 0.1, 0.11), 2.5)


## A ball of fire or smoke that swells and fades.
func _puff(at: Vector3, radius: float, color: Color, seconds: float) -> void:
	var puff := MeshInstance3D.new()
	var smoky: bool = maxf(color.r, maxf(color.g, color.b)) < 0.3
	var smoke_material: ShaderMaterial
	var fire_material: StandardMaterial3D
	if smoky:
		var cloud: QuadMesh = WeatherFx._cloud_sheet(Vector2.ONE * radius, Color(color, 0.8))
		puff.mesh = cloud
		smoke_material = (cloud.material as ShaderMaterial).duplicate()
		puff.material_override = smoke_material
	else:
		var mesh := SphereMesh.new()
		mesh.radius = radius * 0.5
		mesh.height = radius
		puff.mesh = mesh
		fire_material = StandardMaterial3D.new()
		fire_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		fire_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		fire_material.albedo_color = Color(color, 0.8)
		puff.material_override = fire_material
	puff.position = at
	add_child(puff)
	var fade: Tween = puff.create_tween().set_parallel()
	fade.tween_property(puff, "scale", Vector3.ONE * 2.2, seconds)
	if smoky:
		fade.tween_method(
			func(alpha: float) -> void:
				smoke_material.set_shader_parameter("tint", Color(color, alpha)),
			0.8,
			0.0,
			seconds
		)
	else:
		fade.tween_property(fire_material, "albedo_color:a", 0.0, seconds)
	fade.chain().tween_callback(puff.queue_free)
