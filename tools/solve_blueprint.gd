extends SceneTree
## Repairs a space blueprint until the layout checker passes it. Every candidate is scored by the
## checker itself, so the two cannot disagree. Writes the best one back over the input.
## godot --headless --path . -s res://tools/solve_blueprint.gd -- res://x.blueprint [tries] [seed]

const TRIES: int = 40
const SCRATCH: String = "user://solve.layout"

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


## What the checker made of one candidate.
class Score:
	extends RefCounted
	var energy: float = INF
	var errors: Array[String] = []
	var check: LayoutCheck


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		print("usage: -- res://path.blueprint [tries]")
		quit(1)
		return
	_rng.seed = args[2].to_int() if args.size() > 2 else 42
	_solve(args[0], args[1].to_int() if args.size() > 1 else TRIES)


func _solve(path: String, tries: int) -> void:
	var started: int = Time.get_ticks_msec()
	var errors: Array[String] = []
	var data: Dictionary = SpaceYaml.parse(FileAccess.get_file_as_string(path), errors)
	var best: Score = await _evaluate(data)
	print("start: %d errors, energy %.0f" % [best.errors.size(), best.energy])
	var used: int = 0
	while used < tries and best.check != null and not best.errors.is_empty():
		used += 1
		var candidate: Dictionary = data.duplicate(true)
		var move: String = _repair(candidate, best.check, used)
		var score: Score = await _evaluate(candidate)
		if score.energy < best.energy:
			data = candidate
			best = score
			print(
				"%2d %s: %d errors, energy %.0f" % [used, move, score.errors.size(), score.energy]
			)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(_dump(data))
	file.close()
	var seconds: float = (Time.get_ticks_msec() - started) / 1000.0
	print("%d tries in %.0f s, %d errors left" % [used, seconds, best.errors.size()])
	for problem: String in best.errors:
		print("ERROR ", problem)
	quit(0 if best.errors.is_empty() else 1)


func _evaluate(data: Dictionary) -> Score:
	var score: Score = Score.new()
	var blueprint: SpaceBlueprint = SpaceBlueprint.new()
	var text: String = blueprint.compile(_dump(data))
	if not blueprint.errors.is_empty():
		return score
	var file: FileAccess = FileAccess.open(SCRATCH, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	var layout: Layout = Layout.load_file(SCRATCH, Kit.load_file())
	var world: Skirmish = Skirmish.new()
	world.layout_path = SCRATCH
	root.add_child(world)
	for i: int in 120:
		await physics_frame
		if world.cover_checked:
			break
	if world.cover_checked:
		world.set_physics_process(false)
		score.check = LayoutCheck.run(world, layout)
		score.errors = score.check.errors
		score.energy = _energy(score.check, blueprint, data)
	world.free()
	await physics_frame
	return score


## Errors dominate; how far each is from passing gives the search a slope to follow.
static func _energy(check: LayoutCheck, blueprint: SpaceBlueprint, data: Dictionary) -> float:
	var excess: float = maxf(_sight_length(check) - LayoutCheck.MAX_SIGHTLINE, 0.0)
	excess += maxf(check.worst_gap.length - LayoutCheck.BROKEN_COVER_GAP, 0.0) * 4.0
	var exposed: int = check.exposed[0].size() + check.exposed[1].size()
	# Every added piece has to earn its place.
	var added: int = (data.get("curtains", []) as Array).size()
	added += (data.get("islands", []) as Array).size()
	return (
		1000.0 * check.errors.size()
		+ 200.0 * check.missing_routes
		+ 10.0 * excess
		+ exposed
		+ 20.0 * blueprint.warnings.size()
		+ 15.0 * added
		- check.interest.score
	)


static func _sight_length(check: LayoutCheck) -> float:
	if check.sightline.size() < 2:
		return 0.0
	return check.sightline[0].distance_to(check.sightline[1])


## Changes the candidate to attack one fault, and says how.
func _repair(data: Dictionary, check: LayoutCheck, turn: int) -> String:
	var long_ray: bool = _sight_length(check) > LayoutCheck.MAX_SIGHTLINE
	var bare: bool = check.worst_gap.length > LayoutCheck.BROKEN_COVER_GAP
	# Take the faults in turns so that one stubborn fault cannot use every try.
	match turn % 3:
		0:
			if bare:
				return _patch_gap(data, check.worst_gap)
		1:
			if long_ray:
				return _clip_ray(data, check.sightline)
	return _move_building(data)


## A cover island beside the middle of the barest stretch, clear of its centre line.
func _patch_gap(data: Dictionary, gap: RouteGrid.Gap) -> String:
	var heading: Vector2 = Vector2(gap.along.x, gap.along.z).normalized()
	var side: float = 2.0 if _rng.randf() < 0.5 else -2.0
	var at: Vector2 = Vector2(gap.at.x, gap.at.z) + heading.orthogonal() * side
	var islands: Array = data.get("islands", [])
	islands.append([snappedf(at.x, 0.5), snappedf(at.y, 0.5), roundf(rad_to_deg(heading.angle()))])
	data["islands"] = islands
	return "cover at (%.0f, %.0f)" % [at.x, at.y]


## A wall across the longest line of sight, somewhere near its middle.
func _clip_ray(data: Dictionary, ray: Array[Vector3]) -> String:
	var from: Vector2 = Vector2(ray[0].x, ray[0].z)
	var to: Vector2 = Vector2(ray[1].x, ray[1].z)
	# A line from a deck passes over a wall halfway, so wall it near its lower end.
	var along: float = _rng.randf_range(0.3, 0.7)
	if absf(ray[0].y - ray[1].y) > 1.0:
		along = _rng.randf_range(0.75, 0.92)
		if ray[0].y < ray[1].y:
			along = 1.0 - along
	var middle: Vector2 = from.lerp(to, along)
	var across: Vector2 = (to - from).normalized().orthogonal() * 4.0
	var curtains: Array = data.get("curtains", [])
	var a: Vector2 = (middle - across).snappedf(0.5)
	var b: Vector2 = (middle + across).snappedf(0.5)
	curtains.append({"from": [a.x, a.y], "to": [b.x, b.y], "kind": "wall"})
	data["curtains"] = curtains
	return "wall at (%.0f, %.0f)" % [middle.x, middle.y]


func _move_building(data: Dictionary) -> String:
	var buildings: Array = data["buildings"]
	var building: Dictionary = buildings[_rng.randi_range(0, buildings.size() - 1)]
	var pos: Array = building["pos"]
	var axis: int = _rng.randi_range(0, 1)
	var step: float = 4.0 if _rng.randf() < 0.5 else -4.0
	pos[axis] = float(pos[axis]) + step
	return "move %s" % building.get("id", "building")


## Writes the blueprint back in the form SpaceYaml reads: one list item to a line.
static func _dump(data: Dictionary) -> String:
	var out: PackedStringArray = PackedStringArray(["# Space-first blueprint. Units are metres."])
	# The compiler recognises the format by `base` coming first.
	out.append("base: %s" % _inline(data.get("base", "unnamed")))
	for key: String in data:
		if key == "base":
			continue
		var value: Variant = data[key]
		if value is Array and not (value as Array).is_empty():
			out.append("%s:" % key)
			for item: Variant in value as Array:
				out.append("  - %s" % _inline(item))
		elif value is Dictionary:
			out.append("%s:" % key)
			for inner: String in value as Dictionary:
				out.append("  %s: %s" % [inner, _inline((value as Dictionary)[inner])])
		else:
			out.append("%s: %s" % [key, _inline(value)])
	return "\n".join(out) + "\n"


static func _inline(value: Variant) -> String:
	var parts: PackedStringArray = PackedStringArray()
	if value is Dictionary:
		for key: String in value as Dictionary:
			parts.append("%s: %s" % [key, _inline((value as Dictionary)[key])])
		return "{%s}" % ", ".join(parts)
	if value is Array:
		for item: Variant in value as Array:
			parts.append(_inline(item))
		return "[%s]" % ", ".join(parts)
	return str(value)
