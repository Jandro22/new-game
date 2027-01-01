extends GdUnitTestSuite
## Runs the real range with physics: the player moves, and bullets hit what they should.

var _range: TestRange
var _hits: Array[ProjectileWorld.Impact] = []


func before_test() -> void:
	_hits = []
	_range = auto_free(TestRange.new())
	add_child(_range)
	_range.projectiles.impacted.connect(
		func(hit: ProjectileWorld.Impact) -> void: _hits.append(hit)
	)
	await _frames(20)


func after_test() -> void:
	for action: StringName in [&"move_forward", &"sprint", &"crouch", &"fire"]:
		Input.action_release(action)


func test_player_sprints_then_dives() -> void:
	assert_bool(_range.player.is_on_floor()).is_true()
	Input.action_press(&"move_forward")
	Input.action_press(&"sprint")
	await _frames(40)
	assert_float(_range.player.horizontal_speed()).is_equal_approx(MovementModel.SPRINT_SPEED, 0.1)
	Input.action_press(&"crouch")
	await _frames(4)
	assert_bool(_range.player.sliding).is_true()
	assert_bool(_range.player.prone).is_true()
	assert_float(_range.player.horizontal_speed()).is_equal_approx(
		MovementModel.DIVE_DISTANCE / MovementModel.DIVE_DURATION, 0.1
	)


func test_aimed_shot_hits_the_zeroed_target() -> void:
	var weapon: Weapon = _range.player.weapon
	var target: Vector3 = _range.targets[2].global_position + Vector3(0.0, 0.0, 0.05)
	var origin: Vector3 = _range.player.eye_position()
	var direction: Vector3 = origin.direction_to(target)
	direction = direction.rotated(direction.cross(Vector3.UP).normalized(), weapon.zero_angle())
	_range.projectiles.fire(
		origin, direction * weapon.muzzle_velocity, weapon, _range.player.get_rid()
	)
	await _frames(20)
	assert_int(_hits.size()).is_equal(1)
	assert_object(_hits[0].collider).is_same(_range.targets[2])
	assert_float(_hits[0].position.y).is_equal_approx(target.y, 0.05)
	assert_float(_hits[0].flight_time).is_between(0.11, 0.14)


func test_holding_fire_spends_ammo_and_lands_rounds() -> void:
	_range.player.pitch = -0.2
	Input.action_press(&"fire")
	await _frames(30)
	Input.action_release(&"fire")
	await _frames(40)
	assert_int(_range.player.weapon.ammo).is_less(_range.player.weapon.magazine_size)
	assert_int(_hits.size()).is_greater(0)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
