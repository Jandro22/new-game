extends GdUnitTestSuite

const DELTA: float = 1.0 / 60.0


func test_ground_reaches_speed_and_stops() -> void:
	var velocity: Vector3 = Vector3.ZERO
	for i: int in 30:
		velocity = MovementModel.ground(velocity, Vector3.FORWARD, MovementModel.WALK_SPEED, DELTA)
	assert_float(velocity.length()).is_equal_approx(MovementModel.WALK_SPEED, 0.001)
	for i: int in 30:
		velocity = MovementModel.ground(velocity, Vector3.ZERO, MovementModel.WALK_SPEED, DELTA)
	assert_float(velocity.length()).is_equal_approx(0.0, 0.001)


func test_air_steering_keeps_momentum_without_adding_speed() -> void:
	var velocity: Vector3 = Vector3(0.0, 0.0, -9.0)
	for i: int in 30:
		velocity = MovementModel.air(velocity, Vector3.RIGHT, DELTA)
	assert_float(MovementModel.horizontal(velocity).length()).is_equal_approx(9.0, 0.01)
	assert_float(velocity.x).is_greater(0.0)
	assert_float(velocity.y).is_less(0.0)


func test_hop_height_and_dive_distance() -> void:
	var height: float = MovementModel.JUMP_SPEED ** 2 / (2.0 * MovementModel.GRAVITY)
	assert_float(height).is_equal_approx(0.45, 0.01)
	assert_float(MovementModel.DIVE_DISTANCE).is_equal_approx(1.5, 0.001)
