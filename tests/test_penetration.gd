extends GdUnitTestSuite

const HEAD_ON: Vector3 = Vector3.BACK
const RIFLE: Vector3 = Vector3(0.0, 0.0, -800.0)


func test_thin_layer_is_pierced_and_slows_the_bullet() -> void:
	var result: Penetration.Result = Penetration.resolve(RIFLE, HEAD_ON, 4.0, false)
	assert_int(result.outcome).is_equal(Penetration.Outcome.PENETRATED)
	assert_float(result.velocity.length()).is_between(400.0, 700.0)


func test_thick_layer_stops_the_bullet() -> void:
	var result: Penetration.Result = Penetration.resolve(RIFLE, HEAD_ON, 24.0, true)
	assert_int(result.outcome).is_equal(Penetration.Outcome.STOPPED)


func test_slant_adds_protection_and_grazing_hits_ricochet() -> void:
	var slanted: Vector3 = Vector3(sin(1.0), 0.0, cos(1.0))
	assert_int(Penetration.resolve(RIFLE, slanted, 6.0, true).outcome).is_equal(
		Penetration.Outcome.STOPPED
	)
	var grazing: Vector3 = Vector3(sin(1.4), 0.0, cos(1.4))
	var glance: Penetration.Result = Penetration.resolve(RIFLE, grazing, 6.0, true)
	assert_int(glance.outcome).is_equal(Penetration.Outcome.RICOCHET)
	assert_float(glance.velocity.dot(grazing)).is_greater(0.0)


func test_box_exit_measures_the_path_through() -> void:
	var size: Vector3 = Vector3(2.0, 2.0, 0.1)
	var straight: float = Penetration.box_exit(Vector3(0, 0, 0.05), Vector3.FORWARD, size)
	assert_float(straight).is_equal_approx(0.1, 0.0001)
	var diagonal: Vector3 = Vector3(1.0, 0.0, -1.0).normalized()
	var slant: float = Penetration.box_exit(Vector3(0, 0, 0.05), diagonal, size)
	assert_float(slant).is_equal_approx(0.1 * sqrt(2.0), 0.0001)
