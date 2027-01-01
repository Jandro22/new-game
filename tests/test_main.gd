extends GdUnitTestSuite

const MAIN: PackedScene = preload("res://scenes/main.tscn")


func test_main_scene_loads() -> void:
	var scene: PackedScene = MAIN
	assert_object(scene).is_not_null()
	var main: Node = auto_free(scene.instantiate())
	assert_str(main.name).is_equal("Main")


func test_starts_in_the_skirmish_and_f1_goes_through_the_areas() -> void:
	var main: Node = auto_free(MAIN.instantiate())
	add_child(main)
	assert_object(main.get_node_or_null("Skirmish")).is_not_null()
	var press: InputEventAction = InputEventAction.new()
	press.action = &"switch_area"
	press.pressed = true
	for area: String in ["TestRange", "RoadTrip", "Skirmish"]:
		Input.parse_input_event(press)
		await get_tree().physics_frame
		await get_tree().process_frame
		assert_object(main.get_node_or_null(area)).is_not_null()
