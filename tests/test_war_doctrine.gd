extends GdUnitTestSuite


func test_landing_assaults_draw_from_replenishing_pool() -> void:
	var net: SupplyNet = SupplyNet.build(Continent.open())
	var war: War = War.start(net)
	var route: SupplyNet.Trip = null
	var carrier: War.Vehicle = null
	for v: War.Vehicle in war.vehicles:
		if v.faction == 0 and not net.trips[v.mode][0].is_empty():
			carrier = v
			route = net.trips[v.mode][0][0]
			break
	assert_object(route).is_not_null()
	if route == null:
		return
	var stock: float = war.bases[0].stock[War.Good.TROOPS]
	var first: Battle = Battle.launch(war, route, carrier)
	assert_int(first.attacker_ledger.fit_count()).is_equal(48)
	assert_float(war.bases[0].stock[War.Good.TROOPS]).is_equal_approx(
		stock - 48 * War.SOLDIER, 0.001
	)
	var second: Battle = Battle.launch(war, route, carrier)
	assert_int(second.attacker_ledger.fit_count()).is_equal(48)
	war.now += War.HOUR
	war._refill_landing(0)
	assert_float(war.bases[0].stock[War.Good.TROOPS]).is_equal_approx(War.LANDING_CAP[0], 0.001)


func test_fighting_supply_increment_does_not_depend_on_rations() -> void:
	var net: SupplyNet = SupplyNet.build(Continent.open())
	var war: War = War.start(net)
	var node: int = -1
	for i: int in range(3, net.nodes.size()):
		if not net.trips[Journey.Ride.TRUCK][i].is_empty():
			node = i
			break
	assert_int(node).is_greater_equal(0)
	if node < 0:
		return
	var neighbor: int = net.trips[Journey.Ride.TRUCK][node][0].to
	war.bases[node].faction = Faction.Id.BLACK
	war.bases[neighbor].faction = Faction.Id.BLACK
	war._set_use(node)
	var quiet: float = war.bases[node].use[War.Good.SUPPLIES]
	war.bases[neighbor].faction = Faction.Id.RED
	war._set_use(node)
	var fighting: float = war.bases[node].use[War.Good.SUPPLIES]
	var daily: float = War.DAILY[War.Good.SUPPLIES] * War.GARRISON[net.types[node] + 1]
	assert_float(fighting - quiet).is_equal_approx(daily * 2.0 / War.DAY, 0.000001)


func test_doctrine_is_applied_to_combat_and_logistics() -> void:
	var blue: Faction.Profile = Faction.profile(Faction.Id.BLUE)
	var red: Faction.Profile = Faction.profile(Faction.Id.RED)
	var black: Faction.Profile = Faction.profile(Faction.Id.BLACK)
	assert_float(red.risk_aversion(Journey.Ride.SHIP)).is_less(
		blue.risk_aversion(Journey.Ride.SHIP)
	)
	assert_float(black.risk_aversion(Journey.Ride.TRUCK)).is_equal(0.0)
	assert_float(red.spoils).is_greater(blue.spoils)
	assert_float(red.handling_multiplier(Journey.Ride.BOAT)).is_greater(1.0)
	assert_float(blue.handling_multiplier(Journey.Ride.PLANE)).is_greater(1.0)
	var cfg: Attrition.Config = Battle._config(Faction.Id.BLACK, Faction.Id.BLUE, Theatre.Type.FORT)
	assert_float(cfg.engagement_range_a).is_equal(black.engagement_range)
	assert_float(cfg.engagement_range_b).is_equal(blue.engagement_range)


func test_closer_fire_increases_casualties_per_round() -> void:
	var cfg: Attrition.Config = Attrition.Config.new()
	cfg.frontage_a = 100
	cfg.frontage_b = 100
	cfg.beta = 0.0
	cfg.p0 = 1.0
	cfg.exposure_b = 1.0
	cfg.rounds_per_casualty = 60.0
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var a: Ledger = Ledger.create(100, 1, 10)
	var b: Ledger = Ledger.create(100, 2, 10)
	cfg.engagement_range_a = 0.5
	rng.seed = 7
	var close: Attrition.StepResult = Attrition.step_hour(a, b, cfg, rng)
	a = Ledger.create(100, 1, 10)
	b = Ledger.create(100, 2, 10)
	cfg.engagement_range_a = 2.0
	rng.seed = 7
	var distant: Attrition.StepResult = Attrition.step_hour(a, b, cfg, rng)
	assert_int(close.mags_spent_a).is_equal(distant.mags_spent_a)
	assert_int(close.casualties_b).is_greater(distant.casualties_b)


func test_war_applies_capture_and_handling_doctrine() -> void:
	var net: SupplyNet = SupplyNet.build(Continent.open())
	var war: War = War.start(net)
	var node: int = 3
	war.bases[node].stock[War.Good.SUPPLIES] = 100.0
	war.capture(node, Faction.Id.RED)
	assert_float(war.bases[node].stock[War.Good.SUPPLIES]).is_equal_approx(65.0, 0.001)
	assert_float(war._rate(1, Journey.Ride.BOAT)).is_greater(war._rate(0, Journey.Ride.BOAT))
	assert_float(war._rate(0, Journey.Ride.PLANE)).is_greater(war._rate(1, Journey.Ride.PLANE))
