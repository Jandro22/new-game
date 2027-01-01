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


func test_aircraft_over_a_battle_hit_the_other_side_and_can_be_shot_down() -> void:
	var war: War = War.start(_net)
	var wing := AirForce.new(war)
	var battle: Battle = _fight(war)
	var losses: int = 0
	for step: int in 4000:
		war.now += 30.0
		wing.step()
		assert_int(_armed(wing, battle)).is_less_equal(AirForce.OVER_BATTLE)
	for count: int in wing.shot_down:
		losses += count
	assert_int(losses).is_greater(0)
	assert_int(wing.casualties[battle.defender]).is_greater(0)
	assert_int(battle.defender_ledger.fit_count()).is_less(300)


func test_passes_at_the_fight_on_foot_are_left_to_the_scene() -> void:
	var war: War = War.start(_net)
	var wing := AirForce.new(war)
	var battle: Battle = _fight(war)
	wing.live_node = battle.node
	var passes: Array[AirForce.Airframe] = []
	wing.struck.connect(func(frame: AirForce.Airframe) -> void: passes.append(frame))
	for step: int in 400:
		war.now += 30.0
		wing.step()
	assert_int(passes.size()).is_greater(0)
	assert_int(battle.defender_ledger.fit_count()).is_equal(300)


func _armed(wing: AirForce, battle: Battle) -> int:
	var count: int = 0
	for frame: AirForce.Airframe in wing.frames:
		var ours: bool = frame.faction == battle.attacker and frame.node == battle.node
		if frame.airborne and ours and AirForce.PASS_EVERY[frame.kind] > 0.0:
			count += 1
	return count


## Blue's landing zone attacking Red's, held open for as long as the test likes.
func _fight(war: War) -> Battle:
	var battle := Battle.new()
	battle.node = 1
	battle.from_node = 0
	battle.attacker = 0
	battle.defender = 1
	battle.attacker_ledger = Ledger.create(300)
	battle.defender_ledger = Ledger.create(300)
	battle.phase = Battle.Phase.FIGHT
	war.operations[999] = battle
	return battle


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
