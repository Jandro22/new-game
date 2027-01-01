extends GdUnitTestSuite
## Each repair method on a small base, without building a world.


func _base() -> Dictionary:
	return {
		"defender": "red",
		"boundary": [[-70, -70], [70, -70], [70, 70], [-70, 70]],
		"spawns":
		{
			"blue": {"pos": [0, 55], "size": [22, 12]},
			"red": {"pos": [0, -55], "size": [22, 12]},
		},
		"voids": {},
		"buildings": [],
	}


func test_overlap_is_the_shortest_way_apart() -> void:
	var a: PackedVector2Array = SpaceGeom.obb_poly(Vector2.ZERO, Vector2(10, 10), 0.0)
	var b: PackedVector2Array = SpaceGeom.obb_poly(Vector2(8, 1), Vector2(10, 10), 0.0)
	assert_vector(BaseSolver.overlap(a, b)).is_equal_approx(Vector2(-2, 0), Vector2.ONE * 0.01)
	var far: PackedVector2Array = SpaceGeom.obb_poly(Vector2(30, 0), Vector2(10, 10), 0.0)
	assert_vector(BaseSolver.overlap(a, far)).is_equal(Vector2.ZERO)


func test_relax_parts_halls_and_keeps_them_inside() -> void:
	var data: Dictionary = _base()
	data["buildings"] = [
		{"id": "a", "pos": [60, 0], "size": [16, 12]},
		{"id": "b", "pos": [62, 4], "size": [16, 12]},
	]
	var none: Array[Vector2] = []
	assert_float(BaseSolver.relax(data, {}, none)).is_less(0.1)
	var halls: Array[BaseSolver.Body] = BaseSolver.bodies(data).slice(0, 2)
	var overlap: Vector2 = BaseSolver.overlap(halls[0].polygons()[0], halls[1].polygons()[0])
	assert_vector(overlap).is_equal(Vector2.ZERO)
	for hall: BaseSolver.Body in halls:
		for corner: Vector2 in hall.polygons()[0]:
			assert_float(corner.x).is_less(70.0 - SpaceBlueprint.CONTAINMENT)


func test_few_containers_cut_many_lines_and_spare_the_route() -> void:
	var data: Dictionary = _base()
	var lines: Array[PackedVector3Array] = []
	for i: int in 9:
		lines.append(PackedVector3Array([Vector3(-40, 1.65, i - 4), Vector3(40, 1.65, 4 - i)]))
	var route: PackedVector3Array = PackedVector3Array()
	for z: int in range(-40, 41):
		route.append(Vector3(0, 0, z))
	(
		assert_int(
			BaseSolver.cut_lines(
				data, lines, [route], {}, func(_site: BaseSolver.Site) -> bool: return true
			)
		)
		. is_equal(0)
	)
	var containers: Array = data["containers"]
	assert_int(containers.size()).is_less_equal(2)
	for spot: Array in containers:
		var shape: PackedVector2Array = SpaceGeom.obb_poly(
			Vector2(spot[0], spot[1]), Vector2(spot[5], spot[6]), spot[2]
		)
		for point: Vector3 in route:
			var on_route: Vector2 = Vector2(point.x, point.z)
			assert_bool(Geometry2D.is_point_in_polygon(on_route, shape)).is_false()


func test_islands_leave_no_bare_stretch() -> void:
	var data: Dictionary = _base()
	var route: PackedVector3Array = PackedVector3Array()
	for x: int in range(-20, 21):
		route.append(Vector3(x, 0, 0))
	BaseSolver.fill_gaps(data, [route], func(_site: BaseSolver.Site) -> bool: return true)
	var covers: Array[Vector3] = []
	for island: Array in data["islands"]:
		covers.append(Vector3(island[0], 0, island[1]))
	assert_float(RouteGrid.worst_gap(route, covers, LayoutCheck.COVER_REACH).length).is_less(
		LayoutCheck.BROKEN_COVER_GAP
	)
