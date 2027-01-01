extends GdUnitTestSuite

var _land: Terrain = Terrain.grow(5, 256000.0, 65)
var _hubs: Array[Hub] = Hub.settle(_land)
var _net: Transport = Transport.build(_land, _hubs)


func test_every_hub_is_reached() -> void:
	var beside: Dictionary[int, Array] = {}
	for link: Array in _net.links():
		for end: Array in [[link[0], link[1]], [link[1], link[0]]]:
			if not beside.has(end[0]):
				beside[end[0]] = []
			beside[end[0]].append(end[1])
	var seen: Dictionary[int, bool] = {_hubs[0].point: true}
	var queue: Array[int] = [_hubs[0].point]
	while not queue.is_empty():
		for next: int in beside.get(queue.pop_back(), []):
			if not seen.has(next):
				seen[next] = true
				queue.append(next)
	assert_int(_hubs.size()).is_greater(5)
	for hub: Hub in _hubs:
		assert_bool(seen.has(hub.point)).is_true()


func test_no_road_climbs_past_the_wall() -> void:
	for link: Array in _net.links():
		if link[2] != Transport.Mode.ROAD:
			continue
		var apart: float = _land.point_of(link[0]).distance_to(_land.point_of(link[1]))
		var grade: float = absf(_land.heights[link[0]] - _land.heights[link[1]]) / apart
		assert_float(grade).is_less_equal(Transport.MAX_GRADE * Transport.GRADE_WALL + 0.001)


func test_hubs_stand_on_land_and_apart() -> void:
	for i: int in _hubs.size():
		assert_bool(_land.is_sea(_hubs[i].point)).is_false()
		for j: int in i:
			var least: float = Hub.SPACING[2] * _land.spacing
			assert_float(_hubs[i].at.distance_to(_hubs[j].at)).is_greater_equal(least - 1.0)


func test_the_same_land_gives_the_same_network() -> void:
	assert_dict(Transport.build(_land, Hub.settle(_land)).flow).is_equal(_net.flow)


func test_trade_falls_with_distance() -> void:
	var near: Hub = Hub.new()
	var far: Hub = Hub.new()
	var home: Hub = Hub.new()
	for hub: Hub in [near, far, home]:
		hub.people = 1000.0
	near.at = Vector2(10000, 0)
	far.at = Vector2(50000, 0)
	assert_float(Transport.trade(home, near)).is_greater(Transport.trade(home, far))
