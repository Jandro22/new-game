extends GdUnitTestSuite
## Every fight must end, and the player must be told what to do in it.

const SPEED: float = 8.0


func after_test() -> void:
	Engine.time_scale = 1.0
	Engine.physics_ticks_per_second = 60
	Engine.max_physics_steps_per_frame = 8


func test_teams_move_on_from_taken_ground_and_all_attack_on_a_push() -> void:
	var orders := SquadOrders.new()
	var blue: Array[int] = []
	var red: Array[int] = []
	blue.assign(range(1, 9))
	red.assign(range(100, 108))
	orders.form_teams(0, blue, {}, [], false)
	orders.form_teams(1, red, {}, [], true)
	for team: SquadOrders.FireTeam in orders.teams:
		team.objective = "pumps"
	orders.teams[1].objective = "control"
	orders.follow_front("control", Vector3.ONE, ["pumps"], 0, false)
	for team: SquadOrders.FireTeam in orders.teams:
		assert_str(team.objective).is_equal("control")
	orders.teams[0].waypoints = [Vector3.ZERO]
	orders.follow_front("control", Vector3.ONE, ["pumps"], 0, true)
	assert_vector(orders.teams[0].waypoints[0]).is_equal(Vector3.ONE)


func test_an_attack_that_gains_nothing_fails() -> void:
	var field := Skirmish.new()
	field.defender_team = Skirmish.RED
	var pumps := Layout.Objective.new()
	pumps.name = "pumps"
	field.objectives = [pumps]
	field.objective_owner = [Skirmish.RED]
	field.objective_progress = [0.0]
	var assault := Assault.new()
	assault.step(field, Assault.PUSH_AFTER)
	assert_bool(assault.is_pushing()).is_true()
	assert_bool(assault.has_failed()).is_false()
	field.casualties_count = [1, 0]
	assault.step(field, 1.0)
	assert_bool(assault.is_pushing()).is_false()
	field.objective_progress = [5.0]
	assault.step(field, 1.0)
	# Holding and losing the same ground again buys no more time.
	field.objective_progress = [2.0]
	assault.step(field, Assault.STALL_LIMIT)
	assert_bool(assault.has_failed()).is_true()
	field.free()


func test_leader_orders_follow_the_fight_without_chattering() -> void:
	var move: SquadLeader.Order = SquadLeader.decide(60.0, false, false, false, false)
	assert_int(move).is_equal(SquadLeader.Order.MOVE)
	assert_int(SquadLeader.decide(10.0, false, true, false, false)).is_equal(SquadLeader.Order.HOLD)
	assert_int(SquadLeader.decide(60.0, false, true, true, false)).is_equal(
		SquadLeader.Order.FALL_BACK
	)
	var leader := SquadLeader.new()
	assert_bool(leader.update(0.1, move)).is_true()
	assert_str(leader.line("Pumps")).is_equal("Move up on Pumps!")
	assert_bool(leader.update(1.0, SquadLeader.Order.SUPPRESS)).is_false()
	assert_bool(leader.update(SquadLeader.SETTLE, SquadLeader.Order.SUPPRESS)).is_true()
	assert_bool(leader.update(SquadLeader.REPEAT, SquadLeader.Order.SUPPRESS)).is_true()


## A settlement is a long fight: the limit is in game time, which this runs fast.
# gdUnit reads the argument by its name.
# gdlint: disable=unused-argument
func test_campaign_depot_fight_ends_with_a_passive_player(timeout := 1200000) -> void:
	var world: CampaignWorld = auto_free(CampaignWorld.new())
	add_child(world)
	for _frame: int in 600:
		if world._settled:
			break
		await get_tree().process_frame
	world.passage.observe_contacts = false
	world._road_life.set_physics_process(false)
	await world._sleep(INF)
	Engine.time_scale = SPEED
	Engine.physics_ticks_per_second = int(60 * SPEED)
	Engine.max_physics_steps_per_frame = 32
	for _frame: int in 3600:
		if world.dismounted():
			break
		await get_tree().physics_frame
	world.seat = -1
	world.player.stand_up(world.depot.spawn_of(Skirmish.BLUE) + Vector3(2, 0.1, 0))
	var operation: Battle = world.deployment
	var checked: bool = false
	for _tick: int in 600 * 60:
		await get_tree().physics_frame
		if not checked and world.encounter != null:
			checked = true
			for bot: Bot in world.depot.bots:
				assert_object(world.depot.orders.team_of(bot.soldier.soldier_id())).is_not_null()
			assert_object(world.guide.leader_bot()).is_not_null()
		if checked and world.encounter == null:
			break
	assert_bool(checked).is_true()
	assert_object(world.encounter).is_null()
	assert_int(operation.phase).is_not_equal(Battle.Phase.FIGHT)
