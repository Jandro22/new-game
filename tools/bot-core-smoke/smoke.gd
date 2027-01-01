extends SceneTree
## Verifies the extension in a headless run or with the project's main scene loaded.


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var mode: String = "headless"
	if OS.get_cmdline_user_args().has("--game"):
		var scene_path: String = ProjectSettings.get_setting("application/run/main_scene")
		if change_scene_to_file(scene_path) != OK:
			push_error("Could not load the game's main scene.")
			quit(1)
			return
		await scene_changed
		mode = "game"
	if not ClassDB.class_exists(&"BotCoreSmoke"):
		push_error("BotCoreSmoke was not registered.")
		quit(1)
		return
	var probe: Object = ClassDB.instantiate(&"BotCoreSmoke")
	if probe == null or probe.call(&"answer") != 42:
		push_error("BotCoreSmoke.answer() did not return 42.")
		quit(1)
		return
	if not _test_neighbour_grid():
		push_error("BotNeighbourGrid returned unexpected candidates.")
		quit(1)
		return
	print("BotCoreSmoke passed in %s." % mode)
	quit()


func _test_neighbour_grid() -> bool:
	if not ClassDB.class_exists(&"BotNeighbourGrid"):
		return false
	var grid: Object = ClassDB.instantiate(&"BotNeighbourGrid")
	var points: PackedVector3Array = [
		Vector3(12.5, 0, 0), Vector3(11.5, 0, 0), Vector3(30, 0, 30), Vector3(12, 0, 0)
	]
	grid.call(&"rebuild", points, points, PackedInt32Array([1, 1, 0, -1]))
	var center: Vector3 = Vector3(12, 0, 0)
	return (
		grid.call(&"nearby", center, 1.0) == PackedInt32Array([0, 1, 3])
		and grid.call(&"sight_order", center, 0) == PackedInt32Array([0, 1])
		and grid.call(&"sight_order", Vector3(11.5, 0, 0), 0) == PackedInt32Array([1, 0])
	)
