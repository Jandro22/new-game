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


func test_slide_boosts_then_slows_on_flat_and_gains_downhill() -> void:
	var start: Vector3 = MovementModel.start_slide(Vector3(0.0, 0.0, -7.0))
	assert_float(start.length()).is_equal_approx(9.0, 0.001)
	var flat: Vector3 = MovementModel.slide(start, Vector3.ZERO, Vector3.UP, 0.5)
	assert_float(flat.length()).is_less(start.length())
	var slope: Vector3 = Vector3(0.0, 1.0, -0.6).normalized()
	var downhill: Vector3 = MovementModel.slide(start, Vector3.ZERO, slope, 0.5)
	assert_float(downhill.length()).is_greater(start.length())


func test_slow_player_cannot_slide() -> void:
	assert_bool(MovementModel.can_start_slide(Vector3(0.0, 0.0, -4.5))).is_false()
