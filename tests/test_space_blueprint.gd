extends GdUnitTestSuite

var _kit: Kit = Kit.load_file()


func test_space_blueprint_rejects_full_walls_inside_voids() -> void:
	var source: String = """
base: test_void
defender: red
boundary: polygon_organic(radius=60m, sides=8, seed=1)
spawns:
  blue:
    pos: [0, 40]
    size: [20, 10]
  red:
    pos: [0, -40]
    size: [20, 10]
voids:
  roads:
    - {id: main, width: 12, pts: [[-30, 0], [30, 0]]}
  plazas:
    - {id: yard, pos: [0, 0], size: [24, 24], angle: 0, objective: PUMPS}
buildings:
  - id: intruder
    pos: [0, 0]
    size: [10, 10]
    floors: 1
    facade_low: []
curtains:
  - {from: [-10, 0], to: [10, 0], kind: wall}
"""
	var sbp := SpaceBlueprint.new()
	var text := sbp.compile(source)
	assert_array(sbp.errors).is_empty()
	assert_int(int(sbp.stats["rejected_void_walls"])).is_greater(0)
	assert_array(Layout.parse(text, _kit).errors).is_empty()


func test_rotated_plate_floor_and_ramp_orientation() -> void:
	var text: String = (
		"ground 20 20\nspawn blue 0 0 8\nspawn red 0 0 -8\n"
		+ "plate floor 0 1 0 4 3 30\nplate bank 2 0 2 2 2 90\n"
	)
	var layout := Layout.parse(text, _kit)
	assert_array(layout.errors).is_empty()
	var slab := layout.placements[0].pieces(_kit)[0]
	assert_float(slab.size.x).is_equal_approx(16.0, 0.001)
	assert_float(slab.size.z).is_equal_approx(12.0, 0.001)
	assert_float(slab.yaw).is_equal_approx(deg_to_rad(30.0), 0.001)
	assert_bool(slab.segment).is_true()

	var ramp := layout.placements[1].pieces(_kit)[0]
	assert_bool(ramp.ramp).is_true()
	assert_float(ramp.size.x).is_equal_approx(8.0, 0.001)
	assert_float(ramp.size.z).is_equal_approx(8.0, 0.001)
	# At yaw = 90 deg CCW around +Y, local +Z (downhill) points toward +X.
	assert_float(ramp.at.x).is_equal_approx(12.0, 0.001)
	assert_float(ramp.at.z).is_equal_approx(8.0, 0.001)


func test_upper_walls_clipped_to_floor_union() -> void:
	var source: String = """
base: test_upper
defender: red
boundary: polygon_organic(radius=60m, sides=8, seed=7)
spawns:
  blue:
    pos: [0, 42]
    size: [20, 10]
  red:
    pos: [0, -42]
    size: [20, 10]
voids:
  plazas:
    - {id: basin, pos: [-26, 0], size: [22, 22], angle: 0, objective: PUMPS}
buildings:
  - id: west_hub
    pos: [-8, 0]
    size: [16, 16]
    floors: 2
    facade_low: [W]
  - id: east_hub
    pos: [16, 0]
    size: [16, 16]
    floors: 2
    objective: CONTROL
bridges:
  - {from: west_hub.E, to: east_hub.W, width: 6, railing: LOW_WALL}
"""
	var sbp := SpaceBlueprint.new()
	var text := sbp.compile(source)
	assert_array(sbp.errors).is_empty()
	assert_int(int(sbp.stats["upper_clipped"])).is_equal(0)
	assert_int(int(sbp.stats["bridges"])).is_equal(1)
	assert_float(float(sbp.stats["bridge_min_width"])).is_equal_approx(6.0, 0.001)
	assert_array(Layout.parse(text, _kit).errors).is_empty()


func test_buildings_must_stand_inside_the_clipped_boundary() -> void:
	var source := FileAccess.get_file_as_string("res://assets/layouts/drafts/depot.blueprint")
	var blueprint := SpaceBlueprint.new()
	blueprint.compile(source + "\nnorth_clip: 20\n")
	assert_str("\n".join(blueprint.errors)).contains("leaves the boundary")
