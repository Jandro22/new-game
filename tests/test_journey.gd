extends GdUnitTestSuite

var _land: Terrain = Terrain.grow(5, 256000.0, 65)
var _net: Transport = Transport.build(_land, Hub.settle(_land))
var _theatre: Theatre = Theatre.plan(_land, _net)


func _planner() -> Journey.Planner:
	var fields: Array[int] = []
	for hub: Hub in _theatre.landings:
		fields.append(hub.point)
	for site: Theatre.Site in _theatre.sites:
		if site.type == Theatre.Type.AIRFIELD:
			fields.append(site.hub.point)
	return Journey.Planner.new(_land, _net, fields)


func test_factions_land_at_separate_ports_and_bases_stand_elsewhere() -> void:
	assert_int(_theatre.landings.size()).is_equal(Theatre.FACTIONS)
	for hub: Hub in _theatre.landings:
		assert_int(hub.kind).is_equal(Hub.Kind.PORT)
		for site: Theatre.Site in _theatre.sites:
			assert_object(site.hub).is_not_same(hub)


func test_every_journey_is_unbroken_and_no_faster_than_its_vehicles() -> void:
	var planner: Journey.Planner = _planner()
	var top: Array[float] = [
		Journey.TRUNK_SPEED, Journey.BOAT_SPEED, Journey.SHIP_SPEED, Journey.PLANE_SPEED
	]
	var made: int = 0
	for site: Theatre.Site in _theatre.sites:
		for means: int in Journey.Means.size():
			var start: int = _theatre.landings[0].point
			var trip: Journey = planner.plan(start, site.hub.point, means as Journey.Means)
			if trip == null:
				continue
			made += 1
			var at: int = start
			for leg: Journey.Leg in trip.legs:
				assert_int(leg.points[0]).is_equal(at)
				at = leg.points[-1]
				assert_float(leg.length / leg.time).is_less_equal(top[leg.ride] + 0.01)
			assert_int(at).is_equal(site.hub.point)
	assert_int(made).is_greater(_theatre.sites.size())


func test_going_by_land_never_leaves_the_ground() -> void:
	var planner: Journey.Planner = _planner()
	for site: Theatre.Site in _theatre.sites:
		var trip: Journey = planner.plan(
			_theatre.landings[0].point, site.hub.point, Journey.Means.LAND
		)
		if trip != null:
			for leg: Journey.Leg in trip.legs:
				assert_int(leg.ride).is_equal(Journey.Ride.TRUCK)


func test_the_heap_returns_lowest_first() -> void:
	var heap: MinHeap = MinHeap.new()
	for key: float in [5.0, 1.0, 4.0, 2.0, 3.0]:
		heap.push(key, int(key))
	var order: Array[int] = []
	while not heap.is_empty():
		order.append(heap.pop())
	assert_array(order).is_equal([1, 2, 3, 4, 5])
