extends GdUnitTestSuite
## Runs the skirmish with real physics and navigation.

const DECK_HEIGHT: float = 1.5

var _skirmish: Skirmish


func before_test() -> void:
	_skirmish = auto_free(Skirmish.new())
	_skirmish.rng_seed = 7
	add_child(_skirmish)
	await _frames(5)


func test_paths_go_around_walls() -> void:
	var path: PackedVector3Array = _skirmish.path(Vector3(2, 0, 16), Vector3(2, 0, 12))
	assert_int(path.size()).is_greater(2)


func test_cover_points_protect_only_from_the_far_side() -> void:
	var bot: Bot = _skirmish.bots[0]
	_skirmish.set_physics_process(false)
	# The threat is red's spawn at -Z, so the +Z side of a wall is the safe one.
	assert_bool(bot.is_protected(Vector3(-9.0, 0.0, 0.9))).is_true()
	assert_bool(bot.is_protected(Vector3(-9.0, 0.0, -0.9))).is_false()


func test_crouched_head_is_below_the_wall_and_falling_stays_whole() -> void:
	var soldier: Soldier = _skirmish.bots[0].soldier
	_skirmish.set_physics_process(false)
	soldier.set_motion(1.0, 0.0, 0.0)
	await _frames(3)
	var head: SoldierPart = soldier.part("Head")
	assert_float(head.global_position.y + 0.12).is_less(1.5)
	soldier.hurt(head, 1000.0, Vector3.ZERO, head.global_position)
	await _frames(120)
	for row: Array in Soldier.PARTS:
		var at: Vector3 = soldier.part(row[0]).global_position
		assert_float(at.y).is_between(-0.05, 1.2)
		assert_float(at.distance_to(soldier.global_position)).is_less(2.5)


func test_squads_take_cover_and_shoot_each_other() -> void:
	# The player sits this one out.
	_skirmish.player.hurt(1000.0)
	var reached: Dictionary[Bot, bool] = {}
	var shots_taken: float = 0.0
	var on_the_field: bool = true
	var covered: int = 0
	var in_the_open: int = 0
	for i: int in 60 * 25:
		await get_tree().physics_frame
		for bot: Bot in _skirmish.bots:
			if (
				bot.state == Bot.State.HIDE
				and bot.soldier.position.distance_to(_skirmish.spawn_of(bot.soldier.team)) > 7.0
			):
				reached[bot] = true
			on_the_field = on_the_field and absf(bot.soldier.position.x) < 24.0
		if i % 60 == 0:
			for bot: Bot in _skirmish.bots:
				if bot.state == Bot.State.HIDE and bot.soldier.is_fit():
					var safe: bool = bot.is_protected(bot.soldier.position)
					covered += int(safe)
					in_the_open += int(not safe)
				shots_taken = maxf(shots_taken, 100.0 - bot.soldier.health)
	# Several have moved up into a new position, and hiding almost always means real cover.
	# Nobody comes back, so a short fight leaves few alive to advance.
	assert_int(reached.size()).is_greater_equal(2)
	assert_int(covered).is_greater(in_the_open * 4)
	assert_float(shots_taken).is_greater(0.0)
	assert_bool(on_the_field).is_true()


func test_enemy_fire_can_down_the_player_who_then_respawns() -> void:
	_skirmish.set_physics_process(false)
	var player: Player = _skirmish.player
	var weapon: Weapon = Weapon.new()
	# The plate stops the first rounds and wears away under them.
	for i: int in 9:
		var at: Vector3 = player.chest_marker.global_position
		_skirmish.projectiles.fire(at + Vector3(0, 0, -3), Vector3(0, 0, 800), weapon, RID())
		await _frames(3)
	assert_bool(player.is_alive()).is_false()
	await _frames(int(Player.DOWN_TIME * 60) + 10)
	assert_float(player.health).is_equal(Player.MAX_HEALTH)


func test_bots_walk_up_both_ramps_onto_the_deck() -> void:
	var top: Vector3 = Vector3(4.0, DECK_HEIGHT, 0.0)
	for index: int in [0, 3]:
		var bot: Bot = _skirmish.bots[index]
		var start: float = 11.0 if bot.soldier.team == Skirmish.BLUE else -11.0
		bot.soldier.position = Vector3(4.0, 0.0, start)
		bot.run_to(top)
		_skirmish.set_physics_process(false)
		var highest: float = 0.0
		for i: int in 300:
			await get_tree().physics_frame
			bot.step(1.0 / 60.0)
			highest = maxf(highest, bot.soldier.position.y)
			if bot.state != Bot.State.MOVE:
				break
		assert_float(highest).is_equal_approx(DECK_HEIGHT, 0.05)
		assert_float(bot.soldier.position.distance_to(top)).is_less(0.6)
		bot.soldier.position = Vector3(index * 3.0, 0.0, start * 2.0)


func test_bots_do_not_step_off_ledges() -> void:
	assert_float(_skirmish.floor_height(Vector3(4.0, DECK_HEIGHT, 0.0))).is_equal_approx(
		DECK_HEIGHT, 0.01
	)
	# Just past the deck's side there is nothing within a step below.
	assert_bool(is_nan(_skirmish.floor_height(Vector3(8.6, DECK_HEIGHT, 0.0)))).is_true()


func test_cover_is_found_on_the_deck_and_none_floats() -> void:
	# Points are checked once navigation is up.
	await _frames(30)
	var raised: int = 0
	for point: Vector3 in _skirmish.cover.points:
		var floor_at: float = _skirmish.floor_height(point)
		assert_float(floor_at).is_equal_approx(point.y, 0.05)
		raised += int(point.y > 1.0)
	assert_int(raised).is_greater(2)


func test_a_bot_on_the_deck_sees_and_shoots_down() -> void:
	var shooter: Bot = _skirmish.bots[0]
	var victim: Soldier = _skirmish.bots[3].soldier
	_skirmish.set_physics_process(false)
	shooter.soldier.position = Vector3(1.0, DECK_HEIGHT, -3.1)
	victim.position = Vector3(1.0, 0.0, -20.0)
	for i: int in 240:
		await get_tree().physics_frame
		shooter.state = Bot.State.PEEK
		shooter.step(1.0 / 60.0)
		if victim.health < 100.0:
			break
	assert_float(victim.health).is_less(100.0)


func test_rounds_passing_close_pin_the_other_side_only() -> void:
	_skirmish.set_physics_process(false)
	var ours: Bot = _skirmish.bots[0]
	var theirs: Bot = _skirmish.bots[3]
	ours.soldier.position = Vector3(20.0, 0.0, 6.0)
	theirs.soldier.position = Vector3(20.0, 0.0, -6.0)
	await _frames(3)
	var weapon: Weapon = Weapon.new()
	for victim: Bot in [theirs, ours]:
		var past: Vector3 = victim.soldier.part("Head").global_position + Vector3(0.5, 0.0, 0.0)
		for i: int in 8:
			_skirmish.projectiles.fire(
				past + Vector3(0, 0, 8), Vector3(0, 0, -800), weapon, RID(), Skirmish.BLUE
			)
			await _frames(2)
	assert_bool(theirs.nerve.is_pinned()).is_true()
	assert_float(ours.nerve.suppression()).is_equal(0.0)


func test_a_pinned_bot_stays_down_and_a_broken_one_gives_ground() -> void:
	_skirmish.set_physics_process(false)
	var bot: Bot = _skirmish.bots[3]
	bot.nerve.flinch = 1.0
	bot.state = Bot.State.PEEK
	bot.step(1.0 / 60.0)
	assert_int(bot.state).is_equal(Bot.State.HIDE)
	bot.nerve.flinch = 0.0
	# Exercise the retreat toward spawn with a clear route and no cover to choose.
	bot.soldier.position = Vector3(20.0, 0.0, -6.0)
	bot._field = CoverField.new()
	var home: Vector3 = _skirmish.spawn_of(bot.soldier.team)
	var before: float = bot.soldier.position.distance_to(home)
	bot.nerve.broken = true
	bot.fall_back()
	assert_int(bot.state).is_equal(Bot.State.MOVE)
	for i: int in 60:
		await get_tree().physics_frame
		bot.step(1.0 / 60.0)
	assert_float(bot.soldier.position.distance_to(home)).is_less(before)


func test_the_wounded_go_down_bleed_and_are_seen_to() -> void:
	_skirmish.set_physics_process(false)
	var hurt: Bot = _skirmish.bots[3]
	var helper: Bot = _skirmish.bots[4]
	hurt.soldier.position = Vector3(20.0, 0.0, -6.0)
	helper.soldier.position = Vector3(20.0, 0.0, -10.0)
	helper.nerve.temper = Nerve.Temper.FIGHTER
	await _frames(3)
	var chest: SoldierPart = hurt.soldier.part("Chest")
	hurt.soldier.hurt(chest, 40.0, Vector3.ZERO, chest.global_position)
	assert_bool(hurt.soldier.down).is_true()
	assert_bool(hurt.soldier.is_alive()).is_true()
	var before: float = hurt.soldier.health
	await _frames(60)
	assert_float(hurt.soldier.health).is_less(before)
	# With no enemy left to see, the squadmate goes.
	_skirmish.player.hurt(1000.0)
	for bot: Bot in _skirmish.bots:
		if bot.soldier.team == Skirmish.BLUE:
			var head: SoldierPart = bot.soldier.part("Head")
			bot.soldier.hurt(head, 1000.0, Vector3.ZERO, head.global_position)
	for i: int in 60 * 15:
		await get_tree().physics_frame
		helper.step(1.0 / 60.0)
		if hurt.soldier.bleeding == 0.0:
			break
	assert_float(hurt.soldier.bleeding).is_equal(0.0)
	assert_bool(hurt.soldier.is_alive()).is_true()


func test_magazines_run_out_and_are_passed_around() -> void:
	_skirmish.set_physics_process(false)
	var empty: Bot = _skirmish.bots[3]
	var mate: Bot = _skirmish.bots[4]
	empty.weapon.spares = 0
	empty.weapon.ammo = 0
	assert_bool(empty.weapon.tick(1.0, true)).is_false()
	assert_bool(empty.weapon.is_dry()).is_true()
	empty.soldier.position = Vector3(20.0, 0.0, -6.0)
	mate.soldier.position = Vector3(21.0, 0.0, -6.0)
	_skirmish.rearm(empty)
	assert_int(empty.weapon.spares).is_equal(Skirmish.MAGAZINES / 2)
	assert_int(mate.weapon.spares).is_equal(Skirmish.MAGAZINES - Skirmish.MAGAZINES / 2)


func test_nobody_comes_back_until_the_fight_is_over() -> void:
	_skirmish.player.hurt(1000.0)
	_skirmish.player.set_physics_process(false)
	var count: int = _skirmish.bots.size()
	for bot: Bot in _skirmish.bots:
		if bot.soldier.team == Skirmish.RED:
			var head: SoldierPart = bot.soldier.part("Head")
			bot.soldier.hurt(head, 1000.0, Vector3.ZERO, head.global_position)
	await _frames(5)
	assert_str(_skirmish.result).is_equal("Blue holds the ground")
	assert_int(_skirmish.bots.size()).is_equal(count)
	await _frames(int(Skirmish.BREAK_TIME * 60) + 10)
	assert_str(_skirmish.result).is_equal("")
	assert_bool(_skirmish.bots.all(func(b: Bot) -> bool: return b.soldier.is_fit())).is_true()


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
