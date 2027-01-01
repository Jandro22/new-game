class_name AirPresence
extends Node3D
## Draws the air force around the player: aircraft on their stands at this site, and any in the
## sky near enough to see. The war and AirForce say where they are.

const SIGHT: float = 3500.0
const STEP_EVERY: float = 1.0

var wing: AirForce
var _world: CampaignWorld
var _flying: Dictionary[String, AircraftModel] = {}
var _parked: Array[Node3D] = []
var _parked_key: String = ""
var _until_step: float = 0.0


func _init(world: CampaignWorld) -> void:
	_world = world
	name = "AirPresence"
	rebuild()


## A fresh wing for the world's current war. The wing is not saved; sorties start over.
func rebuild() -> void:
	wing = AirForce.new(_world.war, 7)
	_clear_parked()


func _process(delta: float) -> void:
	_until_step -= delta
	if _until_step <= 0.0:
		_until_step = STEP_EVERY
		wing.step()
		_park()
	_fly(delta)


## What stands on the ground at a site, as [kind, faction] pairs.
func grounded(node: int) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	for frame: AirForce.Airframe in wing.frames:
		if not frame.airborne and frame.home == node:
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
