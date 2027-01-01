extends GdUnitTestSuite

var _continent: Continent = Continent.open()
var _net: SupplyNet = SupplyNet.build(_continent)


func _passage() -> Passage:
	var war: War = War.start(_net)
	war.advance(5.0 * War.DAY)
	war.expanding = false
	for node: int in range(Theatre.FACTIONS, war.bases.size()):
		if war.bases[node].faction == 0:
			var found: Passage = Passage.plan(war, _continent, 0, 0, node)
			if found != null and found.seconds_left() > 4.0 * War.HOUR:
				found.observe_contacts = false
				return found
	return null


func test_sleeping_an_hour_moves_the_truck_and_the_war_an_hour() -> void:
	var passage: Passage = _passage()
	var war_before: float = passage.war.now
	var left: float = passage.seconds_left()
	assert_int(passage.sleep(War.HOUR)).is_equal(Passage.Wake.RESTED)
	assert_float(passage.war.now - war_before).is_equal_approx(War.HOUR, 1.0)
	assert_float(left - passage.seconds_left()).is_equal_approx(War.HOUR, 1.0)


func test_sleeping_until_arrival_takes_the_whole_trip() -> void:
	var passage: Passage = _passage()
	var before: float = passage.war.now
	var left: float = passage.seconds_left()
	assert_int(passage.sleep(INF)).is_equal(Passage.Wake.ARRIVED)
	assert_bool(passage.has_arrived()).is_true()
	assert_float(passage.war.now - before).is_equal_approx(left, 2.0)


func test_you_are_woken_when_the_base_falls() -> void:
	var passage: Passage = _passage()
	passage.sleep(War.HOUR)
	passage.war.capture(passage.target, 1)
	assert_int(passage.sleep(INF)).is_equal(Passage.Wake.BASE_LOST)
	assert_bool(passage.has_arrived()).is_false()


func test_place_and_progress_agree() -> void:
	var passage: Passage = _passage()
	passage.move_to(3, 0.25)
	assert_vector(passage.place()).is_equal_approx(Vector2(3.0, 0.25), Vector2.ONE * 0.01)


func test_base_loss_takes_precedence_over_arrival_on_the_last_step() -> void:
	var passage: Passage = _passage()
	passage.progress = passage.times[-1] - 10.0
	passage.war.capture(passage.target, 1)
	assert_int(passage.sleep(INF)).is_equal(Passage.Wake.BASE_LOST)


func test_ride_then_take_the_wheel_then_sleep_to_the_end() -> void:
	var trip: RoadTrip = auto_free(RoadTrip.new())
	add_child(trip)
	while not trip._settled:
		await get_tree().process_frame
	assert_object(trip.player.seat).is_same(trip.truck.bed_seats[0])
	for i: int in 240:
		await get_tree().physics_frame
	assert_float(trip.truck.speed()).is_greater(3.0)
	assert_float(trip.player.global_position.distance_to(trip.truck.global_position)).is_less(5.0)
	trip._take_seat(0)
	assert_bool(trip.player.hands_free).is_false()
	trip.passage.observe_contacts = false
	await trip._sleep(INF)
	assert_bool(trip.passage.has_arrived()).is_true()
	assert_float(trip.truck.global_basis.y.y).is_greater(0.9)
	var deck: float = trip.driver.line[trip.driver.reached].y
	assert_float(absf(trip.truck.global_position.y - deck)).is_less(3.0)
