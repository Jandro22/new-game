extends GdUnitTestSuite
## Behavioral tests for mortar accuracy/limits, encirclement, surrender, and targeting.


func test_surrendered_bot_is_excluded_from_targeting_and_fit_count() -> void:
	var skirmish: Skirmish = Skirmish.new()
	skirmish.rng_seed = 7
	skirmish.mortars_enabled = false
	add_child(skirmish)
	await get_tree().physics_frame
	var watcher: Bot = null
	var prisoner: Bot = null
	for bot: Bot in skirmish.bots:
		if bot.soldier.team == Skirmish.BLUE and watcher == null:
			watcher = bot
		elif bot.soldier.team == Skirmish.RED and prisoner == null:
			prisoner = bot
	var fit_before: int = skirmish._fit(Skirmish.RED)
	for bot: Bot in skirmish.bots:
		if bot.soldier.team == Skirmish.RED:
			bot.nerve.surrendered = true
	assert_int(skirmish._fit(Skirmish.RED)).is_equal(0)
	assert_bool(fit_before > 0).is_true()
	assert_object(skirmish.visible_enemy(watcher.soldier)).is_null()
	skirmish.queue_free()
	await get_tree().physics_frame


func test_encircled_requires_enemies_on_multiple_sides() -> void:
	var skirmish: Skirmish = Skirmish.new()
	skirmish.rng_seed = 3
	skirmish.mortars_enabled = false
	add_child(skirmish)
	await get_tree().physics_frame
	var blue_bot: Bot = null
	var reds: Array[Bot] = []
	for bot: Bot in skirmish.bots:
		if bot.soldier.team == Skirmish.BLUE and blue_bot == null:
			blue_bot = bot
		elif bot.soldier.team == Skirmish.RED:
			reds.append(bot)
	blue_bot.soldier.position = Vector3.ZERO
	# Place all red bots on the same side (+Z): NOT encircled.
	for i: int in reds.size():
		reds[i].soldier.position = Vector3(float(i) * 0.5, 0.0, 10.0)
	assert_bool(skirmish.is_encircled(blue_bot.soldier)).is_false()
	# Move one red bot to the opposite side (-Z): NOW encircled.
	reds[0].soldier.position = Vector3(0.0, 0.0, -10.0)
	assert_bool(skirmish.is_encircled(blue_bot.soldier)).is_true()
	skirmish.queue_free()
	await get_tree().physics_frame


func test_called_mortar_flies_and_bursts_near_target() -> void:
	var skirmish: Skirmish = Skirmish.new()
	skirmish.rng_seed = 11
	skirmish.mortars_enabled = false
	add_child(skirmish)
	await get_tree().physics_frame
	var target: Vector3 = Vector3(0.0, 0.0, 0.0)
	var burst_at: Array[Vector3] = []
	skirmish.shell_burst.connect(
		func(at: Vector3, _kind: Ordnance.Kind) -> void: burst_at.append(at)
	)
	skirmish.call_mortar(target, Skirmish.BLUE, Ordnance.Kind.MORTAR_81, 420.0, 0.0)
	for i: int in 900:
		skirmish._step_shells(1.0 / 60.0)
		if not burst_at.is_empty():
			break
	assert_int(burst_at.size()).is_equal(1)
	var dist: float = Vector2(burst_at[0].x - target.x, burst_at[0].z - target.z).length()
	assert_float(dist).is_less(40.0)
	skirmish.queue_free()
	await get_tree().physics_frame
