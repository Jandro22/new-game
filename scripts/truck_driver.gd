class_name TruckDriver
extends RefCounted
## Drives a truck along a line: aims at a point ahead (pure pursuit), and slows in time for bends.

const LIMIT: float = Journey.TRUNK_SPEED
const COMFORT: float = 2.2
const BRAKING: float = 1.6
## Keeps to the right of the middle line.
const LANE: float = 1.8
## The friction the comfort and braking figures were chosen for.
const GOOD_GRIP: float = 0.85
## The most speed worth making on a flat tyre.
const FLAT_LIMIT: float = 6.0
## Stops this short of something in the way, and after this many ticks pulls out round it.
const STAND_OFF: float = 7.0
const PATIENCE: int = 360
const PASS_TICKS: int = 600
## How far to the left of its own lane it goes to get by.
const PASSING: float = 3.8

## The middle of the road, in the scene.
var line: PackedVector3Array = PackedVector3Array()
## The point of the line the truck has reached.
var reached: int = 0

var _blocked: int = 0
var _passing: int = 0


func set_line(points: PackedVector3Array, near: Vector3) -> void:
	line = points
	reached = 0
	for i: int in line.size():
		if line[i].distance_squared_to(near) < line[reached].distance_squared_to(near):
			reached = i


func metres_left() -> float:
	return maxf(line.size() - 1 - reached, 0.0) * RoadShape.SPACING


## Moves along the line to the point nearest a place, a little way at a time.
func follow(here: Vector3) -> void:
	for i: int in range(reached, mini(reached + 6, line.size())):
		if line[i].distance_squared_to(here) < line[reached].distance_squared_to(here):
			reached = i


func drive(truck: Truck) -> void:
	if line.size() < 3:
		_stop(truck)
		return
	follow(truck.global_position)
	if metres_left() < 15.0 or truck.harm.driver_down:
		_stop(truck)
		return
	truck.hand_brake = false
	var forward: float = truck.speed()
	var aim: int = mini(
		reached + ceili((7.0 + maxf(forward, 0.0) * 0.7) / RoadShape.SPACING), line.size() - 1
	)
	var along: Vector3 = (line[aim] - line[aim - 1]).normalized()
	_passing = maxi(_passing - 1, 0)
	var lane: float = LANE - (PASSING if _passing > 0 else 0.0)
	var target: Vector3 = truck.to_local(line[aim] + along.cross(Vector3.UP) * lane)
	var away: float = Vector2(target.x, target.z).length()
	var bend: float = atan2(-target.x, -target.z)
	var angle: float = atan(2.0 * Truck.WHEELBASE * sin(bend) / maxf(away, 1.0))
	var most: float = minf(
		Truck.MAX_STEER, atan(Truck.WHEELBASE * Truck.MOST_LATERAL / maxf(forward * forward, 1.0))
	)
	truck.steering = clampf(angle / most, -1.0, 1.0)
	var wanted: float = minf(_safe_speed(truck), _clear_speed(truck, forward))
	truck.throttle = clampf((wanted - forward) * 0.6, -1.0, 1.0)
	if wanted < 0.5 and absf(forward) < 0.5:
		truck.throttle = 0.0
		truck.hand_brake = true


## The fastest speed from which every bend ahead, and the end, can still be slowed for.
func _safe_speed(truck: Truck) -> float:
	var fastest: float = LIMIT
	for wheel: Truck.Wheel in truck.wheels:
		if wheel.flat:
			fastest = FLAT_LIMIT
	var grip: float = clampf(truck.surface_grip / GOOD_GRIP, 0.4, 1.0)
	var comfort: float = COMFORT * grip
	var braking: float = _braking(truck)
	for i: int in range(reached + 1, mini(reached + 20, line.size() - 1)):
		var into: Vector3 = line[i] - line[i - 1]
		var out: Vector3 = line[i + 1] - line[i]
		var turn: float = Vector2(into.x, into.z).angle_to(Vector2(out.x, out.z))
		var bend: float = absf(turn) / RoadShape.SPACING
		var allowed: float = comfort / maxf(bend, 0.0001)
		var away: float = (i - reached - 1) * RoadShape.SPACING
		fastest = minf(fastest, sqrt(allowed + 2.0 * braking * away))
	var left: float = maxf(metres_left() - 15.0, 0.0)
	return minf(fastest, sqrt(2.0 * braking * left) + 0.5)


## How hard the truck can be counted on to slow: less on loose ground, loaded, or going down.
func _braking(truck: Truck) -> float:
	var grip: float = clampf(truck.surface_grip / GOOD_GRIP, 0.4, 1.0)
	var grade: float = -truck.global_basis.z.y
	var load: float = 1.0 - truck.passengers * 0.01
	return clampf(BRAKING * grip * load + Tyre.GRAVITY * grade * 0.6, 0.4, 2.2)


## The speed from which the truck can stop short of whatever stands in its way.
func _clear_speed(truck: Truck, forward: float) -> float:
	var braking: float = _braking(truck)
	var look: float = STAND_OFF + forward * forward / (2.0 * braking) + 6.0
	var from: Vector3 = truck.to_global(Vector3(0.0, 1.3, -4.2))
	var ahead: Vector3 = -truck.global_basis.z
	# Along the way the truck is steering, not only where its nose points.
	ahead = ahead.rotated(truck.global_basis.y, truck.steering * 0.25)
	var ray := PhysicsRayQueryParameters3D.create(
		from, from + ahead * look, 1 | 2 | BotWorldQueries.DYNAMIC_LAYER, [truck.get_rid()]
	)
	var hit: Dictionary = truck.get_world_3d().direct_space_state.intersect_ray(ray)
	# A gentle slope is the road rising, not an obstacle.
	if hit.is_empty() or (hit["normal"] as Vector3).y > 0.6:
		_blocked = 0
		return LIMIT
	var room: float = from.distance_to(hit["position"]) - STAND_OFF
	if room < 1.0:
		_blocked += 1
		if _blocked > PATIENCE:
			_blocked = 0
			_passing = PASS_TICKS
	# Pulling out, it creeps past what it was waiting behind.
	if _passing > 0:
		return 3.0
	return sqrt(2.0 * braking * maxf(room, 0.0))


func _stop(truck: Truck) -> void:
	truck.throttle = -1.0 if truck.speed() > 0.5 else 0.0
	truck.steering = 0.0
	truck.hand_brake = truck.speed() < 1.0
