class_name RoadTest
extends Node3D
## Drives a loaded truck along one real road from end to end and records how it went.

var roads: RoadNet
var landscape: Landscape = Landscape.new()
var truck: Truck = Truck.new()
var driver: TruckDriver = TruckDriver.new()
var road: RoadShape
## Farthest from the middle of the road, and the most the truck leaned.
var strayed: float = 0.0
var leaned: float = 0.0
var seconds: float = 0.0
var finished: bool = false

var _started: bool = false


func start(on: RoadNet, a: int, b: int) -> void:
	roads = on
	road = roads.shape(a, b)
	landscape.roads = roads
	add_child(landscape)
	landscape.move_to(road.base)
	driver.set_line(roads.line([a, b], landscape.origin), Vector3.INF)
	driver.reached = 2
	truck.freeze = true
	truck.passengers = Truck.SEATS
	add_child(truck)
	var along: Vector3 = (driver.line[3] - driver.line[2]).normalized()
	var spot: Vector3 = driver.line[2] + along.cross(Vector3.UP) * TruckDriver.LANE
	truck.transform = Transform3D(Basis.looking_at(along), spot + Vector3.UP * 0.35)


func _process(_delta: float) -> void:
	landscape.follow(truck.global_position)
	if not _started and landscape.is_ready(truck.global_position):
		_started = true
	# The ground must be there before the truck is, however fast the clock runs.
	truck.freeze = not _started or not landscape.is_ready(truck.global_position)


func _physics_process(delta: float) -> void:
	if truck.freeze or finished:
		return
	seconds += delta
	driver.drive(truck)
	var nearest: Vector3 = driver.line[driver.reached]
	var off: Vector3 = truck.global_position - nearest
	var ahead: int = mini(driver.reached + 1, driver.line.size() - 1)
	var along: Vector3 = (driver.line[ahead] - driver.line[ahead - 1]).normalized()
	strayed = maxf(strayed, off.slide(along).length())
	leaned = maxf(leaned, rad_to_deg(truck.global_basis.y.angle_to(Vector3.UP)))
	finished = driver.metres_left() < 15.0 and truck.linear_velocity.length() < 0.5


func summary() -> String:
	return (
		"%.0f m in %.0f s (%.0f km/h), at most %.1f m off the middle, leaned %.0f deg, %s"
		% [
			road.length,
			seconds,
			road.length / maxf(seconds, 1.0) * 3.6,
			strayed,
			leaned,
			(
				"arrived"
				if finished
				else "NOT FINISHED at point %d of %d" % [driver.reached, driver.line.size()]
			),
		]
	)
