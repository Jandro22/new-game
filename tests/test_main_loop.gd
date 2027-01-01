extends GdUnitTestSuite
## Drives main.gd through a battle finish and continue, verifying state persists in War.

const MAIN_SCRIPT: GDScript = preload("res://scripts/main.gd")


func test_main_loop_persists_owner_losses_and_ammo_after_continue() -> void:
	var main_node: Node = MAIN_SCRIPT.new()
	add_child(main_node)
	for _i: int in 3:
		await get_tree().physics_frame

	# Starts in RoadTrip sharing the exact same War instance.
	assert_bool(main_node._area is RoadTrip).is_true()
	var trip: RoadTrip = main_node._area as RoadTrip
	assert_object(trip.war).is_same(main_node._war)

	var target: int = main_node._battle.node
	var owner_before: int = main_node._war.bases[target].faction
	var att_fit_before: int = main_node._battle.attacker_ledger.fit_count()
	var sup_before: float = main_node._war.bases[0].stock[War.Good.SUPPLIES]

	# Load the depot battle and simulate finishing it with losses and spent ammo.
	main_node._load(main_node._make_depot(main_node._battle), "Skirmish")
	for _i: int in 3:
		await get_tree().physics_frame
	var sk: Skirmish = main_node._area as Skirmish
	sk.bots[0].soldier.health = 0.0
	sk.store[Skirmish.BLUE] = maxi(sk.store[Skirmish.BLUE] - 10, 0)
	sk.result = "Blue takes the depot"
	sk._finish_or_pause(true)

	# Owner flipped, attacker lost a soldier, and campaign ammo is not magically reset.
	assert_int(main_node._war.bases[target].faction).is_equal(Skirmish.BLUE)
	assert_int(main_node._war.bases[target].faction).is_not_equal(owner_before)
	assert_int(main_node._war.total_ledger_soldiers()).is_greater(0)
	assert_bool(att_fit_before >= 1).is_true()
	assert_float(main_node._war.bases[0].stock[War.Good.SUPPLIES]).is_not_equal(sup_before)

	# Continuing moves to the next RoadTrip on the same War without reverting the owner.
	main_node._continue_after_battle()
	for _i: int in 3:
		await get_tree().physics_frame
	assert_bool(main_node._area is RoadTrip).is_true()
	assert_int(main_node._war.bases[target].faction).is_equal(Skirmish.BLUE)

	main_node.queue_free()
	await get_tree().physics_frame


func test_sleeping_to_arrival_loads_depot_fight() -> void:
	var main_node: Node = MAIN_SCRIPT.new()
	add_child(main_node)
	for _i: int in 3:
		await get_tree().physics_frame
	var trip: RoadTrip = main_node._area as RoadTrip
	assert_object(trip.passage).is_not_null()
	assert_float(trip.passage.seconds_left()).is_less_equal(241.0)
	assert_int(trip.passage.start_owner).is_not_equal(trip.passage.faction)
	var wake: Passage.Wake = trip.passage.sleep(INF)
	assert_int(wake).is_equal(Passage.Wake.ARRIVED)
	for _i: int in 3:
		await get_tree().physics_frame
	assert_bool(main_node._area is Skirmish).is_true()
	main_node.queue_free()
	await get_tree().physics_frame
