extends GdUnitTestSuite


func test_open_ground_offers_three_different_routes() -> void:
	var grid: RouteGrid = _grid(func(_x: int, _z: int) -> bool: return true)
	var routes: Array[PackedVector3Array] = grid.routes(Vector3(10, 0, 0), Vector3(10, 0, 29))
	assert_int(routes.size()).is_equal(3)
	assert_float(RouteGrid.length_of(routes[0])).is_equal_approx(29.0, 2.0)


func test_a_single_doorway_allows_one_route() -> void:
	var grid: RouteGrid = _grid(func(x: int, z: int) -> bool: return z < 8 or z > 22 or x == 10)
	assert_int(grid.routes(Vector3(10, 0, 0), Vector3(10, 0, 29)).size()).is_equal(1)


func test_two_openings_in_a_wall_allow_two_routes() -> void:
	var grid: RouteGrid = _grid(func(x: int, z: int) -> bool: return z != 15 or x == 3 or x == 17)
	assert_int(grid.routes(Vector3(10, 0, 0), Vector3(10, 0, 29)).size()).is_equal(2)


func test_cover_gap_is_the_longest_uncovered_stretch() -> void:
	var route: PackedVector3Array = PackedVector3Array()
	for z: int in 31:
		route.append(Vector3(0, 0, z))
	var covers: Array[Vector3] = [Vector3(1, 0, 5), Vector3(1, 0, 25)]
	assert_float(RouteGrid.cover_gap(route, covers, 3.0)).is_equal_approx(15.0, 1.0)


func test_the_skirmish_layout_has_no_errors() -> void:
	var check: LayoutCheck = await _check(Skirmish.LAYOUT)
	assert_array(check.errors).is_empty()
	assert_int(check.lines.size()).is_greater(5)


func test_an_objective_nobody_can_reach_is_an_error() -> void:
	# A platform with no ramp.
	var path: String = "user://unreachable.layout"
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(
		(
			"ground 8 8\nspawn blue 0 0 3\nspawn red 0 0 -3\nplinth 0 0 0\nlow_wall 2 0 0\n"
			+ "objective top 0 0.5 0\n"
		)
	)
	file.close()
	var check: LayoutCheck = await _check(path)
	assert_array(check.errors).contains(["top from blue: no way there"])


func _check(path: String) -> LayoutCheck:
	var world: Skirmish = auto_free(Skirmish.new())
	world.layout_path = path
	add_child(world)
	for i: int in 120:
		await get_tree().physics_frame
		if world.cover_checked:
			break
	world.set_physics_process(false)
	if path == "user://depot_test.layout":
		_check_crossing(world, Vector3(-40, 0, -8), Vector3(-40, 0, 8))
	var check: LayoutCheck = LayoutCheck.run(world, Layout.load_file(path, Kit.load_file()))
	remove_child(world)
	return check


func test_ways_out_of_a_room_match_its_doors() -> void:
	# A walled square in a wide floor, with doors in the named sides.
	for doors: int in [1, 3]:
		var grid: RouteGrid = RouteGrid.new()
		for x: int in range(-20, 21):
			for z: int in range(-20, 21):
				var wall: bool = maxi(absi(x), absi(z)) == 9
				var door: bool = (x == 0 and z == 9) or (doors > 1 and z == 0 and absi(x) == 9)
				if not wall or door:
					grid.add(Vector3(x, 0, z))
		assert_int(grid.ways_out(Vector3.ZERO, 16.0, 4)).is_equal(doors)


func test_declaring_a_defender_turns_broken_rules_into_errors() -> void:
	var path: String = "user://as_base.layout"
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(FileAccess.get_file_as_string(Skirmish.LAYOUT) + "\ndefender red\n")
	file.close()
	var check: LayoutCheck = await _check(path)
	assert_array(check.errors).contains(
		["fewer than 2 objectives", "red spawn can be fired into from outside"]
	)


## A 20 by 30 metre floor, keeping the cells `open` allows.
func _grid(open: Callable) -> RouteGrid:
	var grid: RouteGrid = RouteGrid.new()
	for x: int in 21:
		for z: int in 30:
			if open.call(x, z):
				grid.add(Vector3(x, 0, z))
	return grid


func test_the_plan_marks_routes_and_tells_full_walls_from_low() -> void:
	var check: LayoutCheck = await _check(Skirmish.LAYOUT)
	var kit: Kit = Kit.load_file()
	var layout: Layout = Layout.load_file(Skirmish.LAYOUT, kit)
	var image: Image = PlanImage.draw(layout, kit, check)
	assert_vector(image.get_size()).is_equal(PlanImage.SIZE)
	assert_int(check.routes[0].size()).is_greater(0)
	# Eleven pixels to the metre, blue's end at the bottom.
	var window: Vector2i = Vector2i(14 + 6 * 11, 14 + 32 * 11)
	assert_str(image.get_pixelv(window).to_html()).is_equal(PlanImage.LOW.to_html())
	var jamb := window + Vector2i(16, 0)
	assert_str(image.get_pixelv(jamb).to_html()).is_equal(PlanImage.HIGH.to_html())
	var on_route: Vector3 = check.routes[0][0][8]
	var at: Vector2i = Vector2i((Vector2(on_route.x, on_route.z) + Vector2(24, 32)) * 11.0)
	var color: Color = image.get_pixelv(at + Vector2i(14, 14))
	assert_str(color.to_html()).is_equal(PlanImage.TEAM[0].to_html())


func test_depot_approaches_use_all_three_breaches() -> void:
	var path := "user://depot_test.layout"
	var file := FileAccess.open(path, FileAccess.WRITE)
	var sbp := SpaceBlueprint.new()
	var source := FileAccess.get_file_as_string("res://assets/layouts/drafts/depot.blueprint")
	file.store_string(sbp.compile(source))
	file.close()
	assert_array(sbp.errors).is_empty()
	assert_int(int(sbp.stats["rejected_void_walls"])).is_equal(0)
	assert_int(int(sbp.stats["upper_clipped"])).is_equal(0)
	var check := await _check(path)
	assert_int(check.interest.upper_floating).is_equal(0)
	assert_int(check.interest.hub_count).is_equal(3)
	assert_float(check.interest.coherence).is_greater_equal(0.90)
	assert_int(check.interest.zones.size()).is_greater_equal(8)
	assert_bool(check.transfer.is_empty()).is_false()
	assert_int(check.interest.fingerprint.size()).is_equal(8)
	assert_float(check.interest.low_share).is_between(0.15, 0.25)
	assert_float(check.interest.divergence).is_greater_equal(1.0)
	assert_float(check.interest.score).is_greater_equal(65.0)
	assert_array(check.exposed[0]).is_empty()
	assert_array(check.exposed[1]).is_empty()
	assert_array(check.overlooks).is_empty()
	assert_int(check.routes[0].size()).is_equal(6)
	assert_int(check.routes[1].size()).is_greater_equal(4)


func _check_crossing(world: Skirmish, start: Vector3, end: Vector3) -> void:
	var path := world.path(start, end)
	assert_bool(world.reachable(start)).is_true()
	assert_bool(world.reachable(end)).is_true()
	assert_bool(path.is_empty()).is_false()
	for point: Vector3 in path:
		assert_float(point.y).is_equal_approx(start.y, 0.6)


func test_the_worst_cover_gap_reports_where_it_is() -> void:
	var route: PackedVector3Array = PackedVector3Array()
	for x: int in 31:
		route.append(Vector3(x, 0, 0))
	var covers: Array[Vector3] = [Vector3(0, 0, 0), Vector3(10, 0, 0), Vector3(30, 0, 0)]
	var gap: RouteGrid.Gap = RouteGrid.worst_gap(route, covers, 2.0)
	assert_float(gap.length).is_equal(15.0)
	assert_float(gap.at.x).is_between(18.0, 22.0)
