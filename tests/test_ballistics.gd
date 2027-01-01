extends GdUnitTestSuite


func test_drop_without_drag_matches_free_fall() -> void:
	var drop: float = Ballistics.height_at(500.0, 0.0, 0.0, 250.0)
	assert_float(drop).is_equal_approx(-0.5 * Ballistics.GRAVITY * 0.25, 0.01)


func test_drag_slows_the_bullet_and_adds_drop() -> void:
	var next: Array[Vector3] = Ballistics.advance(Vector3.ZERO, Vector3(0, 0, -850), 0.001, 0.5)
	assert_float(next[1].length()).is_between(500.0, 700.0)
	assert_float(Ballistics.height_at(850.0, 0.001, 0.0, 300.0)).is_less(
		Ballistics.height_at(850.0, 0.0, 0.0, 300.0)
	)


func test_zeroed_rifle_is_high_before_the_zero_and_low_after() -> void:
	var angle: float = Ballistics.zero_angle(850.0, 0.001, 100.0)
	assert_float(Ballistics.height_at(850.0, 0.001, angle, 100.0)).is_equal_approx(0.0, 0.002)
	assert_float(Ballistics.height_at(850.0, 0.001, angle, 50.0)).is_greater(0.0)
	assert_float(Ballistics.height_at(850.0, 0.001, angle, 300.0)).is_less(-0.3)


func test_weapon_holds_its_fire_rate_and_reloads() -> void:
	var weapon: Weapon = Weapon.new()
	var shots: int = 0
	for i: int in 120:
		shots += int(weapon.tick(1.0 / 60.0, true))
	assert_int(shots).is_between(21, 23)
	for i: int in 400:
		weapon.tick(1.0 / 60.0, true)
		if weapon.reload_left > 0.0:
			break
	assert_int(weapon.ammo).is_equal(0)
	for i: int in 140:
		weapon.tick(1.0 / 60.0, false)
	assert_int(weapon.ammo).is_equal(weapon.magazine_size)


func test_partial_magazine_survives_reload_and_save() -> void:
	var weapon: Weapon = Weapon.make(Weapon.Kind.RIFLE)
	weapon.spares = 2
	weapon.ammo = 14
	weapon.start_reload()
	weapon.tick(weapon.reload_time, false)
	assert_int(weapon.ammo).is_equal(30)
	assert_bool(14 in weapon.magazines).is_true()
	var saved: Dictionary = WorldSave.new().pack({"weapon": weapon})
	var loaded: Weapon = WorldSave.new().unpack(saved)["weapon"]
	assert_bool(14 in loaded.magazines).is_true()
	loaded.ammo = 9
	loaded.start_reload()
	assert_int(loaded.emergency_reload()).is_equal(9)
	loaded.tick(loaded.reload_left, false)
	assert_bool(9 in loaded.magazines).is_false()
