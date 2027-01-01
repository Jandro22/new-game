extends SceneTree
## Repairs space blueprints until the layout checker passes them. The checker measures, BaseSolver
## computes the repair for everything it found at once, and the best result is kept.
## godot --headless --path . -s res://tools/solve_blueprint.gd -- res://x.blueprint
## Add a number to solve that many shuffled copies instead, and report how many pass. A second
## number is the first copy's seed, so a batch can be split over several processes.

## Floor the navmesh keeps clear around a solid thing.
const BODY: float = 1.05
## Solved copies are written here, which Git ignores.
const COPIES: String = "res://.screenshots/copy_%d.blueprint"
const SHAPE_ROUNDS: int = 4
const SAMPLE: int = 2500
const GLOBAL_ROUNDS: int = 2
const DRESS_ROUNDS: int = 9
## One file per process, so several can run side by side.
var _scratch: String = "user://solve_%d.layout" % OS.get_process_id()


## One team's ways to one objective.
class Trip:
	extends RefCounted
	var objective: String
	var team: int
	var from: Vector3
	var to: Vector3
	var routes: Array = []

	func crosses(shape: PackedVector2Array, level: int) -> bool:
		return routes.any(meets.bind(shape, level))

	static func meets(route: PackedVector3Array, shape: PackedVector2Array, level: int) -> bool:
		for point: Vector3 in route:
			var flat: Vector2 = Vector2(point.x, point.z)
			if int(point.y > 1.5) == level and Geometry2D.is_point_in_polygon(flat, shape):
				return true
		return false


## What the checker made of one candidate.
class Score:
	extends RefCounted
	var faults: float = INF
	var errors: Array[String] = ["did not compile"]
	var check: LayoutCheck
	var data: Dictionary
	var trips: Array[Trip] = []

	## Faults that only moving the large shapes can mend.
	func shape_faults() -> float:
		if check == null:
			return INF
		return 1000.0 * check.missing_routes + check.long_lines.size() * 0.1


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.is_empty():
		print("usage: -- res://path.blueprint [copies]")
		quit(1)
		return
	var problems: Array[String] = []
	var data: Dictionary = SpaceYaml.parse(FileAccess.get_file_as_string(args[0]), problems)
	if args.size() > 1:
		_solve_batch(data, args[1].to_int(), args[2].to_int() if args.size() > 2 else 1)
		return
	var best: Score = await _solve(data, true)
	if best.check != null:
		var file: FileAccess = FileAccess.open(args[0], FileAccess.WRITE)
		file.store_string(_dump(best.data))
		file.close()
	for problem: String in best.errors:
		print("ERROR ", problem)
	quit(0 if best.errors.is_empty() else 1)


func _solve_batch(data: Dictionary, copies: int, first: int) -> void:
	var passed: int = 0
	for i: int in copies:
		var started: int = Time.get_ticks_msec()
		var best: Score = await _solve(_shuffle(data, first + i), copies == 1)
		passed += int(best.errors.is_empty())
		if best.check != null:
			var file: FileAccess = FileAccess.open(COPIES % (first + i), FileAccess.WRITE)
			file.store_string(_dump(best.data))
			file.close()
		var seconds: float = (Time.get_ticks_msec() - started) / 1000.0
		var interest: float = best.check.interest.score if best.check else 0.0
		print("copy %d: %.0f s, interest %.0f, %s" % [first + i, seconds, interest, best.errors])
	print("%d of %d pass" % [passed, copies])
	quit()


## Moves, turns and resizes every building, mirrors half the copies and redraws the boundary.
static func _shuffle(data: Dictionary, copy: int) -> Dictionary:
	var made: Dictionary = data.duplicate(true)
	made.erase("containers")
	made.erase("islands")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = copy
	made["boundary"] = (
		"polygon_concave(radius=%dm, sides=16, seed=%d, pinch=%.2f, waist=0.98)"
		% [rng.randi_range(76, 82), copy, rng.randf_range(0.74, 0.9)]
	)
	for building: Dictionary in made["buildings"]:
		var hub: bool = int(building.get("floors", 1)) > 1
		var reach: float = 4.0 if hub else 10.0
		var at: Vector2 = SpaceYaml.to_vec2(building["pos"])
		at += Vector2(rng.randf_range(-reach, reach), rng.randf_range(-reach, reach))
		building["pos"] = [at.x, at.y]
		if not hub:
			building["angle"] = float(building.get("angle", 0.0)) + rng.randf_range(-20.0, 20.0)
			var size: Vector2 = SpaceYaml.to_vec2(building["size"])
			building["size"] = [
				roundf(size.x * rng.randf_range(0.8, 1.25)),
				roundf(size.y * rng.randf_range(0.8, 1.25))
			]
	return made


## First settles the large shapes until every route exists, then freezes them and only dresses them:
## containers for lines, islands for bare stretches.
func _solve(data: Dictionary, talk: bool) -> Score:
	var best: Score = Score.new()
	var detours: Dictionary = {}
	var pinches: Array[Vector2] = []
	data = data.duplicate(true)
	data.erase("containers")
	data.erase("islands")
	data.erase("routes")
	var boundary: Variant = data["boundary"]
	var clip: float = float(data.get("north_clip", 0.0))
	for turn: int in SHAPE_ROUNDS:
		data = data.duplicate(true)
		data["boundary"] = boundary
		data["north_clip"] = clip
		var left: float = BaseSolver.relax(data, detours, pinches)
		BaseSolver.fit_boundary(data)
		var score: Score = await _evaluate(data)
		if talk:
			_report("shapes %d (%.1f m unsettled)" % [turn + 1, left], score)
		if best.check == null or score.shape_faults() < best.shape_faults():
			best = score
		if score.check == null or score.check.missing_routes == 0:
			break
		detours = score.check.detours
		pinches.append_array(score.check.pinches)
		if turn > 0 and not score.check.pinches.is_empty():
			var gone: String = BaseSolver.clear_pinch(data, score.check.pinches[0])
			if talk and not gone.is_empty():
				print("removed %s, which squeezed a route" % gone)
	if best.check != null and not best.errors.is_empty():
		best = await _dress(best, talk)
	return best


## The first rounds start again from the bare shapes with every bad line seen so far, so that the
## fewest blocks cut them all at once. The last rounds patch the best of those.
func _dress(shapes: Score, talk: bool) -> Score:
	var best: Score = shapes
	var latest: Score = shapes
	var proven: Array[Array] = []
	for trip: Trip in shapes.trips:
		proven.append(trip.routes)
	var lines: Array[PackedVector3Array] = []
	var data: Dictionary = shapes.data
	for turn: int in DRESS_ROUNDS:
		# A spread sample stands for the crowd. What it misses comes back next round.
		var crowd: int = latest.check.long_lines.size()
		for i: int in range(0, crowd, maxi(floori(float(crowd) / SAMPLE), 1)):
			lines.append(latest.check.long_lines[i])
		var base: Score = shapes
		if turn < GLOBAL_ROUNDS:
			shapes.check.grid.reopen_all()
			for i: int in proven.size():
				shapes.trips[i].routes = proven[i]
			data = data.duplicate(true)
			data.erase("containers")
		else:
			# Few lines are left, so the best result only needs patching.
			base = best
			lines = best.check.long_lines.duplicate()
			data = best.data.duplicate(true)
		var allowed: Callable = _keeps_routes.bind(base)
		if turn < GLOBAL_ROUNDS:
			data["islands"] = BaseSolver.keep_islands(data, allowed)
		var uncut: int = BaseSolver.cut_lines(
			data,
			lines,
			base.check.routes[0] + base.check.routes[1],
			base.check.grid.cells(2.8, 3.3),
			allowed,
			BaseSolver.WALK_GAP if turn < GLOBAL_ROUNDS else 0.0
		)
		BaseSolver.fill_gaps(
			data, latest.check.bare if base == shapes else best.check.bare, allowed
		)
		if data == best.data:
			break
		data["routes"] = _draw_routes(base)
		latest = await _evaluate(data)
		if talk:
			var containers: int = (data["containers"] as Array).size()
			_report("dress %d (%d containers, %d uncut)" % [turn + 1, containers, uncut], latest)
		if latest.faults < best.faults:
			best = latest
		if latest.check == null or latest.errors.is_empty():
			break
	return best


static func _meets_path(path: PackedVector3Array, shape: PackedVector2Array) -> bool:
	for i: int in range(1, path.size()):
		var from: Vector2 = Vector2(path[i - 1].x, path[i - 1].z)
		var to: Vector2 = Vector2(path[i].x, path[i].z)
		for step: int in ceili(from.distance_to(to)) + 1:
			if Geometry2D.is_point_in_polygon(from.move_toward(to, step), shape):
				return true
	return false


## Leads each route that a shape blocks round it, leaving the others where they are.
static func _bend(grid: RouteGrid, trip: Trip, shape: PackedVector2Array, level: int) -> Array:
	var bent: Array = trip.routes.duplicate()
	for k: int in bent.size():
		if not Trip.meets(bent[k], shape, level):
			continue
		var others: Array = bent.duplicate()
		others.remove_at(k)
		bent[k] = grid.beside(trip.from, trip.to, others)
		if (bent[k] as PackedVector3Array).is_empty():
			return []
	return bent


## The routes known to exist, for the checker to verify instead of search for.
static func _draw_routes(score: Score) -> Array:
	var drawn: Array = []
	for trip: Trip in score.trips:
		if trip.routes.size() < RouteGrid.ROUTES_WANTED:
			continue
		for route: PackedVector3Array in trip.routes:
			var turns: Array = Array(RouteGrid.turns_of(route))
			drawn.append({"to": trip.objective, "team": Layout.TEAMS[trip.team], "turns": turns})
	return drawn


## Tries a container on the walking grid. It stays there if every objective keeps its routes.
func _keeps_routes(site: BaseSolver.Site, score: Score) -> bool:
	var grid: RouteGrid = score.check.grid
	var shape: PackedVector2Array = site.shape(BODY)
	# The raised way between the objectives is not one of the three routes, but it must survive.
	if site.level == 1 and _meets_path(score.check.transfer, shape):
		return false
	var taken: PackedInt64Array = grid.close(shape, site.level * BaseSolver.DECK)
	var changed: Dictionary[int, Array] = {}
	for i: int in score.trips.size():
		var trip: Trip = score.trips[i]
		if not trip.crosses(shape, site.level):
			continue
		var found: Array = _bend(grid, trip, shape, site.level)
		if found.size() < trip.routes.size():
			found = grid.routes(trip.from, trip.to, LayoutCheck.MAX_COVER_GAP)
		if found.size() < trip.routes.size():
			grid.reopen(taken)
			return false
		changed[i] = found
	for i: int in changed:
		score.trips[i].routes = changed[i]
	return true


func _report(title: String, score: Score) -> void:
	var found: int = score.check.long_lines.size() if score.check else -1
	var lanes: int = score.check.lanes.size() if score.check else -1
	print("%s: %d long lines in %d lanes, %s" % [title, found, lanes, score.errors])


func _evaluate(data: Dictionary) -> Score:
	var score: Score = Score.new()
	score.data = data
	var blueprint: SpaceBlueprint = SpaceBlueprint.new()
	var text: String = blueprint.compile(_dump(data))
	if not blueprint.errors.is_empty():
		score.errors = blueprint.errors
		return score
	var file: FileAccess = FileAccess.open(_scratch, FileAccess.WRITE)
	file.store_string(text)
	file.close()
	var world: Skirmish = Skirmish.new()
	world.layout_path = _scratch
	root.add_child(world)
	for i: int in 120:
		await physics_frame
		if world.cover_checked:
			break
	if world.cover_checked:
		world.set_physics_process(false)
		var layout: Layout = Layout.load_file(_scratch, Kit.load_file())
		score.check = LayoutCheck.run(world, layout)
		for objective: Layout.Objective in layout.objectives:
			for team: int in Layout.TEAMS.size():
				var trip: Trip = Trip.new()
				trip.objective = objective.name
				trip.team = team
				trip.from = layout.spawns[team]
				trip.to = objective.at
				trip.routes = score.check.found.get("%s %d" % [objective.name, team], [])
				score.trips.append(trip)
		score.errors = score.check.errors
		score.faults = 1000.0 * score.errors.size() + score.check.long_lines.size()
		score.faults += 10.0 * score.check.warnings.size() - score.check.interest.score
	else:
		score.errors = ["blue's spawn cannot walk to red's"]
	world.free()
	await physics_frame
	return score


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
