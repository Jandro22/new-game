extends GdUnitTestSuite

const WIDTH: float = 200000.0

var _land: Terrain = Terrain.grow(3, WIDTH, 33)


func test_all_water_reaches_the_sea() -> void:
	var at_sea: float = 0.0
	for id: int in _land.receivers.size():
		if _land.receivers[id] == id:
			assert_bool(_land.is_sea(id)).is_true()
			at_sea += _land.drainage[id]
	var whole: float = 0.0
	for id: int in _land.rain.size():
		whole += _land.rain[id] * _land.spacing * _land.spacing
	assert_float(at_sea).is_equal_approx(whole, whole * 0.001)


func test_the_same_seed_grows_the_same_land() -> void:
	assert_array(Terrain.grow(3, WIDTH, 33).heights).is_equal(_land.heights)


func test_rivers_settle_at_the_slope_theory_predicts() -> void:
	# At rest, uplift equals K A^m S. Creep blurs hillslopes, so look at the large rivers only.
	var land: Terrain = Terrain.grow(3, WIDTH, 33)
	for step: int in 150:
		land.erode(Terrain.STEP_YEARS)
	land.drain()
	var ratios: Array[float] = []
	for id: int in land.receivers.size():
		var down: int = land.receivers[id]
		if down == id or land.drainage[id] < 3.0e8 or land.heights[id] <= land.heights[down]:
			continue
		var fall: float = (land.heights[id] - land.heights[down]) / land._lengths[id]
		var soft: float = Terrain.ERODIBILITY * (1.6 - 1.2 * land.hardness[id])
		var wear: float = soft * sqrt(land.drainage[id]) * fall
		if land.uplift[id] > 1.0e-4:
			ratios.append(wear / land.uplift[id])
	ratios.sort()
	assert_int(ratios.size()).is_greater(10)
	assert_float(ratios[floori(ratios.size() * 0.5)]).is_between(0.7, 1.6)


func test_a_pad_is_level() -> void:
	var land: Terrain = Terrain.grow(3, WIDTH, 33)
	land.flatten(Vector2(200, 100), 80.0)
	var level: float = land.height(Vector2(200, 100))
	for offset: Vector2 in [Vector2(70, 0), Vector2(0, -75), Vector2(-40, 40)]:
		assert_float(land.height(Vector2(200, 100) + offset)).is_equal_approx(level, 0.01)


func test_river_flow_dampens_micro_roughness() -> void:
	var land: Terrain = Terrain.grow(3, WIDTH, 33)
	var at := Vector2(1200.0, 800.0)
	land.drainage.fill(0.0)
	var dry: float = land._roughness(at, 100.0)
	land.drainage.fill(Transport.BRIDGE_FLOW * Terrain.SECONDS_A_YEAR * 4.0)
	var river: float = land._roughness(at, 100.0)
	assert_float(absf(dry)).is_greater(0.0001)
	assert_float(river).is_equal_approx(dry * 0.2, 0.001)
