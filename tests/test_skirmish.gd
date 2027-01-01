extends GdUnitTestSuite
## Runs the skirmish with real physics and navigation.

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
	assert_bool(bot.is_protected(Vector3(2.0, 0.0, 14.9))).is_true()
	assert_bool(bot.is_protected(Vector3(2.0, 0.0, 13.1))).is_false()


func test_crouched_head_is_below_the_wall_and_falling_stays_whole() -> void:
	var soldier: Soldier = _skirmish.bots[0].soldier
	_skirmish.set_physics_process(false)
	soldier.set_motion(1.0, 0.0, 0.0)
	await _frames(3)
	var head: SoldierPart = soldier.part("Head")
	assert_float(head.global_position.y + 0.12).is_less(Skirmish.LOW_SIZE.y)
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
				if bot.state == Bot.State.HIDE and bot.soldier.is_alive():
					var safe: bool = bot.is_protected(bot.soldier.position)
					covered += int(safe)
					in_the_open += int(not safe)
				shots_taken = maxf(shots_taken, 100.0 - bot.soldier.health)
	# Several have moved up into a new position, and hiding almost always means real cover.
	assert_int(reached.size()).is_greater_equal(3)
	assert_int(covered).is_greater(in_the_open * 4)
	assert_float(shots_taken).is_greater(0.0)
	assert_bool(on_the_field).is_true()


func test_enemy_fire_can_down_the_player_who_then_respawns() -> void:
	_skirmish.set_physics_process(false)
	var player: Player = _skirmish.player
	var weapon: Weapon = Weapon.new()
	for i: int in 5:
		var at: Vector3 = player.chest_marker.global_position
		_skirmish.projectiles.fire(at + Vector3(0, 0, -3), Vector3(0, 0, 800), weapon, RID())
		await _frames(3)
	assert_bool(player.is_alive()).is_false()
	await _frames(int(Player.DOWN_TIME * 60) + 10)
	assert_float(player.health).is_equal(Player.MAX_HEALTH)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
