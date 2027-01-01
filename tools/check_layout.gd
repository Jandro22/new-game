extends SceneTree
## Measures layouts without graphics. Exits 1 if any is broken.
## godot --headless --path . -s res://tools/check_layout.gd [-- res://assets/layouts/x.layout]
## A .blueprint is compiled to the .layout beside it first.

const FOLDER: String = "res://assets/layouts"
## Plan images go here; Git and the editor ignore it.
const PLANS: String = "res://.screenshots"


func _initialize() -> void:
	var paths: PackedStringArray = OS.get_cmdline_user_args()
	if paths.is_empty():
		# Campaign settlements are open country, not held to these rules: test_settlement.gd covers them.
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
	if path.get_extension() == "blueprint":
		path = _compile(path)
		if path.is_empty():
			return true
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
	var kit := Kit.load_file()
	_save_plan(path, PlanImage.draw(layout, kit, check))
	if (
		path.ends_with(".layout")
		and layout.placements.any(func(p: Layout.Placement) -> bool: return p.module == "floor")
	):
		_save_plan(
			path.get_basename() + "_ground.layout",
			PlanImage.draw(layout, kit, check, PlanImage.Layer.GROUND_ONLY)
		)
		_save_plan(
			path.get_basename() + "_upper.layout",
			PlanImage.draw(layout, kit, check, PlanImage.Layer.UPPER)
		)
	world.free()
	return not check.errors.is_empty()


## Writes the layout a blueprint describes and returns its path, or nothing if it is broken.
func _compile(path: String) -> String:
	var source: String = FileAccess.get_file_as_string(path)
	var text: String = ""
	var errs: Array[String] = []
	if SpaceBlueprint.is_space_blueprint(source):
		var sbp: SpaceBlueprint = SpaceBlueprint.new()
		text = sbp.compile(source)
		errs = sbp.errors
		for warn: String in sbp.warnings:
			print("WARN compile: ", warn)
		if errs.is_empty():
			var msg: String = (
				"compiled space-first %s: %d bldgs, %d roads, %d plazas, "
				+ "%d bridges (min %.0f m), %d upper, %d ramps, rej=%d, clip=%d"
			)
			print(
				(
					msg
					% [
						sbp.stats["base"],
						sbp.stats["buildings"],
						sbp.stats["roads"],
						sbp.stats["plazas"],
						sbp.stats["bridges"],
						sbp.stats["bridge_min_width"],
						sbp.stats["upper_slabs"],
						sbp.stats["ramps"],
						sbp.stats["rejected_void_walls"],
						sbp.stats["upper_clipped"],
					]
				)
			)
	else:
		var blueprint: Blueprint = Blueprint.new()
		text = blueprint.compile(source)
		errs = blueprint.errors
	for problem: String in errs:
		print("ERROR ", problem)
	if not errs.is_empty():
		return ""
	var out: String = path.get_basename() + ".layout"
	var file: FileAccess = FileAccess.open(out, FileAccess.WRITE)
	file.store_string("# Compiled from %s. Edit that instead.\n%s" % [path.get_file(), text])
	file.close()
	return out


func _save_plan(path: String, plan: Image) -> void:
	DirAccess.make_dir_recursive_absolute(PLANS)
	var out: String = PLANS.path_join("plan_%s.png" % path.get_file().get_basename())
	if plan.save_png(out) == OK:
		print("plan: ", ProjectSettings.globalize_path(out))
	else:
		print("WARN could not save the plan to ", out)
