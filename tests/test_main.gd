extends GdUnitTestSuite

const MAIN: PackedScene = preload("res://scenes/main.tscn")


func test_main_scene_loads() -> void:
	var scene: PackedScene = MAIN
	assert_object(scene).is_not_null()
	var main: Node = auto_free(scene.instantiate())
	assert_str(main.name).is_equal("Main")


func test_campaign_map_keeps_the_world_and_actors_in_place() -> void:
	var main: Node = auto_free(MAIN.instantiate())
	add_child(main)
	var world: CampaignWorld = main.get_node_or_null("World") as CampaignWorld
	assert_object(world).is_not_null()
	if world == null:
		return
	var player: Player = world.player
	var truck: Truck = world.truck
	var press: InputEventKey = InputEventKey.new()
	press.keycode = KEY_F2
	press.pressed = true
	assert_bool(world._map.visible).is_false()
	world._unhandled_input(press)
	assert_bool(world._map.visible).is_true()
	assert_int(world._map._list.item_count).is_equal(world.war.bases.size())
	world._unhandled_input(press)
	assert_bool(world._map.visible).is_false()
	assert_object(main.get_node("World")).is_same(world)
	assert_object(world.player).is_same(player)
	assert_object(world.truck).is_same(truck)
