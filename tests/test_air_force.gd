extends GdUnitTestSuite
## The air wing: every type has a model and a base, sorties take off and come home, and
## airfields have somewhere to put them.

var _net: SupplyNet = SupplyNet.build(Continent.open())


func test_every_type_has_a_model_that_stands_on_the_ground() -> void:
	for kind: int in Aircraft.Kind.size():
		var model := AircraftModel.new(kind as Aircraft.Kind, Color.BLUE)
		var lowest: float = INF
		for part: Node in model.find_children("*", "MeshInstance3D", true, false):
			var mesh := part as MeshInstance3D
			var at: Transform3D = mesh.transform
			var above := mesh.get_parent() as Node3D
			while above != model:
				at = above.transform * at
				above = above.get_parent() as Node3D
			lowest = minf(lowest, (at * mesh.get_aabb()).position.y)
		assert_float(lowest).is_between(-0.2, 0.2)
		model.free()


func test_both_factions_get_a_whole_wing_based_on_their_airfields() -> void:
	var war: War = War.start(_net)
	var wing := AirForce.new(war)
	var each: int = 0
	for count: int in Aircraft.WING:
		each += count
	assert_int(wing.frames.size()).is_equal(each * Theatre.FACTIONS)
	for frame: AirForce.Airframe in wing.frames:
		assert_bool(_net.is_airfield(frame.home)).is_true()
		assert_int(war.bases[frame.home].faction).is_equal(frame.faction)


func test_a_sortie_takes_off_from_the_runway_and_comes_back() -> void:
	var war: War = War.start(_net)
	var wing := AirForce.new(war)
	var flown: Dictionary[int, bool] = {}
	for step: int in int(AirForce.TURNAROUND.y / 30.0) + 1:
		war.now += 30.0
		wing.step()
		for frame: AirForce.Airframe in wing.frames:
			if frame.airborne and not flown.has(frame.id):
				flown[frame.id] = true
				_check_flight(frame)
	assert_int(flown.size()).is_equal(wing.frames.size())
	war.now += 7200.0
	wing.step()
	(
		assert_bool(wing.frames.all(func(f: AirForce.Airframe) -> bool: return not f.airborne))
		. is_true()
	)


func _check_flight(frame: AirForce.Airframe) -> void:
	assert_float(AirForce.place(frame, 0.0).z).is_equal(0.0)
	assert_float(AirForce.place(frame, frame.until).z).is_equal(0.0)
	for i: int in range(1, frame.times.size()):
		assert_float(frame.times[i]).is_greater_equal(frame.times[i - 1])


func test_airfield_layouts_have_a_runway_and_a_place_for_every_kind() -> void:
	var kit: Kit = Kit.load_file()
	for file: String in ["airfield", "landing"]:
		var layout: Layout = Layout.load_file("res://assets/layouts/campaign/%s.layout" % file, kit)
		assert_array(layout.errors).is_empty()
		assert_int(layout.runways.size()).is_equal(1)
		var sizes: Dictionary[String, bool] = {}
		for stand: Layout.Stand in layout.stands:
			sizes[stand.size] = true
		for kind: int in Aircraft.Kind.size():
			assert_bool(sizes.has(Aircraft.stand(kind as Aircraft.Kind))).is_true()
