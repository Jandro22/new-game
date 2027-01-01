extends GdUnitTestSuite

const HEAD: String = "ground 20 20\nspawn blue 0 0 8\nspawn red 0 0 -8\n"

var _kit: Kit = Kit.load_file()


func test_a_building_becomes_walls_with_its_openings() -> void:
	var blueprint: Blueprint = Blueprint.new()
	var layout: Layout = Layout.parse(blueprint.compile(HEAD + "building 0 0 4 3 N1 S0:2"), _kit)
	assert_array(blueprint.errors).is_empty()
	assert_array(layout.errors).is_empty()
	var count: Dictionary[String, int] = {}
	for placement: Layout.Placement in layout.placements:
		count[placement.module] = count.get(placement.module, 0) + 1
	# Fourteen cells of edge: two open bays, one authored door and a side exit.
	assert_int(count["wall"]).is_equal(10)
	assert_int(count["doorway"]).is_equal(2)


func test_nothing_may_be_built_on_a_road_or_another_building() -> void:
	var blueprint: Blueprint = Blueprint.new()
	blueprint.compile(
		HEAD + "building 0 0 4 4\nroad 2 -5 3 20\nblock -6 0\nbuilding -7 -1 3 3\nwall 0 2 6 0"
	)
	(
		assert_array(blueprint.errors)
		. is_equal(
			[
				"line 4: building stands on a road",
				"line 7: building stands on a block or deck",
				"line 8: wall stands across a road",
			]
		)
	)


func test_blocks_and_decks_may_stand_inside_a_building() -> void:
	var blueprint: Blueprint = Blueprint.new()
	var text: String = blueprint.compile(HEAD + "building 0 0 6 6\ndeck 2 2 2 2 S\nblock 1 1")
	assert_array(blueprint.errors).is_empty()
	assert_array(Layout.parse(text, _kit).errors).is_empty()
	assert_str(text).contains("half_ramp 3.0 0 4.5 0")


func test_cover_leaves_the_middle_of_a_road_clear() -> void:
	var blueprint: Blueprint = Blueprint.new()
	var layout: Layout = Layout.parse(blueprint.compile(HEAD + "road -2 -10 4 20\ncover 2"), _kit)
	assert_int(layout.placements.size()).is_greater(20)
	for placement: Layout.Placement in layout.placements:
		# Both shoulders sit outside the full road width.
		assert_float(absf(placement.at.x)).is_greater_equal(8.0)


func test_closed_rooms_get_exits_and_a_partition_door() -> void:
	var bp := Blueprint.new()
	var text := bp.compile(HEAD + "building -3 -3 6 6 N0 W0\nwall 0 -3 0 6")
	assert_array(bp.errors).is_empty()
	assert_int(text.count("doorway ")).is_equal(3)
	assert_str(text).contains("doorway 0.0 0 ")
	var sealed := bp.compile(HEAD + "building 0 0 3 3")
	assert_array(bp.errors).is_empty()
	assert_int(sealed.count("doorway ")).is_equal(2)


func test_duplicate_edges_and_obstructed_ramps_are_rejected() -> void:
	var bp := Blueprint.new()
	bp.compile(HEAD + "wall 0 0 4 0\nbuilding 0 0 4 4")
	assert_array(bp.errors).is_not_empty()
	bp.compile(HEAD + "deck 0 0 2 2 S\nroad 0 2 4 3")
	assert_array(bp.errors).is_equal(["line 4: ramp stands on a road"])


func test_depot_compiles_without_losing_a_ramp() -> void:
	var sbp := SpaceBlueprint.new()
	var source := FileAccess.get_file_as_string("res://assets/layouts/drafts/depot.blueprint")
	assert_bool(SpaceBlueprint.is_space_blueprint(source)).is_true()
	var text := sbp.compile(source)
	assert_array(sbp.errors).is_empty()
	assert_array(Layout.parse(text, _kit).errors).is_empty()
	assert_int(int(sbp.stats["rejected_void_walls"])).is_equal(0)
	assert_int(int(sbp.stats["upper_clipped"])).is_equal(0)
	assert_int(int(sbp.stats["ramps"])).is_equal(6)
	assert_int(int(sbp.stats["bridges"])).is_equal(2)
	assert_float(float(sbp.stats["bridge_min_width"])).is_greater_equal(6.0)
	assert_str(text).contains("plate floor ")
	assert_str(text).contains("plate bank ")
	assert_str(text).contains("plate machine ")
	assert_str(text).contains("plate crates ")


func test_bridge_must_have_access_and_distinct_space() -> void:
	var bp := Blueprint.new()
	bp.compile(HEAD + "bridge -3 -1 6 2")
	assert_array(bp.errors).is_not_empty()
	bp.compile(HEAD + "bridge -3 -1 6 2\nmezzanine -2 -1 2 2")
	assert_array(bp.errors).contains(["line 5: overlapping upper floors"])
	bp.compile(
		HEAD + "road -1 -9 2 18\nbridge -3 -1 6 2\nramp_bank -5 -1 2 2 W\nramp_bank 3 -1 2 2 E"
	)
	assert_array(bp.errors).is_empty()


func test_one_wide_ramp_is_not_two_independent_exits() -> void:
	var bp := Blueprint.new()
	bp.compile(HEAD + "mezzanine -3 -1 6 2\nramp_bank -5 -1 2 2 W")
	assert_array(bp.errors).contains(["upper floor needs two ramp exits"])
	bp.compile(
		HEAD + "mezzanine -3 -1 6 2\nramp_bank -5 -1 2 2 W\nramp_bank 3 -1 2 2 E\nparapet 3 -1 0 2"
	)
	assert_array(bp.errors).is_not_empty()


func test_diagonal_cover_uses_both_wall_faces() -> void:
	var bp := Blueprint.new()
	var plan := Layout.parse(bp.compile(HEAD + "segment wall 0.25 0 3.25 4"), _kit)
	assert_array(bp.errors).is_empty()
	assert_array(plan.errors).is_empty()
	var piece := plan.placements[0].pieces(_kit)[0]
	assert_float(piece.size.x).is_equal_approx(20.0, 0.001)
	var field := CoverField.new()
	field.add_wall(piece.at, piece.size, piece.yaw, piece.segment)
	var tangent := Vector3(0.6, 0, 0.8)
	var normal := Vector3(-0.8, 0, 0.6)
	assert_int(field.points.size()).is_greater(2)
	for i: int in field.points.size():
		var delta := field.points[i] - Vector3.RIGHT
		var expected: float = (
			(piece.size.z * 0.5 + CoverField.STAND_OFF) * (-1 if i % 2 == 0 else 1)
		)
		assert_float(delta.dot(normal)).is_equal_approx(expected, 0.001)
		assert_float(delta.dot(tangent)).is_between(0.6, 19.4)


func test_invalid_segments_fail_before_emission() -> void:
	var bp := Blueprint.new()
	for line: String in [
		"segment wall 0 0 0 0",
		"segment wall 1 2 bad 4",
		"segment wall 0 0 20 2",
		"road 0 0 2 2\nsegment timber -1 -1 3 3"
	]:
		bp.compile(HEAD + line)
		assert_array(bp.errors).is_not_empty()
