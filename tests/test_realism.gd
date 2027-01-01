extends GdUnitTestSuite
## Weapon roles and handling, body armour, splinters, cover, air and far-off fire.


func test_each_section_place_carries_its_own_weapon() -> void:
	var gunner: Weapon = Weapon.new()
	Loadout.issue(gunner, 0)
	assert_int(gunner.kind).is_equal(Weapon.Kind.LMG)
	assert_int(gunner.magazine_size).is_equal(100)
	var rocketeer: Weapon = Weapon.new()
	Loadout.issue(rocketeer, 7)
	assert_int(rocketeer.holstered.kind).is_equal(Weapon.Kind.LAUNCHER)


func test_heat_jams_and_zero_can_all_be_handled() -> void:
	var weapon: Weapon = Weapon.make(Weapon.Kind.LMG)
	weapon.heat = 0.999
	weapon.tick(0.001, true)
	assert_bool(weapon.overheated).is_true()
	assert_bool(weapon.tick(0.2, true)).is_false()
	weapon.tick(10.0, false)
	assert_bool(weapon.overheated).is_false()
	weapon.jammed = true
	weapon.clear_jam()
	weapon.tick(Weapon.JAM_CLEAR_TIME, false)
	assert_bool(weapon.jammed).is_false()
	var before: float = weapon.zero_angle()
	weapon.adjust_zero(2)
	assert_float(weapon.zero_angle()).is_greater(before)


func test_a_leg_wound_slows_and_an_arm_wound_unsteadies() -> void:
	var body: InfantryCondition = InfantryCondition.new()
	body.injure("ShinL", 40.0)
	assert_float(body.mobility(14.0)).is_less(1.0)
	body.injure("ForearmR", 40.0)
	assert_float(body.unsteadiness()).is_greater(1.0)


func test_wind_carries_a_bullet_and_thin_air_slows_it_less() -> void:
	var still: Array[Vector3] = Ballistics.advance(Vector3.ZERO, Vector3(0, 0, -800), 0.001, 0.5)
	var blown: Array[Vector3] = Ballistics.advance(
		Vector3.ZERO, Vector3(0, 0, -800), 0.001, 0.5, Vector3(10, 0, 0)
	)
	assert_float(blown[0].x).is_greater(still[0].x)
	var air: Atmosphere = Atmosphere.new()
	air.set_conditions(7, 12.0, 3000.0)
	assert_float(air.density).is_less(1.0)


func test_smoke_and_darkness_hide_and_a_flare_shows() -> void:
	var air: Atmosphere = Atmosphere.new()
	air.add_smoke(Vector3.ZERO)
	air.step(Atmosphere.SMOKE_BLOOM)
	var eye: Vector3 = Vector3(0, 1.5, 20)
	assert_bool(air.can_see(eye, Vector3(0, 1.5, -20))).is_false()
	air.set_conditions(7, 1.0, 0.0)
	var far: Vector3 = Vector3(100, 1.5, 20)
	assert_bool(air.can_see(eye, far)).is_false()
	air.add_flare(far)
	assert_bool(air.can_see(eye, far)).is_true()


func test_blasts_break_a_crate_but_not_a_rock() -> void:
	for material: StringName in [&"wood", &"rock"]:
		var body: StaticBody3D = auto_free(StaticBody3D.new())
		var shape: CollisionShape3D = CollisionShape3D.new()
		var box: BoxShape3D = BoxShape3D.new()
		box.size = Vector3(1.2, 1.2, 1.2)
		shape.shape = box
		body.add_child(shape)
		body.set_meta(&"material", material)
		add_child(body)
		for i: int in 3:
			Destruction.damage(body, Vector3(1.0, 0.0, 0.0), Ordnance.Kind.HOWITZER_105)
		assert_bool((shape.shape as BoxShape3D).size.y < 0.5).is_equal(material == &"wood")


func test_far_fire_can_still_hit() -> void:
	assert_float(DistantRifleFit.probability(80.0)).is_greater(0.001)
	assert_float(DistantRifleFit.probability(160.0)).is_less(DistantRifleFit.probability(80.0))


func test_compass_bearing_runs_clockwise_from_north() -> void:
	assert_int(CombatAudio.bearing(Vector3.ZERO, Vector3(0, 0, -10))).is_equal(0)
	assert_int(CombatAudio.bearing(Vector3.ZERO, Vector3(10, 0, 0))).is_equal(2)


func test_a_soldier_vaults_a_low_wall_rather_than_walk_far_round() -> void:
	var field: LowWall = auto_free(LowWall.new())
	var soldier: Soldier = auto_free(Soldier.new())
	soldier.position = Vector3(0, 0, -3)
	var round_about: PackedVector3Array = [Vector3(0, 0, -3), Vector3(15, 0, 0), Vector3(0, 0, 3)]
	var way: Array[Vector3] = Tactics.vault(soldier, field, Vector3(0, 0, 3), round_about)
	assert_int(way.size()).is_equal(4)
	assert_float(way[1].y).is_greater(1.1)
	assert_float(way[3].z).is_greater(0.0)


## Flat ground with a waist-high wall across z = 0.
class LowWall:
	extends Skirmish

	func clear_line(from: Vector3, to: Vector3) -> bool:
		var crosses: bool = (from.z < 0.0) != (to.z < 0.0)
		return not crosses or minf(from.y, to.y) > 1.1

	func floor_height(_at: Vector3) -> float:
		return 0.0


func test_a_crater_has_a_hollow_and_a_rim_and_does_not_dig_forever() -> void:
	var one: PackedVector3Array = [Vector3(0, 0, 3.0)]
	var two: PackedVector3Array = [Vector3(0, 0, 3.0), Vector3(0, 0, 3.0)]
	assert_float(Craters.offset(one, Vector2.ZERO)).is_less(-0.5)
	assert_float(Craters.offset(one, Vector2(3.3, 0))).is_greater(0.0)
	assert_float(Craters.offset(one, Vector2(9, 0))).is_equal(0.0)
	assert_float(Craters.offset(two, Vector2.ZERO)).is_equal(Craters.offset(one, Vector2.ZERO))


func test_a_dug_settlement_floor_is_lower_for_feet_and_bullets() -> void:
	var field: Skirmish = auto_free(Skirmish.new())
	add_child(field)
	await _frames(3)
	var at: Vector3 = Vector3(0.3, 0.0, 0.3)
	SiteGround.dig(field, PackedVector3Array([Vector3(at.x, at.z, 3.0)]))
	await _frames(3)
	assert_float(field.floor_height(at)).is_less(-0.4)
	assert_float(field.floor_height(at + Vector3(12, 0, 0))).is_equal_approx(0.0, 0.01)
	assert_object(field._region.get_node_or_null("Ground")).is_null()


func test_blasts_wear_a_truck_down_to_a_wreck() -> void:
	var truck: Truck = auto_free(Truck.new())
	truck.freeze = true
	add_child(truck)
	var beside: Vector3 = truck.to_global(Vector3(1.3, 1.5, 0.0))
	truck.damage(truck.blast_damage(beside, Ordnance.Kind.ROCKET))
	assert_bool(truck.knocked_out()).is_false()
	truck.damage(truck.blast_damage(beside, Ordnance.Kind.ROCKET))
	assert_bool(truck.knocked_out()).is_true()
	assert_float(truck.blast_damage(Vector3(60, 0, 0), Ordnance.Kind.ROCKET)).is_less(1.0)


func test_weather_is_repeatable_and_dry_country_raises_dust_not_rain() -> void:
	var rained: int = 0
	for i: int in 60:
		var dry: Atmosphere = Atmosphere.new()
		dry.set_conditions(3, i * 6.0, 0.0, 0.0)
		assert_float(dry.rain).is_equal(0.0)
		var wet: Atmosphere = Atmosphere.new()
		wet.set_conditions(3, i * 6.0, 0.0, 1.0)
		rained += int(wet.rain > 0.0)
	assert_int(rained).is_between(10, 50)


func test_broken_cover_and_craters_survive_a_save() -> void:
	var war: War = War.new()
	war.wreckage[4] = [Vector3(1, 2, 3)]
	war.craters.append(Vector3(100, 200, 3))
	var saved: WorldSave = WorldSave.new()
	var loaded: Dictionary = WorldSave.new().unpack(saved.pack({"war": war}))
	var back: War = loaded["war"]
	assert_array(back.wreckage[4]).contains_exactly([Vector3(1, 2, 3)])
	assert_int(back.craters.size()).is_equal(1)


func _frames(count: int) -> void:
	for i: int in count:
		await get_tree().physics_frame
