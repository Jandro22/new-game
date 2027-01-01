extends GdUnitTestSuite
## Campaign settlements must read cleanly and leave both sides a way to every objective.


func test_every_settlement_reads_and_names_its_radio_lines() -> void:
	var kit: Kit = Kit.load_file()
	for path: String in CampaignSites.LAYOUTS:
		var layout: Layout = Layout.load_file(path, kit)
		assert_array(layout.errors).is_empty()
		assert_int(layout.objectives.size()).is_equal(3)
		for objective: Layout.Objective in layout.objectives:
			assert_bool(Radio.lines().has("order_move_" + objective.name)).is_true()


func test_both_sides_can_reach_every_objective_of_a_turned_settlement() -> void:
	var field := Skirmish.new()
	field.layout_path = "res://assets/layouts/campaign/depot.layout"
	field.site_turn = 1
	field.rng_seed = 3
	add_child(field)
	for _frame: int in 120:
		await get_tree().physics_frame
		if field.cover_checked:
			break
	assert_bool(field.cover_checked).is_true()
	for objective: Layout.Objective in field.objectives:
		assert_bool(field.reachable(objective.at)).is_true()
	field.queue_free()
