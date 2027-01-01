extends GdUnitTestSuite

const MAIN_SCRIPT: GDScript = preload("res://scripts/main.gd")
const SAVE_FILE: String = "user://world-test.save"


func test_depot_and_truck_share_player_clock_and_roster() -> void:
	var main: Node = auto_free(MAIN_SCRIPT.new())
	add_child(main)
	var world: CampaignWorld = main.get_node("World")
	var player: Player = world.player
	var truck: Truck = world.truck
	var war: War = world.war
	assert_float(world.passage.progress).is_equal(0.0)
	assert_int(world._riders.size()).is_greater(0)
	assert_object(world.deployment).is_not_null()
	var before: float = war.now
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_float(war.now).is_greater(before)
	assert_object(world.depot.player).is_same(player)
	assert_object(world.depot.projectiles).is_same(world.projectiles)
	assert_vector(world.landscape.origin).is_equal(war.net.nodes[0].at)
	assert_int(world.sites.pads.size()).is_equal(Theatre.BASES + Theatre.FACTIONS)
	world._take_seat(0)
	assert_object(player.seat).is_same(truck.seats()[0])
	world.seat = -1
	var depot_at: Vector3 = world.sites.centre(
		world.depot_node, world.landscape.origin, world._datum
	)
	player.stand_up(depot_at + Vector3(0, 1, 20))
	world._update_encounter()
	assert_object(world.encounter).is_null()
	var operation: Battle = _launch_test_attack(world, world.depot_node)
	world._update_encounter()
	assert_object(world.encounter).is_same(operation)
	var first: Bot = world.depot.bots[0]
	var entry: Ledger.Entry = war.soldiers[first.soldier.soldier_id()]
	assert_object(first.soldier.record).is_same(entry)
	assert_object(first.weapon).is_same(entry.weapon)
	first.soldier.hurt(first.soldier.part("Chest"), 17.0, Vector3.ZERO, Vector3.ZERO)
	assert_float(entry.health).is_equal(83.0)
	var stock: float = war.bases[0].stock[War.Good.SUPPLIES]
	assert_int(world.depot._draw(Skirmish.BLUE, 2)).is_equal(2)
	assert_float(war.bases[0].stock[War.Good.SUPPLIES]).is_equal_approx(stock - 0.1, 0.001)
	player.position = depot_at + Vector3(0, 1, 400)
	world._update_encounter(0.2)
	assert_bool(world.depot._campaign_live).is_false()
	assert_object(world.encounter).is_null()
	assert_object(world._distant_operation).is_same(operation)
	assert_int(world.depot.bots.size()).is_equal(0)
	assert_object(war.operations[operation.id]).is_same(operation)
	assert_object(war.soldiers[entry.id]).is_same(entry)
	var attacker_before: Array[Array] = _roster_state(operation.attacker_ledger)
	var defender_before: Array[Array] = _roster_state(operation.defender_ledger)
	player.position = depot_at + Vector3(0, 1, 20)
	world._update_encounter()
	assert_object(world.encounter).is_same(operation)
	assert_object(world._distant_operation).is_null()
	assert_bool(_roster_state(operation.attacker_ledger) == attacker_before).is_true()
	assert_bool(_roster_state(operation.defender_ledger) == defender_before).is_true()
	player.position = depot_at + Vector3(0, 1, 600)
	world._update_encounter()
	assert_object(world._distant_operation).is_null()
	var battles: int = war.battles
	war.advance(war.now + War.HOUR)
	assert_int(war.battles).is_greater(battles)
	assert_object(world.player).is_same(player)
	assert_object(world.truck).is_same(truck)


func _roster_state(ledger: Ledger) -> Array[Array]:
	var state: Array[Array] = []
	for entry: Ledger.Entry in ledger.entries:
		state.append(
			[entry.id, entry.health, entry.health_state, entry.weapon.ammo, entry.weapon.spares]
		)
	return state


func test_capture_takes_surviving_defenders_prisoner() -> void:
	var war: War = War.start(SupplyNet.build(Continent.open()))
	var base: War.Base = war.bases[1]
	var entry: Ledger.Entry = base.ledger.entries[0]
	entry.health = 55.0
	entry.health_state = Ledger.HealthState.DOWN
	war.capture(1, 0)
	assert_int(entry.health_state).is_equal(Ledger.HealthState.CAPTURED)
	assert_float(entry.health).is_equal(55.0)
	assert_object(war.soldiers[entry.id]).is_same(entry)
	assert_int(war.defeated_killed).is_equal(0)


func test_save_load_restores_world_and_shared_soldier_references() -> void:
	var world: CampaignWorld = auto_free(CampaignWorld.new())
	add_child(world)
	world.seat = -1
	var other_node: int = -1
	for node: int in range(Theatre.FACTIONS, world.war.bases.size()):
		if node != world.depot_node and world.war.net.types[node] == Theatre.Type.FORT:
			other_node = node
			break
	var operation: Battle = _launch_test_attack(world, other_node)
	var centre: Vector3 = world.sites.centre(other_node, world.landscape.origin, world._datum)
	var foot: Vector3 = centre + Vector3(3, 1, 20)
	world.player.stand_up(foot)
	world._update_encounter()
	assert_int(world.site_node).is_equal(other_node)
	assert_object(world.encounter).is_same(operation)
	var entry: Ledger.Entry = world.depot.bots[0].soldier.record
	var id: int = entry.id
	entry.weapon.ammo = 11
	world.player.condition.wound(0.2, 15.0)
	world.player.condition.grenades = 1
	world.player.restore_pose(true, false)
	assert_bool(world.projectiles.throw_grenade(foot, Vector3.FORWARD)).is_true()
	var clock: float = world.war.now
	var queue: PackedInt32Array = world.war._events._items.duplicate()
	assert_int(world.save_game(SAVE_FILE)).is_equal(OK)
	entry.weapon.ammo = 2
	world.player.condition = InfantryCondition.new()
	world.player.restore_pose(false, false)
	world.projectiles.grenades.restore([])
	world.war.advance(clock + 3600.0)
	assert_int(world.load_game(SAVE_FILE)).is_equal(OK)
	assert_float(world.war.now).is_equal(clock)
	assert_bool(world.war._events._items == queue).is_true()
	assert_int(world.war.soldiers[id].weapon.ammo).is_equal(11)
	assert_object(world.war.soldiers[id]).is_same(world.depot.bots[0].soldier.record)
	assert_vector(world.player.position).is_equal(foot)
	assert_bool(world.player.prone).is_true()
	assert_str(world.player.condition.last_wound).is_equal("Legs")
	assert_int(world.player.condition.grenades).is_equal(1)
	assert_int(world.projectiles.grenades.live.size()).is_equal(1)
	DirAccess.remove_absolute(SAVE_FILE)


func test_depot_has_two_walkable_perimeter_openings() -> void:
	var depot: Skirmish = auto_free(Skirmish.new())
	depot.layout_path = Skirmish.DEPOT_LAYOUT
	add_child(depot)
	depot.set_physics_process(false)
	for tick: int in 6:
		await get_tree().physics_frame
	var space: PhysicsDirectSpaceState3D = depot.get_world_3d().direct_space_state
	var capsule: CapsuleShape3D = CapsuleShape3D.new()
	capsule.radius = 0.32
	capsule.height = 1.75
	for crossing: Array in [
		[Vector3(-72, 0, 2), Vector3(-54, 0, 2)],
		[Vector3(73, 0, 17), Vector3(59, 0, 6)],
	]:
		var outside: Vector3 = crossing[0]
		var inside: Vector3 = crossing[1]
		assert_bool(depot.clear_line(outside + Vector3.UP, inside + Vector3.UP)).is_true()
		var sweep: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
		sweep.shape = capsule
		sweep.collision_mask = 1
		sweep.transform.origin = outside + Vector3.UP * 0.93
		sweep.motion = inside - outside
		assert_float(space.cast_motion(sweep)[0]).is_equal(1.0)
		sweep.transform.origin += sweep.motion
		sweep.motion = outside - inside
		assert_float(space.cast_motion(sweep)[0]).is_equal(1.0)


func _launch_test_attack(world: CampaignWorld, node: int) -> Battle:
	var war: War = world.war
	war.attacks_enabled = false
	war.operations.clear()
	var target: War.Base = war.bases[node]
	target.faction = 1
	target.ledger = Ledger.create(16, 8)
	war.register_ledger(target.ledger)
	var route: SupplyNet.Trip = SupplyNet.Trip.new()
	route.from = 0
	route.to = node
	route.mode = Journey.Ride.TRUCK
	route.times = [0.0, 1.0]
	route.path = [war.net.nodes[0].at, war.net.nodes[node].at]
	var operation: Battle = Battle.launch(war, route, war.vehicles[0])
	war.advance(war.now + 1.0)
	return operation
