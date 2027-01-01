extends GdUnitTestSuite
## End-to-end tests for the War -> Depot Fight -> War campaign loop.


func test_cutting_supply_reduces_battle_ammo_and_mortars() -> void:
	var continent: Continent = Continent.open()
	var net: SupplyNet = SupplyNet.build(continent)
	var war: War = War.start(net, 5)
	war.bases[3].faction = Faction.Id.RED
	war.bases[3].ledger = Ledger.create(12, 11, 7)

	# Well-supplied base.
	war.bases[0].stock[War.Good.SUPPLIES] = 500.0
	var supplied: Battle = war.make_battle(0, 3)

	# Cut off / low-supply base.
	war.bases[0].stock[War.Good.SUPPLIES] = 10.0
	var starved: Battle = war.make_battle(0, 3)

	assert_int(starved.attacker_ammo_mags).is_less(supplied.attacker_ammo_mags)
	assert_int(starved.attacker_mortar_bombs).is_less(supplied.attacker_mortar_bombs)


func test_losses_from_one_fight_stay_missing_in_the_next() -> void:
	var continent: Continent = Continent.open()
	var net: SupplyNet = SupplyNet.build(continent)
	var war: War = War.start(net, 7)
	war.bases[3].faction = Faction.Id.RED
	war.bases[3].ledger = Ledger.create(12, 17, 7)
	war.sync_troops_stock(3)
	var fit_before: int = war.bases[3].ledger.fit_count()
	var stock_before: float = war.bases[3].stock[War.Good.TROOPS]

	var battle: Battle = war.make_battle(0, 3)
	var skirmish: Skirmish = Skirmish.new()
	skirmish.layout_path = Skirmish.DEPOT_LAYOUT
	skirmish.squad_size = 8
	skirmish.battle = battle
	skirmish.mortars_enabled = false
	add_child(skirmish)
	await get_tree().physics_frame

	# Kill 2 red defenders inside the skirmish and write back into the war.
	var killed: int = 0
	for bot: Bot in skirmish.bots:
		if bot.soldier.team == Skirmish.RED and killed < 2:
			bot.soldier.health = 0.0
			killed += 1
	skirmish.write_back_battle()
	war.apply_battle_result(battle, false)

	assert_int(war.bases[3].ledger.fit_count()).is_equal(fit_before - 2)
	assert_float(war.bases[3].stock[War.Good.TROOPS]).is_less(stock_before)
	skirmish.queue_free()
	await get_tree().physics_frame
