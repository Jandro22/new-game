extends GdUnitTestSuite
## Verifies the 16v16 rail depot layout loads with navigation, cover, objectives, and bots.


func test_depot_loads_16v16_with_objectives_and_cover() -> void:
	var skirmish: Skirmish = Skirmish.new()
	skirmish.layout_path = Skirmish.DEPOT_LAYOUT
	skirmish.squad_size = 16
	skirmish.rng_seed = 42
	skirmish.mortars_enabled = true
	add_child(skirmish)
	for _i: int in 10:
		await get_tree().physics_frame
	assert_int(skirmish.bots.size()).is_equal(31)
	assert_int(skirmish.objectives.size()).is_equal(2)
	assert_int(skirmish.defender_team).is_equal(Skirmish.RED)
	assert_int(skirmish.objective_owner[0]).is_equal(Skirmish.RED)
	assert_int(skirmish.objective_owner[1]).is_equal(Skirmish.RED)
	assert_int(skirmish.cover_offered).is_greater(0)
	var start_ms: int = Time.get_ticks_msec()
	for _i: int in 30:
		await get_tree().physics_frame
	var elapsed_ms: int = Time.get_ticks_msec() - start_ms
	print(
		(
			"Depot 16v16: bots=%d cover=%d/%d checked=%s 30_ticks_ms=%d"
			% [
				skirmish.bots.size(),
				skirmish.cover.points.size(),
				skirmish.cover_offered,
				str(skirmish.cover_checked),
				elapsed_ms,
			]
		)
	)
	skirmish.queue_free()
	await get_tree().physics_frame
