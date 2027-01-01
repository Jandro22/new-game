extends GdUnitTestSuite


func test_patrol_detaches_and_returns_the_same_soldiers() -> void:
	var net: SupplyNet = SupplyNet.build(Continent.open())
	var war: War = War.start(net, 7)
	var route: SupplyNet.Trip = null
	for node: int in range(Theatre.FACTIONS, net.nodes.size()):
		for trip: SupplyNet.Trip in net.trips[Journey.Ride.TRUCK][node]:
			if trip.to >= Theatre.FACTIONS:
				route = trip
				break
		if route != null:
			break
	assert_object(route).is_not_null()
	if route == null:
		return
	var home: War.Base = war.bases[route.from]
	home.faction = Faction.Id.RED
	home.upstream = Faction.Id.RED
	home.stock[War.Good.SUPPLIES] = 10.0
	home.ledger = Ledger.create(20, 8)
	war.register_ledger(home.ledger)
	war.bases[route.to].faction = Faction.Id.BLUE
	war.sync_troops_stock(route.from)
	RoadPatrol.review(war, Faction.Id.RED)
	assert_int(war.road_patrols.size()).is_equal(1)
	if war.road_patrols.is_empty():
		return
	var patrol: RoadPatrol = war.road_patrols[0]
	assert_int(home.ledger.fit_count()).is_equal(16)
	assert_int(patrol.roster.fit_count()).is_equal(4)
	var killed: Ledger.Entry = patrol.roster.entries[0]
	killed.health_state = Ledger.HealthState.DEAD
	killed.health = 0.0
	patrol.release(war)
	assert_bool(home.ledger.entries.has(killed)).is_true()
	assert_int(home.ledger.fit_count()).is_equal(19)
	assert_float(home.stock[War.Good.TROOPS]).is_equal_approx(19.0 * War.SOLDIER, 0.001)
	RoadPatrol.review(war, Faction.Id.RED)
	assert_int(war.road_patrols.size()).is_equal(1)
	home.upstream = -1
	RoadPatrol.review(war, Faction.Id.RED)
	assert_int(war.road_patrols.size()).is_equal(0)
	home.upstream = Faction.Id.RED
	RoadPatrol.review(war, Faction.Id.RED)
	assert_int(war.road_patrols.size()).is_equal(1)
	war.capture(route.from, Faction.Id.BLUE)
	assert_int(war.road_patrols.size()).is_equal(0)


func test_contact_and_save_use_the_persistent_patrol() -> void:
	var net: SupplyNet = SupplyNet.build(Continent.open())
	var war: War = War.start(net, 9)
	var patrol: RoadPatrol = RoadPatrol.new()
	patrol.home = 1
	patrol.faction = Faction.Id.RED
	patrol.at = Vector2(1000, 0)
	patrol.until = War.DAY
	patrol.roster = Ledger.create(4, 1)
	war.register_ledger(patrol.roster)
	war.road_patrols.append(patrol)
	var passage: Passage = Passage.new()
	passage.war = war
	passage.faction = Faction.Id.BLUE
	assert_int(passage._contact(Vector2(700, 0), Vector2(900, 0))).is_equal(
		Passage.Wake.AMBUSH_CONTACT
	)
	assert_object(passage.contact_patrol).is_same(patrol)
	var packed: Dictionary = WorldSave.new().pack({"war": war})
	assert_dict(packed).is_not_empty()
	var restored: Dictionary = WorldSave.new().unpack(packed)
	assert_dict(restored).is_not_empty()
	if restored.is_empty():
		return
	var saved: War = restored["war"]
	assert_int(saved.road_patrols.size()).is_equal(1)
	assert_int(saved.road_patrols[0].roster.entries[0].id).is_equal(patrol.roster.entries[0].id)


func test_sleep_wakes_for_a_real_patrol() -> void:
	var continent: Continent = Continent.open()
	var net: SupplyNet = SupplyNet.build(continent)
	var war: War = War.start(net, 9)
	var passage: Passage = null
	for node: int in range(Theatre.FACTIONS, net.nodes.size()):
		passage = Passage.plan(war, continent, 0, 0, node)
		if passage != null:
			break
	assert_object(passage).is_not_null()
	if passage == null:
		return
	var patrol: RoadPatrol = RoadPatrol.new()
	patrol.home = 1
	patrol.faction = Faction.Id.RED
	patrol.at = passage.position()
	patrol.until = INF
	patrol.roster = Ledger.create(4)
	war.road_patrols.append(patrol)
	assert_int(passage.sleep(60.0)).is_equal(Passage.Wake.AMBUSH_CONTACT)
	assert_object(passage.contact_patrol).is_same(patrol)


func test_enemy_column_contact_uses_a_moving_war_vehicle_once() -> void:
	var war: War = War.start(SupplyNet.build(Continent.open()), 3)
	var truck: War.Vehicle = War.Vehicle.new()
	truck.id = war.vehicles.size()
	truck.faction = Faction.Id.RED
	truck.mode = Journey.Ride.TRUCK
	truck.state = War.State.MOVING
	var trip: SupplyNet.Trip = SupplyNet.Trip.new()
	trip.path = PackedVector2Array([Vector2(1000, 0), Vector2(2000, 0)])
	trip.times = PackedFloat32Array([0.0, 100.0])
	truck.route = [trip]
	war.vehicles.append(truck)
	var passage: Passage = Passage.new()
	passage.war = war
	passage.faction = Faction.Id.BLUE
	assert_int(passage._contact(Vector2(800, 0), Vector2(950, 0))).is_equal(
		Passage.Wake.ENEMY_COLUMN
	)
	assert_int(passage.contact_vehicle_id).is_equal(truck.id)
	assert_int(passage._contact(Vector2(800, 0), Vector2(950, 0))).is_equal(-1)
	passage._noticed.clear()
	passage.ignore_vehicle_id = truck.id
	assert_int(passage._contact(Vector2(800, 0), Vector2(950, 0))).is_equal(-1)


func test_lost_player_transport_wakes_without_advancing_time() -> void:
	var war: War = War.start(SupplyNet.build(Continent.open()), 4)
	var vehicle: War.Vehicle = war.vehicles[0]
	vehicle.state = War.State.LOST
	var passage: Passage = Passage.new()
	passage.war = war
	passage.ignore_vehicle_id = vehicle.id
	var before: float = war.now
	assert_int(passage.sleep(War.HOUR)).is_equal(Passage.Wake.CONVOY_HALTED)
	assert_float(war.now).is_equal(before)


func test_road_choice_offers_control_or_dismount() -> void:
	var hud: RideHud = auto_free(RideHud.new())
	add_child(hud)
	var selected: Array[int] = []
	hud.road_choice.connect(func(choice: int) -> void: selected.append(choice))
	hud.choose_road()
	var down: InputEventAction = InputEventAction.new()
	down.action = &"ui_down"
	down.pressed = true
	hud._road_input(down)
	assert_int(hud.road_option).is_equal(1)
	var confirm: InputEventAction = InputEventAction.new()
	confirm.action = &"ui_accept"
	confirm.pressed = true
	hud._road_input(confirm)
	assert_array(selected).is_equal([1])
	assert_bool(hud.choosing).is_false()
