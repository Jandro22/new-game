extends GdUnitTestSuite

const HEAD: String = "ground 4 4\nspawn blue 0 0 1\nspawn red 0 0 -1\n"

var _kit: Kit = Kit.load_file()


func test_skirmish_layout_reads_cleanly() -> void:
	var layout: Layout = Layout.load_file(Skirmish.LAYOUT, _kit)
	assert_array(layout.errors).is_empty()
	assert_int(layout.placements.size()).is_greater(20)
	assert_vector(layout.spawns[0]).is_equal(Vector3(0, 0, 24))


func test_bad_lines_are_reported_with_their_numbers() -> void:
	var layout: Layout = Layout.parse(HEAD + "tower 0 0 0\nwall 0.1 0 0\nwall 0 zero 0", _kit)
	assert_int(layout.errors.size()).is_equal(3)
	assert_str(layout.errors[0]).is_equal("line 4: unknown module 'tower'")
	assert_str(layout.errors[1]).contains("line 5")
	assert_array(layout.placements).is_empty()


func test_a_quarter_turn_swaps_a_wall_onto_the_other_axis() -> void:
	var piece: Kit.Piece = _kit.pieces("low_wall", Vector3(8, 0, 4), 1)[0]
	assert_vector(piece.size).is_equal(Vector3(0.4, 1.5, 4.0))
	assert_vector(piece.at).is_equal_approx(Vector3(8, 0.75, 4), Vector3.ONE * 0.001)


func test_every_module_builds_with_a_known_material() -> void:
	for module: String in _kit.names():
		for turn: int in 4:
			for piece: Kit.Piece in _kit.pieces(module, Vector3.ZERO, turn):
				assert_bool(Penetration.MATERIALS.has(piece.material)).is_true()
				assert_float(minf(piece.size.x, piece.size.z)).is_greater(0.0)


func test_ramps_meet_their_floor_in_every_direction() -> void:
	# The high end of each ramp must reach the module's rise, whichever way it is turned.
	for turn: int in 4:
		var arena: Arena = auto_free(Arena.new())
		add_child(arena)
		var piece: Kit.Piece = _kit.pieces("ramp", Vector3.ZERO, turn)[0]
		var body: StaticBody3D = arena._ramp(
			"R", piece.at, piece.size.z, piece.size.y, Color.WHITE, turn, piece.size.x
		)
		var length: float = Vector2(piece.size.z, piece.size.y).length()
		var high: Vector3 = body.transform * Vector3(0.0, 0.2, -length * 0.5)
		var low: Vector3 = body.transform * Vector3(0.0, 0.2, length * 0.5)
		assert_float(high.y).is_equal_approx(3.0, 0.001)
		assert_float(low.y).is_equal_approx(0.0, 0.001)
		assert_float(Vector2(low.x - piece.at.x, low.z - piece.at.z).length()).is_less(0.001)


func test_a_repeat_fills_a_block_of_cells() -> void:
	var layout: Layout = Layout.parse(HEAD + "mass 0.5 0 0.5 *3x2\nwall 0 0 0 *x", _kit)
	assert_int(layout.placements.size()).is_equal(6)
	assert_vector(layout.placements[5].at).is_equal(Vector3(10, 0, 6))
	assert_array(layout.errors).is_equal(["line 5: '*x' is not a repeat"])
