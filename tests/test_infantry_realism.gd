extends GdUnitTestSuite


func test_located_wounds_affect_health_mobility_and_treatment() -> void:
	var condition := InfantryCondition.new()
	assert_float(condition.wound(0.9, 20.0)).is_equal(50.0)
	assert_float(condition.wound(0.2, 20.0)).is_less(20.0)
	assert_float(condition.mobility(22.0)).is_less(condition.mobility(14.0))
	assert_float(condition.step(1.0, false)).is_greater(0.0)
	condition.step(1.25, true)
	condition.step(1.25, true)
	assert_float(condition.bleeding).is_equal(0.0)
	assert_int(condition.dressings).is_equal(1)
	assert_float(condition.legs).is_greater(0.0)
	condition.exert(10.0, true, 22.0)
	assert_bool(condition.winded).is_true()
	condition.exert(3.0, false, 22.0)
	assert_bool(condition.winded).is_false()


func test_uncrewed_mortar_cannot_fire() -> void:
	var arena: Skirmish = auto_free(Skirmish.new())
	arena.rng_seed = 1
	arena.squad_size = 6
	add_child(arena)
	assert_int(arena.fire_support.stations.size()).is_equal(2)
	for station: Dictionary in arena.fire_support.stations:
		var member: Bot = station.crew[0]
		member.nerve.surrendered = true
	arena.elapsed_time = 70.0
	arena.fire_support.step(arena, 1.0)
	assert_int(arena._incoming_shells.size()).is_equal(0)
	assert_int(arena.mortar_bombs[0]).is_equal(Skirmish.MORTAR_BOMBS)


func test_moving_soldier_cannot_enter_another_soldiers_space() -> void:
	var arena: Skirmish = auto_free(Skirmish.new())
	arena.mortars_enabled = false
	add_child(arena)
	var body: Soldier = arena.bots[0].soldier
	var other: Soldier = arena.bots[1].soldier
	body.position = Vector3.ZERO
	other.position = Vector3.RIGHT * 0.6
	(
		assert_bool(
			arena._neighbours.can_occupy(body, Vector3.RIGHT * 0.1, arena.bots, arena.player)
		)
		. is_false()
	)
	(
		assert_bool(
			arena._neighbours.can_occupy(body, Vector3.LEFT * 0.1, arena.bots, arena.player)
		)
		. is_true()
	)


func test_vault_clears_low_cover_and_stops_at_a_high_wall() -> void:
	var arena: Arena = auto_free(Arena.new())
	add_child(arena)
	arena._build_ground(Vector2(12.0, 12.0))
	arena._block("Low", Vector3(2.0, 0.65, 0.3), Vector3(0.0, 0.325, -0.85))
	arena._block("High", Vector3(2.0, 2.2, 0.3), Vector3(0.0, 1.1, 0.85))
	await get_tree().physics_frame
	var player: Player = arena.player
	player._begin_vault()
	assert_int(player._vault_waypoints.size()).is_equal(3)
	for _tick: int in 55:
		if player._vault_waypoints.is_empty():
			break
		player._step_vault(1.0 / 60.0)
	assert_float(player.position.z).is_less(-1.5)
	player.stand_up(Vector3.ZERO)
	player.yaw = PI
	player._begin_vault()
	assert_int(player._vault_waypoints.size()).is_equal(0)


func test_manned_mortar_uses_local_launch_position_and_ammunition() -> void:
	var arena: Skirmish = auto_free(Skirmish.new())
	arena.rng_seed = 1
	arena.squad_size = 6
	add_child(arena)
	var battery: Dictionary = arena.fire_support.stations[0]
	var gun: MeshInstance3D = battery.model
	var observer: Bot = arena.bots[0]
	observer.target = arena.bots[-1].soldier.part("Head")
	arena.elapsed_time = 15.0
	arena.fire_support.step(arena, 1.0 / 60.0)
	assert_int(arena._incoming_shells.size()).is_equal(1)
	assert_int(arena.mortar_bombs[0]).is_equal(Skirmish.MORTAR_BOMBS - 1)
	if not arena._incoming_shells.is_empty():
		assert_vector(arena._incoming_shells[0].pos).is_equal(gun.position + Vector3.UP * 0.55)
