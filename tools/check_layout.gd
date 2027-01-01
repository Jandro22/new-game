extends SceneTree
## Measures layouts without graphics. Exits 1 if any is broken.
## godot --headless --path . -s res://tools/check_layout.gd [-- res://assets/layouts/x.layout]

const FOLDER: String = "res://assets/layouts"
## Plan images go here; Git and the editor ignore it.
const PLANS: String = "res://.screenshots"


func _initialize() -> void:
	var paths: PackedStringArray = OS.get_cmdline_user_args()
	if paths.is_empty():
		for file: String in DirAccess.get_files_at(FOLDER):
			if file.get_extension() == "layout":
				paths.append(FOLDER.path_join(file))
	_check_all(paths)


func _check_all(paths: PackedStringArray) -> void:
	var broken: bool = false
	for path: String in paths:
		broken = await _check(path) or broken
	quit(1 if broken else 0)


## Prints one layout's report. Returns true if it is broken.
func _check(path: String) -> bool:
	print("== ", path.get_file())
	var layout: Layout = Layout.load_file(path, Kit.load_file())
	if not layout.errors.is_empty():
		for problem: String in layout.errors:
			print("ERROR ", problem)
		return true
	var world: Skirmish = Skirmish.new()
	world.layout_path = path
	root.add_child(world)
	for i: int in 120:
		await physics_frame
		if world.cover_checked:
			break
	if not world.cover_checked:
		print("ERROR blue's spawn cannot walk to red's")
		world.free()
		return true
	world.set_physics_process(false)
	var check: LayoutCheck = LayoutCheck.run(world, layout)
	for line: String in check.lines:
		print(line)
	for problem: String in check.errors:
		print("ERROR ", problem)
	for problem: String in check.warnings:
		print("WARN ", problem)
	_save_plan(path, PlanImage.draw(layout, Kit.load_file(), check))
	world.free()
	return not check.errors.is_empty()


func _save_plan(path: String, plan: Image) -> void:
	DirAccess.make_dir_recursive_absolute(PLANS)
	var out: String = PLANS.path_join("plan_%s.png" % path.get_file().get_basename())
	if plan.save_png(out) == OK:
		print("plan: ", ProjectSettings.globalize_path(out))
	else:
		print("WARN could not save the plan to ", out)
