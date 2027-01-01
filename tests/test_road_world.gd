extends GdUnitTestSuite


func test_materialized_patrol_preserves_records_through_save_load() -> void:
	var world: CampaignWorld = auto_free(CampaignWorld.new())
	add_child(world)
	world.set_physics_process(false)
	world._road_life.set_physics_process(false)
	while not world.landscape.is_ready(world.truck.global_position):
		await get_tree().process_frame
	var patrol: RoadPatrol = RoadPatrol.new()
	patrol.faction = Faction.Id.RED
	patrol.home = Faction.Id.RED
	patrol.at = world.map_position(world.truck.position)
	patrol.until = world.war.now + War.HOUR
	patrol.roster = Ledger.create(4)
	world.war.register_ledger(patrol.roster)
	world.war.road_patrols.append(patrol)
	world._road_life._materialize_patrol(patrol)
	assert_int(world._road_life._party.size()).is_greater(0)
	if world._road_life._party.is_empty():
		return
	var soldier: Soldier = world._road_life._party[0]
	var id: int = soldier.record.id
	soldier.health = 55.0
	var path: String = "user://road-patrol-test-%d.save" % OS.get_process_id()
	assert_int(world.save_game(path)).is_equal(OK)
	soldier.health = 1.0
	assert_int(world.load_game(path)).is_equal(OK)
	assert_float(world.war.soldiers[id].health).is_equal(55.0)
	var found: bool = false
	for saved: RoadPatrol in world.war.road_patrols:
		for entry: Ledger.Entry in saved.roster.entries:
			if entry.id == id:
				found = true
				assert_bool(saved.engaged).is_false()
	assert_bool(found).is_true()
	DirAccess.remove_absolute(path)
