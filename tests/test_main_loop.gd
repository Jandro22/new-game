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
	var before: float = war.now
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_float(war.now).is_greater(before)
	assert_object(world.depot.player).is_same(player)
	assert_object(world.depot.projectiles).is_same(world.projectiles)
	assert_vector(world.landscape.origin).is_equal(war.net.nodes[world.depot_node].at)
	world._take_seat(0)
	assert_object(player.seat).is_same(truck.seats()[0])
	world.seat = -1
	player.stand_up(Vector3(0, 1, 20))
	world._update_encounter()
	assert_object(world.encounter).is_not_null()
	var first: Bot = world.depot.bots[0]
	var entry: Ledger.Entry = war.soldiers[first.soldier.soldier_id()]
	assert_object(first.soldier.record).is_same(entry)
	assert_object(first.weapon).is_same(entry.weapon)
	first.soldier.hurt(first.soldier.part("Chest"), 17.0, Vector3.ZERO, Vector3.ZERO)
	assert_float(entry.health).is_equal(83.0)
	var stock: float = war.bases[0].stock[War.Good.SUPPLIES]
	assert_int(world.depot._draw(Skirmish.BLUE, 2)).is_equal(2)
	assert_float(war.bases[0].stock[War.Good.SUPPLIES]).is_equal_approx(stock - 0.1, 0.001)
	player.position = Vector3(0, 1, 400)
	world._update_encounter()
	assert_bool(world.depot._campaign_live).is_false()
	assert_object(world.encounter).is_not_null()
	assert_object(war.soldiers[entry.id]).is_same(entry)
	var battles: int = war.battles
	world._next_remote = war.now
	world._update_encounter()
	assert_int(war.battles).is_equal(battles + 1)
	assert_object(world.player).is_same(player)
	assert_object(world.truck).is_same(truck)


func test_save_load_restores_world_and_shared_soldier_references() -> void:
	var world: CampaignWorld = auto_free(CampaignWorld.new())
	add_child(world)
	world.seat = -1
	world.player.stand_up(Vector3(3, 1, 20))
	world._update_encounter()
	var entry: Ledger.Entry = world.depot.bots[0].soldier.record
	var id: int = entry.id
	entry.weapon.ammo = 11
	var clock: float = world.war.now
	var queue: PackedInt32Array = world.war._events._items.duplicate()
	assert_int(world.save_game(SAVE_FILE)).is_equal(OK)
	entry.weapon.ammo = 2
	world.war.advance(clock + 3600.0)
	assert_int(world.load_game(SAVE_FILE)).is_equal(OK)
	assert_float(world.war.now).is_equal(clock)
	assert_bool(world.war._events._items == queue).is_true()
	assert_int(world.war.soldiers[id].weapon.ammo).is_equal(11)
	assert_object(world.war.soldiers[id]).is_same(world.depot.bots[0].soldier.record)
	assert_vector(world.player.position).is_equal(Vector3(3, 1, 20))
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
