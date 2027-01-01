extends GdUnitTestSuite
## Tests for SquadOrders (plain class) and the squad_size casualty shock fix.


func test_fire_teams_take_distinct_lanes_and_loose_formation() -> void:
	var kit: Kit = Kit.load_file()
	var layout: Layout = Layout.load_file(Skirmish.DEPOT_LAYOUT, kit)
	var orders: SquadOrders = SquadOrders.new()
	var blue_ids: Array[int] = []
	var red_ids: Array[int] = []
	for i: int in 16:
		blue_ids.append(100 + i)
		red_ids.append(200 + i)
	orders.form_teams(Skirmish.BLUE, blue_ids, layout.routes, layout.objectives, false)
	orders.form_teams(Skirmish.RED, red_ids, layout.routes, layout.objectives, true)

	# Attackers split into 4 teams of 4 on distinct lanes.
	var blue_lanes: Dictionary[String, bool] = {}
	var red_roles: Array[SquadOrders.Role] = []
	for ft: SquadOrders.FireTeam in orders.teams:
		assert_int(ft.member_ids.size()).is_equal(4)
		if ft.faction == Skirmish.BLUE:
			blue_lanes["%s:%d" % [ft.objective, ft.lane_index]] = true
		else:
			red_roles.append(ft.role)
	assert_int(blue_lanes.size()).is_greater_equal(2)
	assert_bool(SquadOrders.Role.DEFEND in red_roles).is_true()
	assert_bool(SquadOrders.Role.RESERVE in red_roles).is_true()

	# Loose formation: average nearest-teammate distance > 3 m.
	var positions: Array[Vector3] = []
	for id: int in blue_ids.slice(0, 4):
		positions.append(orders.goal_for(id, Vector3.ZERO, Vector3(0.0, 0.0, -30.0)))
	var sum_nearest: float = 0.0
	for i: int in positions.size():
		var nearest: float = INF
		for j: int in positions.size():
			if i != j:
				nearest = minf(nearest, positions[i].distance_to(positions[j]))
		sum_nearest += nearest
	assert_float(sum_nearest / float(positions.size())).is_greater(3.0)


func test_shared_contacts_are_delayed_and_team_only() -> void:
	var orders: SquadOrders = SquadOrders.new()
	var blue_ids: Array[int] = [1, 2, 3, 4]
	var red_ids: Array[int] = [5, 6, 7, 8]
	orders.form_teams(Skirmish.BLUE, blue_ids, {}, [], false)
	orders.form_teams(Skirmish.RED, red_ids, {}, [], true)
	orders.report_contact(1, Vector3(10.0, 0.0, 5.0))
	assert_vector(orders.shared_contact(2)).is_equal(Vector3.INF)
	orders.tick(SquadOrders.CONTACT_DELAY + 0.1)
	assert_vector(orders.shared_contact(2)).is_equal(Vector3(10.0, 0.0, 5.0))
	assert_vector(orders.shared_contact(5)).is_equal(Vector3.INF)


func test_pinned_team_triggers_flank_on_peer_team() -> void:
	var orders: SquadOrders = SquadOrders.new()
	var blue_ids: Array[int] = [1, 2, 3, 4, 5, 6, 7, 8]
	orders.form_teams(Skirmish.BLUE, blue_ids, {}, [], false)
	orders.teams[0].pinned = true
	orders.tick(0.5)
	assert_int(orders.teams[1].role).is_equal(SquadOrders.Role.FLANK)


func test_casualty_shock_uses_real_squad_size() -> void:
	var skirmish: Skirmish = Skirmish.new()
	skirmish.layout_path = Skirmish.DEPOT_LAYOUT
	skirmish.squad_size = 16
	skirmish.mortars_enabled = false
	add_child(skirmish)
	await get_tree().physics_frame
	var victim: Bot = null
	var mate: Bot = null
	for bot: Bot in skirmish.bots:
		if bot.soldier.team == Skirmish.RED:
			if victim == null:
				victim = bot
			elif mate == null:
				mate = bot
	var lost_before: float = mate.nerve.lost
	skirmish._on_casualty(victim)
	assert_float(mate.nerve.lost - lost_before).is_equal_approx(1.0 / 16.0, 0.001)
	skirmish.queue_free()
	await get_tree().physics_frame


func test_command_hierarchy_rebuilds_older_orders_by_side() -> void:
	var orders := SquadOrders.new()
	var blue: Array[int] = []
	var red: Array[int] = []
	blue.assign(range(1, 49))
	red.assign(range(100, 104))
	orders.form_teams(0, blue, {}, [], false)
	orders.form_teams(1, red, {}, [], true)
	orders.platoons.clear()
	orders.companies.clear()
	orders.ensure_command()
	assert_int(orders.platoons.size()).is_equal(4)
	assert_int(orders.companies.size()).is_equal(2)
	assert_int(orders.companies[0].leader).is_equal(1)
	assert_int(orders.companies[1].leader).is_equal(100)
