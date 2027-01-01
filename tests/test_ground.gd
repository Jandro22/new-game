extends GdUnitTestSuite
## The ground's small shape and the side tracks: repeatable, and clear of settlements.

var _continent: Continent = Continent.open()


func test_relief_and_ditches_are_the_same_every_time_and_small() -> void:
	for i: int in 200:
		var at := Vector2(i * 137.0 - 9000.0, i * 53.0)
		var first: float = GroundDetail.relief(at, 0.2, 0.8)
		assert_float(GroundDetail.relief(at, 0.2, 0.8)).is_equal(first)
		assert_float(absf(first)).is_less(3.0)
	assert_float(GroundDetail.ditch(0.0)).is_equal(0.0)
	assert_float(GroundDetail.ditch(GroundDetail.DITCH_AT)).is_equal(GroundDetail.DITCH_DEPTH)


func test_side_tracks_leave_their_road_and_come_out_the_same() -> void:
	var net: RoadNet = RoadNet.on(_continent)
	var other: RoadNet = RoadNet.on(_continent)
	var road: RoadShape = net.shapes_in(Rect2(_continent.theatre.landings[0].at, Vector2.ONE))[0]
	var tracks: Array = net.tracks_off(road)
	assert_int(tracks.size()).is_greater(0)
	var again: Array = other.tracks_off(
		other.shapes_in(Rect2(_continent.theatre.landings[0].at, Vector2.ONE))[0]
	)
	assert_int(again.size()).is_equal(tracks.size())
	for i: int in tracks.size():
		var track: TrackNet.Track = tracks[i]
		assert_array(Array((again[i] as TrackNet.Track).points)).is_equal(Array(track.points))
		var start := Vector2(track.points[0].x, track.points[0].z) - road.base
		var nearest: float = INF
		for point: Vector3 in road.points:
			nearest = minf(nearest, start.distance_to(Vector2(point.x, point.z)))
		assert_float(nearest).is_less(0.5)
