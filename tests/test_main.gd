extends GdUnitTestSuite


func test_main_scene_loads() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	assert_object(scene).is_not_null()
	var main: Node = auto_free(scene.instantiate())
	assert_str(main.name).is_equal("Main")
