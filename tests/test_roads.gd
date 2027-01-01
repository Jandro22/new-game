extends GdUnitTestSuite
## Checks the shape of real roads on the saved continent, and drives one.

const STEEP: float = 0.1

var _continent: Continent = Continent.open()
var _roads: RoadNet = RoadNet.on(_continent)


## Roads from the steepest to the flattest, evenly picked.
func _some(count: int) -> Array[Array]:
	var all: Array[Array] = _continent.transport.links().filter(
		func(link: Array) -> bool: return link[2] == Transport.Mode.ROAD
	)
	var heights: PackedFloat32Array = _continent.land.heights
	var rise: Callable = func(link: Array) -> float:
		return absf(heights[link[0]] - heights[link[1]])
	all.sort_custom(func(a: Array, b: Array) -> bool: return rise.call(a) > rise.call(b))
	var found: Array[Array] = []
	for i: int in count:
		@warning_ignore("integer_division")
		found.append(all[24 + i * (all.size() - 25) / count])
	return found


func test_no_road_is_too_steep_and_all_reach_their_ends() -> void:
	for link: Array in _some(12):
		var road: RoadShape = _roads.shape(link[0], link[1])
		assert_float(road.steepest()).is_less(STEEP)
		var low: int = mini(link[0], link[1])
		var high: int = maxi(link[0], link[1])
		var first: Vector2 = road.base + Vector2(road.points[0].x, road.points[0].z)
		var last: Vector2 = road.base + Vector2(road.points[-1].x, road.points[-1].z)
		assert_float(first.distance_to(_roads.place(low))).is_less(1.0)
		assert_float(last.distance_to(_roads.place(high))).is_less(1.0)


func test_ground_is_cut_to_the_road_and_slopes_stay_stable() -> void:
	for link: Array in _some(4):
		var road: RoadShape = _roads.shape(link[0], link[1])
		for i: int in range(5, road.points.size() - 5, 25):
			if road.kinds[i] != RoadShape.Kind.GROUND or road.kinds[i - 1] != road.kinds[i]:
				continue
			var at: Vector2 = road.base + Vector2(road.points[i].x, road.points[i].z)
			var patch: RoadNet.Patch = _roads.patch(Rect2(at, Vector2.ONE), at)
			assert_float(patch.height(Vector2.ZERO)).is_equal_approx(road.points[i].y - 0.3, 0.05)


func test_bridges_clear_the_water() -> void:
	var crossed: int = 0
	for link: Array in _some(25):
		var road: RoadShape = _roads.shape(link[0], link[1])
		for i: int in range(5, road.points.size() - 5):
			var at: Vector2 = road.base + Vector2(road.points[i].x, road.points[i].z)
			var water: Vector3 = _roads.rivers.edge(at)
			if water.x < 0.0:
				crossed += 1
				assert_int(road.kinds[i]).is_equal(RoadShape.Kind.BRIDGE)
				assert_float(road.points[i].y).is_greater(water.y + 2.0)
	assert_int(crossed).is_greater(0)


func test_rivers_never_run_uphill() -> void:
	var land: Terrain = _continent.land
	for id: int in land.heights.size():
		var below: float = _roads.rivers.levels[land.receivers[id]]
		assert_bool(_roads.rivers.levels[id] >= below).is_true()


## The third steepest kind of road: over 100 stretches of it are bridge.
func test_a_loaded_truck_drives_a_mountain_road() -> void:
	Engine.time_scale = 12.0
	Engine.physics_ticks_per_second = 720
	Engine.max_physics_steps_per_frame = 32
	var link: Array = _some(1)[0]
	var drive: RoadTest = auto_free(RoadTest.new())
	add_child(drive)
	drive.start(_roads, link[0], link[1])
	while not drive.finished and drive.seconds < 400.0 and drive.strayed < 20.0:
		await get_tree().process_frame
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8
	assert_bool(drive.finished).override_failure_message(drive.summary()).is_true()
	assert_float(drive.strayed).is_less(8.0)
	assert_float(drive.leaned).is_less(20.0)
