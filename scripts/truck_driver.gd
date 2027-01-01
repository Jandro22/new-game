class_name TruckDriver
extends RefCounted
## Drives a truck along a line: aims at a point ahead (pure pursuit), and slows in time for bends.

const LIMIT: float = Journey.TRUNK_SPEED
const COMFORT: float = 2.2
const BRAKING: float = 1.6
## Keeps to the right of the middle line.
const LANE: float = 1.8

## The middle of the road, in the scene.
var line: PackedVector3Array = PackedVector3Array()
## The point of the line the truck has reached.
var reached: int = 0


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
	if metres_left() < 15.0:
		_stop(truck)
		return
	truck.hand_brake = false
	var forward: float = truck.speed()
	var aim: int = mini(
		reached + ceili((7.0 + maxf(forward, 0.0) * 0.7) / RoadShape.SPACING), line.size() - 1
	)
	var along: Vector3 = (line[aim] - line[aim - 1]).normalized()
	var target: Vector3 = truck.to_local(line[aim] + along.cross(Vector3.UP) * LANE)
	var away: float = Vector2(target.x, target.z).length()
	var bend: float = atan2(-target.x, -target.z)
	var angle: float = atan(2.0 * Truck.WHEELBASE * sin(bend) / maxf(away, 1.0))
	var most: float = minf(
		Truck.MAX_STEER, atan(Truck.WHEELBASE * Truck.MOST_LATERAL / maxf(forward * forward, 1.0))
	)
	truck.steering = clampf(angle / most, -1.0, 1.0)
	truck.throttle = clampf((_safe_speed() - forward) * 0.6, -1.0, 1.0)


## The fastest speed from which every bend ahead, and the end, can still be slowed for.
func _safe_speed() -> float:
	var fastest: float = LIMIT
	for i: int in range(reached + 1, mini(reached + 20, line.size() - 1)):
		var into: Vector3 = line[i] - line[i - 1]
		var out: Vector3 = line[i + 1] - line[i]
		var turn: float = Vector2(into.x, into.z).angle_to(Vector2(out.x, out.z))
		var bend: float = absf(turn) / RoadShape.SPACING
		var allowed: float = COMFORT / maxf(bend, 0.0001)
		var away: float = (i - reached - 1) * RoadShape.SPACING
		fastest = minf(fastest, sqrt(allowed + 2.0 * BRAKING * away))
	var left: float = maxf(metres_left() - 15.0, 0.0)
	return minf(fastest, sqrt(2.0 * BRAKING * left) + 0.5)


func _stop(truck: Truck) -> void:
	truck.throttle = -1.0 if truck.speed() > 0.5 else 0.0
	truck.steering = 0.0
	truck.hand_brake = truck.speed() < 1.0
