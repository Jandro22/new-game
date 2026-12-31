extends SceneTree
## Loads every project script and scene so parse and type errors surface.

const SKIP: Array[String] = ["res://addons", "res://.godot"]


func _initialize() -> void:
	var failed: Array[String] = []
	_scan("res://", failed)
	for path: String in failed:
		printerr("FAILED TO LOAD: ", path)
	quit(1 if failed else 0)


func _scan(dir_path: String, failed: Array[String]) -> void:
	for sub: String in DirAccess.get_directories_at(dir_path):
		var child: String = dir_path.path_join(sub)
		if child not in SKIP and not sub.begins_with("."):
			_scan(child, failed)
	for file: String in DirAccess.get_files_at(dir_path):
		if file.get_extension() not in ["gd", "tscn", "tres"]:
			continue
		var path: String = dir_path.path_join(file)
		var res: Resource = load(path)
		if res == null or (res is GDScript and not (res as GDScript).can_instantiate()):
			failed.append(path)
