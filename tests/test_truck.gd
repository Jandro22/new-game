extends GdUnitTestSuite
## Drives the truck on flat and sloping ground, and checks it against hand calculations.

var _world: Node3D
var _truck: Truck


## Runs physics faster than real time. Each step is still a sixtieth of a second.
func before() -> void:
	Engine.time_scale = 8.0
	Engine.physics_ticks_per_second = 480


func after() -> void:
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60


func before_test() -> void:
	_world = auto_free(Node3D.new())
	add_child(_world)


func _place(grade: float = 0.0, material: StringName = &"concrete") -> void:
	var floor_body: StaticBody3D = StaticBody3D.new()
	floor_body.set_meta(&"material", material)
	var shape: CollisionShape3D = CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	(shape.shape as BoxShape3D).size = Vector3(60.0, 1.0, 1600.0)
	floor_body.add_child(shape)
	floor_body.rotation.x = atan(grade)
	floor_body.position = floor_body.basis * Vector3(0.0, -0.5, 0.0)
	_world.add_child(floor_body)
	_truck = Truck.new()
	_truck.rotation.x = atan(grade)
	_truck.position = floor_body.basis * Vector3(0.0, 0.3, 0.0)
	_world.add_child(_truck)


func _run(seconds: float) -> void:
	for i: int in roundi(seconds * 60.0):
		await get_tree().physics_frame


func test_springs_carry_the_weight() -> void:
	_place()
	await _run(3.0)
	var carried: float = 0.0
	for wheel: Truck.Wheel in _truck.wheels:
		carried += wheel.load
		assert_float(wheel.pressed).is_between(0.05, Truck.TRAVEL)
	assert_float(carried).is_equal_approx(_truck.mass * 9.8, _truck.mass * 0.2)


func test_a_parked_truck_does_not_creep_on_a_hill() -> void:
	_place(0.15)
	await _run(2.0)
	var before: Vector3 = _truck.global_position
	await _run(4.0)
	assert_float(_truck.global_position.distance_to(before)).is_less(0.05)


func test_reaches_road_speed_then_stops() -> void:
	_place()
	_truck.hand_brake = false
	_truck.throttle = 1.0
	await _run(14.0)
	assert_float(_truck.speed() * 3.6).is_between(45.0, 90.0)
	assert_int(_truck.gear).is_greater(1)
	var from: float = _truck.speed()
	var start: Vector3 = _truck.global_position
	_truck.throttle = -1.0
	while _truck.speed() > 0.5:
		await get_tree().physics_frame
	# Loaded army trucks stop at 5 to 8 m/s2 on dry road.
	var slowing: float = from * from / (2.0 * start.distance_to(_truck.global_position))
	assert_float(slowing).is_between(4.5, 8.5)


func test_climbs_a_main_road_grade() -> void:
	_place(0.08)
	_truck.passengers = Truck.SEATS
	_truck.hand_brake = false
	_truck.throttle = 1.0
	await _run(20.0)
	assert_float(_truck.speed() * 3.6).is_between(25.0, 65.0)


func test_turns_left_without_rolling_over() -> void:
	_place()
	_truck.hand_brake = false
	_truck.throttle = 0.6
	await _run(5.0)
	_truck.steering = 1.0
	await _run(1.5)
	assert_float(_truck.angular_velocity.y).is_greater(0.1)
	assert_float(_truck.global_basis.y.y).is_greater(0.97)


func test_magic_formula_peaks_then_falls() -> void:
	assert_float(Tyre.grip(0.0, 0.8)).is_equal(0.0)
	assert_float(Tyre.grip(0.2, 0.8)).is_greater(0.75)
	assert_float(Tyre.grip(1.5, 0.8)).is_less(Tyre.grip(0.2, 0.8))
	assert_float(Tyre.grip(-0.2, 0.8)).is_equal_approx(-Tyre.grip(0.2, 0.8), 0.001)
