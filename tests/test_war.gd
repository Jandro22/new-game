extends GdUnitTestSuite
## Uses the saved continent, so these are checks on the real map too.

var _net: SupplyNet = SupplyNet.build(Continent.open())


func _run(days: float) -> War:
	var war: War = War.start(_net)
	war.advance(days * War.DAY)
	return war


func test_vehicles_are_never_made_or_forgotten() -> void:
	var war: War = _run(14.0)
	var count: int = 0
	for faction: int in Theatre.FACTIONS:
		for number: int in _net.fleet_of(faction):
			count += number
	assert_int(war.vehicles.size()).is_equal(count)
	var gone: int = 0
	for vehicle: War.Vehicle in war.vehicles:
		gone += int(vehicle.state == War.State.LOST)
	assert_int(gone).is_equal(war.lost[0] + war.lost[1] + war.lost[2])


func test_the_same_seed_fights_the_same_war() -> void:
	assert_array(_run(7.0).captures).is_equal(_run(7.0).captures)


func test_every_faction_gets_going() -> void:
	var war: War = _run(14.0)
	var held: Array[int] = [0, 0, 0]
	for base: War.Base in war.bases:
		if base.faction >= 0:
			held[base.faction] += 1
		for good: float in base.stock:
			assert_float(good).is_greater_equal(0.0)
	for count: int in held:
		assert_int(count).is_greater_equal(5)


func test_capture_conserves_ledger_soldiers_and_landing_is_capped() -> void:
	var war: War = War.start(_net, 3)
	var before: int = war.total_ledger_soldiers()
	war.bases[3].faction = Faction.Id.RED
	war.bases[3].ledger = Ledger.create(20, 99, 7)
	var with_defender: int = war.total_ledger_soldiers()
	assert_int(with_defender).is_equal(before + 20)
	# Transfer from faction 0's landing base into node 3: no fresh soldiers created.
	var def_count: int = war.bases[3].ledger.entries.size()
	war.capture(3, Faction.Id.BLUE, 0)
	var accounted: int = war.total_ledger_soldiers() + war.defeated_killed + war.defeated_prisoners
	assert_int(accounted).is_equal(with_defender)
	assert_int(war.defeated_killed + war.defeated_prisoners).is_equal(def_count)
	# Landing zone stock is finite and capped.
	var lz_troops_before: float = war.bases[0].stock[War.Good.TROOPS]
	var drawn: PackedFloat64Array = war._load_for(0, PackedFloat64Array([1e6, 0.0, 0.0, 0.0]), INF)
	assert_float(drawn[War.Good.TROOPS]).is_less_equal(lz_troops_before)


func test_no_more_vehicles_are_handled_than_there_are_bays() -> void:
	var war: War = War.start(_net)
	for hour: int in 100:
		war.advance(hour * War.HOUR)
		for node: int in war.bases.size():
			for mode: int in War.PAYLOAD.size():
				var bays: int = maxi(War.BAYS[_net.types[node] + 1][mode], 1)
				assert_int(war.bases[node].busy[mode]).is_between(0, bays)


func test_an_enemy_fort_closes_its_pass() -> void:
	var war: War = War.start(_net)
	war.expanding = false
	var fort: int = _net.types.find(Theatre.Type.FORT)
	var trips: Array[SupplyNet.Trip] = []
	trips.assign(_net.trips[Journey.Ride.TRUCK][fort])
	var from: int = trips[0].to
	assert_array(war.route(0, Journey.Ride.TRUCK, from, fort)).is_not_empty()
	war.capture(fort, 1)
	for node: int in war.bases.size():
		for trip: SupplyNet.Trip in war.route(0, Journey.Ride.TRUCK, from, node):
			assert_int(trip.to).is_not_equal(fort)
	assert_array(war.route(1, Journey.Ride.TRUCK, from, fort)).is_not_empty()


func test_planes_turn_away_when_their_airfield_falls() -> void:
	var war: War = War.start(_net)
	war.expanding = false
	var field: int = _net.types.find(Theatre.Type.AIRFIELD)
	war.capture(field, 0)
	var plane: War.Vehicle = null
	for vehicle: War.Vehicle in war.vehicles:
		if vehicle.faction == 0 and vehicle.mode == Journey.Ride.PLANE:
			plane = vehicle
	war._send(plane, 0, field, PackedFloat64Array([5.0, 5.0, 5.0, 5.0]))
	while plane.state != War.State.MOVING:
		war.advance(war.now + 300.0)
	war.advance(war.now + 600.0)
	var here: Vector2 = war.where(plane)
	assert_float(here.distance_to(_net.nodes[0].at)).is_greater(1000.0)
	war.capture(field, 1)
	assert_int(plane.state).is_equal(War.State.MOVING)
	assert_float(war.where(plane).distance_to(here)).is_less(1.0)
	assert_int(plane.route[-1].to).is_equal(0)
	war.advance(war.now + 3.0 * War.HOUR)
	assert_int(plane.at).is_equal(0)


func test_a_cut_off_base_runs_dry() -> void:
	var war: War = War.start(_net)
	war.expanding = false
	var fort: int = _net.types.find(Theatre.Type.FORT)
	war.capture(fort, 0)
	war.bases[fort].stock = [100.0, 10.0, 10.0, 10.0]
	for vehicle: War.Vehicle in war.vehicles:
		if vehicle.faction == 0:
			war._lose(vehicle)
	war.advance(10.0 * War.DAY)
	assert_float(war.hours_left(fort)).is_equal_approx(0.0, 0.01)
	assert_float(war.bases[fort].starved).is_greater(War.DAY)


func test_no_faction_is_shut_out_of_the_middle() -> void:
	var audit: WarAudit = WarAudit.of(_net)
	var flows: Array[float] = []
	for faction: int in Theatre.FACTIONS:
		flows.append(audit.sustained(faction))
	assert_float(flows.min() / flows.max()).is_greater(0.6)
