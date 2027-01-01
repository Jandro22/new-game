extends GdUnitTestSuite
## Shoots the gallery soldiers with real physics.

var _range: TestRange
var _hits: Array[ProjectileWorld.Impact] = []


func before_test() -> void:
	_hits = []
	_range = auto_free(TestRange.new())
	add_child(_range)
	_range.projectiles.impacted.connect(
		func(hit: ProjectileWorld.Impact) -> void: _hits.append(hit)
	)
	await _frames(5)


func test_three_chest_shots_kill_an_unarmored_soldier() -> void:
	var soldier: Soldier = _range.soldiers["Bare"]
	for i: int in 2:
		await _shoot(soldier, "Chest")
	assert_bool(soldier.is_alive()).is_true()
	await _shoot(soldier, "Chest")
	assert_bool(soldier.is_alive()).is_false()


func test_plate_stops_the_first_round_then_wears_through() -> void:
	var soldier: Soldier = _range.soldiers["Armored"]
	await _shoot(soldier, "Chest")
	assert_bool(_hits[0].armored).is_true()
	assert_int(_hits[0].outcome).is_equal(Penetration.Outcome.STOPPED)
	var shots: int = 1
	while soldier.is_alive() and shots < 12:
		await _shoot(soldier, "Chest")
		shots += 1
	assert_int(shots).is_between(5, 8)


func test_rounds_pass_wood_but_not_concrete() -> void:
	# From the firing line, through each wall into the soldier behind it.
	await _shoot(_range.soldiers["BehindWood"], "Chest", 20.0)
	assert_str(_hits[0].collider.name).is_equal("WoodWall")
	assert_int(_hits[0].outcome).is_equal(Penetration.Outcome.PENETRATED)
	assert_float(_range.soldiers["BehindWood"].health).is_less(100.0)
	_hits.clear()
	await _shoot(_range.soldiers["BehindConcrete"], "Chest", 20.0)
	assert_str(_hits[0].collider.name).is_equal("ConcreteWall")
	assert_float(_range.soldiers["BehindConcrete"].health).is_equal(100.0)


func test_ricochet_plate_deflects() -> void:
	var plate: Node3D = _range.get_node("RicochetPlate")
	var origin: Vector3 = _range.player.eye_position()
	var aim: Vector3 = origin.direction_to(plate.global_position)
	_range.projectiles.fire(origin, aim * 850.0, _range.player.weapon, _range.player.get_rid())
	await _frames(10)
	assert_int(_hits[0].outcome).is_equal(Penetration.Outcome.RICOCHET)


func test_hit_soldier_flinches_and_recovers() -> void:
	var soldier: Soldier = _range.soldiers["Bare"]
	var chest: SoldierPart = soldier.part("Chest")
	var rest: Vector3 = chest.position
	await _shoot(soldier, "Chest")
	assert_float(chest.position.distance_to(rest)).is_greater(0.005)
	await _frames(90)
	assert_float(chest.position.distance_to(rest)).is_less(0.002)


func test_dead_soldier_falls_in_one_piece_and_joints_bend_the_right_way() -> void:
	var soldier: Soldier = _range.soldiers["Bare"]
	await _shoot(soldier, "Head")
	assert_bool(soldier.is_alive()).is_false()
	await _frames(150)
	assert_float(soldier.part("Head").global_position.y).is_less(0.8)
	for row: Array in Soldier.PARTS:
		var at: Vector3 = soldier.part(row[0]).global_position
		assert_float(at.y).is_between(-0.05, 1.2)
		assert_float(at.distance_to(soldier.global_position)).is_less(3.0)
	for row: Array in Soldier.BALL_JOINTS + Soldier.HINGE_JOINTS:
		var gap: float = soldier.part(row[0]).global_position.distance_to(
			soldier.part(row[1]).global_position
		)
		assert_float(gap).is_less(0.65)
	for side: String in ["L", "R"]:
		assert_float(_bend(soldier, "Thigh" + side, "Shin" + side)).is_between(-10.0, 140.0)
		assert_float(_bend(soldier, "UpperArm" + side, "Forearm" + side)).is_between(-140.0, 10.0)


func test_joints_hold_when_pulled_the_wrong_way() -> void:
	var soldier: Soldier = _range.soldiers["Bare"]
	await _shoot(soldier, "Head")
	var front: Vector3 = soldier.global_basis.z
	var worst_knee: float = 0.0
	var worst_elbow: float = 0.0
	for i: int in 60:
		soldier.part("ShinL").apply_central_force(front * 200.0)
		soldier.part("ForearmL").apply_central_force(-front * 60.0)
		await get_tree().physics_frame
		worst_knee = minf(worst_knee, _bend(soldier, "ThighL", "ShinL"))
		worst_elbow = maxf(worst_elbow, _bend(soldier, "UpperArmL", "ForearmL"))
	assert_float(worst_knee).is_greater(-20.0)
	assert_float(worst_elbow).is_less(20.0)


## Degrees the lower limb has turned about the upper limb's sideways axis.
func _bend(soldier: Soldier, upper: String, lower: String) -> float:
	var turn: Basis = soldier.part(upper).global_basis.inverse() * soldier.part(lower).global_basis
	var down: Vector3 = turn * Vector3.DOWN
	return rad_to_deg(atan2(-down.z, -down.y))


func _shoot(soldier: Soldier, part_name: String, from: float = 3.0) -> void:
	var target: Vector3 = soldier.part(part_name).global_position
	var origin: Vector3 = target + soldier.global_basis.z * from
	var velocity: Vector3 = origin.direction_to(target) * 800.0
	_range.projectiles.fire(origin, velocity, _range.player.weapon, RID())
	await _frames(4)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
