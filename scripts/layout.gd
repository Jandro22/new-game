class_name Layout
extends RefCounted
## An area written as text: one module per line. See docs/base-design.md for the format.

const CELL: float = 4.0
const STOREY: float = 3.0
## Positions must be a multiple of this many cells (1 m).
const SNAP: float = 0.25
const TEAMS: Array[String] = ["blue", "red"]

var boundary := PackedVector2Array()
var boundary_gaps: Dictionary[int, float] = {}
var ground: Vector2 = Vector2.ZERO
## Indexed by team.
var spawns: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var placements: Array[Placement] = []
## Strips of road to be drawn, as pairs of ends.
var roads: Array[PackedVector3Array] = []
var tracks: Array[PackedVector3Array] = []
var runways: Array[PackedVector3Array] = []
## Places for aircraft to stand.
var stands: Array[Stand] = []
var objectives: Array[Objective] = []
## The defending team of a real base, or -1 for a test field.
var defender: int = -1
## One message for each line that could not be read.
var errors: Array[String] = []
## Routes drawn in advance, by "objective team": the cells where each turns, in metres.
var routes: Dictionary[String, Array] = {}


func translate(offset: Vector3) -> void:
	for i: int in spawns.size():
		spawns[i] += offset
	for placement: Placement in placements:
		placement.at += offset
	for objective: Objective in objectives:
		objective.at += offset
	for road: int in roads.size():
		for end: int in roads[road].size():
			roads[road][end] += offset
	for track: int in tracks.size():
		for end: int in tracks[track].size():
			tracks[track][end] += offset
	for runway: int in runways.size():
		for end: int in runways[runway].size():
			runways[runway][end] += offset
	for stand: Stand in stands:
		stand.at += offset


## Turns the whole area about its middle, in quarters anticlockwise.
func rotate_quarters(quarters: int) -> void:
	var turn := Basis(Vector3.UP, quarters * PI * 0.5)
	for i: int in spawns.size():
		spawns[i] = (turn * spawns[i]).snapped(Vector3.ONE * 0.01)
	for placement: Placement in placements:
		placement.at = (turn * placement.at).snapped(Vector3.ONE * 0.01)
		placement.turn = posmod(placement.turn + quarters, 4)
		placement.yaw += quarters * PI * 0.5
	for objective: Objective in objectives:
		objective.at = (turn * objective.at).snapped(Vector3.ONE * 0.01)
	for road: int in roads.size():
		for end: int in roads[road].size():
			roads[road][end] = turn * roads[road][end]
	for track: int in tracks.size():
		for end: int in tracks[track].size():
			tracks[track][end] = turn * tracks[track][end]
	for runway: int in runways.size():
		for end: int in runways[runway].size():
			runways[runway][end] = turn * runways[runway][end]
	for stand: Stand in stands:
		stand.at = (turn * stand.at).snapped(Vector3.ONE * 0.01)
		stand.yaw += quarters * PI * 0.5


class Stand:
	extends RefCounted
	var at: Vector3
	var yaw: float = 0.0
	## "big", "small" or "pad".
	var size: String


class Placement:
	extends RefCounted
	var module: String
	var at: Vector3
	var turn: int = 0
	var span := 0.0
	var depth := 0.0
	var yaw := 0.0

	func pieces(kit: Kit) -> Array[Kit.Piece]:
		var result := kit.pieces(module, at, turn)
		if depth > 0 and result.size() > 1:
			# A plate of several boxes turns as one and keeps its own size.
			for p: Kit.Piece in result:
				p.at = at + Basis(Vector3.UP, yaw) * (p.at - at)
				p.yaw = yaw
				p.segment = true
		elif span > 0:
			var p: Kit.Piece = result[0]
			p.size.x = span
			if depth > 0:
				p.size.z = depth
			p.yaw = yaw
			p.segment = true
			if p.ramp:
				p.at = at + Basis(Vector3.UP, yaw) * Vector3(0.0, 0.0, p.size.z * 0.5)
		return result


## A place to be fought over.
class Objective:
	extends RefCounted
	var name: String
	var at: Vector3


static func load_file(path: String, kit: Kit) -> Layout:
	var source: String = FileAccess.get_file_as_string(path)
	if source.begins_with("depot_shell "):
		var names: PackedStringArray = source.strip_edges().split(" ", false)
		var shell: Layout = load_file("res://assets/layouts/drafts/depot.layout", kit)
		if names.size() != 3 or shell.objectives.size() != 2:
			shell.errors.append("depot_shell requires two objective names")
		else:
			for index: int in 2:
				var previous: String = shell.objectives[index].name.to_lower()
				var renamed: String = names[index + 1].to_lower()
				shell.objectives[index].name = renamed
				for team: int in 2:
					var key: String = "%s %d" % [previous, team]
					if shell.routes.has(key):
						shell.routes["%s %d" % [renamed, team]] = shell.routes[key]
						shell.routes.erase(key)
		return shell
	if source.is_empty() and FileAccess.file_exists(path.get_basename() + ".blueprint"):
		var blueprint: String = FileAccess.get_file_as_string(path.get_basename() + ".blueprint")
		if SpaceBlueprint.is_space_blueprint(blueprint):
			source = SpaceBlueprint.new().compile(blueprint)
	return parse(source, kit)


static func parse(text: String, kit: Kit) -> Layout:
	var layout: Layout = Layout.new()
	var spawned: Dictionary[int, bool] = {}
	var number: int = 0
	for line: String in text.split("\n"):
		number += 1
		var words: PackedStringArray = line.get_slice("#", 0).strip_edges().split(" ", false)
		if words.is_empty():
			continue
		var problem: String = layout._read(words, kit, spawned)
		if not problem.is_empty():
			layout.errors.append("line %d: %s" % [number, problem])
	if layout.ground == Vector2.ZERO:
		layout.errors.append("no ground line")
	if spawned.size() < TEAMS.size():
		layout.errors.append("a spawn is needed for each team")
	return layout


## Takes in one line. Returns what is wrong with it, or nothing.
func _read(words: PackedStringArray, kit: Kit, spawned: Dictionary[int, bool]) -> String:
	var problem: String = ""
	match words[0]:
		"boundary_gap":
			if (
				not boundary.is_empty()
				or words.size() != 3
				or not words[1].is_valid_int()
				or not words[2].is_valid_float()
				or words[1].to_int() < 0
				or words[2].to_float() <= 0.0
			):
				return "boundary_gap takes an edge index and positive width in metres before boundary"
			boundary_gaps[words[1].to_int()] = words[2].to_float()
		"segment", "boundary":
			problem = _segment(words, kit) if words[0] == "segment" else _boundary(words, kit)
		"stand":
			if words.size() != 5:
				return "stand takes a size, x z and a heading"
			var stand := Stand.new()
			stand.size = words[1]
			stand.at = Vector3(words[2].to_float(), 0.0, words[3].to_float()) * CELL
			stand.yaw = deg_to_rad(words[4].to_float())
			stands.append(stand)
		"road", "runway", "track":
			if words.size() != 5:
				return "%s takes x z of each end" % words[0]
			var from := Vector3(words[1].to_float(), 0.0, words[2].to_float()) * CELL
			var to := Vector3(words[3].to_float(), 0.0, words[4].to_float()) * CELL
			var strip := PackedVector3Array([from, to])
			if words[0] == "road":
				roads.append(strip)
			elif words[0] == "track":
				tracks.append(strip)
			else:
				runways.append(strip)
		"plate":
			problem = _plate(words, kit)
		"ground":
			problem = _read_ground(words)
		"spawn":
			problem = _read_spawn(words, spawned)
		"route":
			problem = _read_route(words)
		"objective":
			problem = _read_objective(words)
		"defender":
			defender = TEAMS.find(words[1]) if words.size() == 2 else -1
			problem = "" if defender >= 0 else "defender takes blue or red"
		_:
			problem = _read_module(words, kit)
	return problem


func _read_ground(words: PackedStringArray) -> String:
	if words.size() != 3:
		return "ground takes a width and a depth"
	ground = Vector2(words[1].to_float(), words[2].to_float()) * CELL
	return ""


func _read_spawn(words: PackedStringArray, spawned: Dictionary[int, bool]) -> String:
	var team: int = TEAMS.find(words[1]) if words.size() == 5 else -1
	if team < 0:
		return "spawn takes blue or red, then x level z"
	spawns[team] = _position(words, 2)
	spawned[team] = true
	return ""


func _read_objective(words: PackedStringArray) -> String:
	if words.size() != 5:
		return "objective takes a name, then x level z"
	var objective: Objective = Objective.new()
	objective.name = words[1]
	objective.at = _position(words, 2)
	objectives.append(objective)
	return ""


## route <objective> <team> <x z at every turn>
func _read_route(words: PackedStringArray) -> String:
	if words.size() < 5 or words.size() % 2 == 0 or words[2] not in TEAMS:
		return "route takes an objective, a team and x z pairs"
	var turns: PackedInt32Array = PackedInt32Array()
	for i: int in range(3, words.size()):
		if not words[i].is_valid_int():
			return "invalid route value '%s'" % words[i]
		turns.append(words[i].to_int())
	var key: String = "%s %d" % [words[1], TEAMS.find(words[2])]
	if not routes.has(key):
		routes[key] = []
	routes[key].append(turns)
	return ""


func _read_module(words: PackedStringArray, kit: Kit) -> String:
	var problem: String = _check_module(words, kit)
	if not problem.is_empty():
		return problem
	var count: Vector2i = Vector2i.ONE
	if words[words.size() - 1].begins_with("*"):
		count = _repeat(words[words.size() - 1])
		words = words.slice(0, words.size() - 1)
	var turn: int = posmod(words[4].to_int(), 4) if words.size() == 5 else 0
	for x: int in count.x:
		for z: int in count.y:
			var placement: Placement = Placement.new()
			placement.module = words[0]
			placement.at = _position(words, 1) + Vector3(x, 0, z) * CELL
			placement.turn = turn
			placements.append(placement)
	return ""


## Reads `*across` or `*acrossxdown`: copies one cell apart toward +X and +Z. Zero means unreadable.
static func _repeat(word: String) -> Vector2i:
	var parts: PackedStringArray = word.trim_prefix("*").split("x")
	var across: int = parts[0].to_int() if parts[0].is_valid_int() else 0
	var down: int = 1
	if parts.size() > 1:
		down = parts[1].to_int() if parts.size() == 2 and parts[1].is_valid_int() else 0
	return Vector2i(across, down) if across > 0 and down > 0 else Vector2i.ZERO


static func _check_module(words: PackedStringArray, kit: Kit) -> String:
	if not kit.has(words[0]):
		return "unknown module '%s'" % words[0]
	if words[words.size() - 1].begins_with("*"):
		if _repeat(words[words.size() - 1]) == Vector2i.ZERO:
			return "'%s' is not a repeat" % words[words.size() - 1]
		words = words.slice(0, words.size() - 1)
	if words.size() < 4 or words.size() > 5:
		return "%s takes x level z and an optional turn" % words[0]
	for i: int in range(1, words.size()):
		if not words[i].is_valid_float():
			return "'%s' is not a number" % words[i]
	for i: int in [1, 3]:
		var cells: float = words[i].to_float()
		if not is_equal_approx(snappedf(cells, SNAP), cells):
			return "%s is off the grid" % words[i]
	return ""


static func _position(words: PackedStringArray, first: int) -> Vector3:
	return Vector3(
		words[first].to_float() * CELL,
		words[first + 1].to_float() * STOREY,
		words[first + 2].to_float() * CELL
	)


static func segment_error(words: PackedStringArray) -> String:
	if (
		words.size() not in [6, 7]
		or words[1] not in ["wall", "screen", "low_wall", "timber", "berm"]
	):
		return "segment takes kind x1 z1 x2 z2 [level]"
	for i: int in range(2, words.size()):
		if not words[i].is_valid_float() or not is_finite(words[i].to_float()):
			return "invalid segment coordinate"
	if (
		Vector2(float(words[2]), float(words[3])).distance_to(
			Vector2(float(words[4]), float(words[5]))
		)
		< 0.125
	):
		return "segment shorter than 0.5 m"
	return ""


func _segment(words: PackedStringArray, kit: Kit) -> String:
	var problem := segment_error(words)
	if problem != "":
		return problem
	if not kit.has(words[1]):
		return "missing segment module"
	var a := Vector2(float(words[2]), float(words[3])) * CELL
	var b := Vector2(float(words[4]), float(words[5])) * CELL
	var level := float(words[6]) if words.size() == 7 else 0.0
	var mid := (a + b) * 0.5
	var piece := Placement.new()
	piece.module = words[1]
	piece.at = Vector3(mid.x, level * STOREY, mid.y)
	piece.span = a.distance_to(b)
	piece.yaw = -(b - a).angle()
	placements.append(piece)
	return ""


func _plate(words: PackedStringArray, kit: Kit) -> String:
	if words.size() != 8:
		return "plate takes module x level z w d yaw_deg"
	if not kit.has(words[1]):
		return "unknown module '%s'" % words[1]
	for i: int in range(2, 8):
		if not words[i].is_valid_float() or not is_finite(words[i].to_float()):
			return "invalid plate value '%s'" % words[i]
	var w: float = words[5].to_float() * CELL
	var d: float = words[6].to_float() * CELL
	if w <= 0.1 or d <= 0.1:
		return "plate dimensions must be positive"
	var piece := Placement.new()
	piece.module = words[1]
	piece.at = _position(words, 2)
	piece.span = w
	piece.depth = d
	piece.yaw = deg_to_rad(words[7].to_float())
	placements.append(piece)
	return ""


func _boundary(words: PackedStringArray, kit: Kit) -> String:
	if not boundary.is_empty() or words.size() < 7 or words.size() % 2 == 0:
		return "one boundary of at least three vertices required"
	for i: int in range(1, words.size(), 2):
		var j := i + 2 if i + 2 < words.size() else 1
		var edge: int = (i - 1) >> 1
		var original: PackedStringArray = [
			"segment", "berm", words[i], words[i + 1], words[j], words[j + 1]
		]
		var problem: String = segment_error(original)
		if not problem.is_empty():
			return problem
		var from: Vector2 = Vector2(words[i].to_float(), words[i + 1].to_float())
		var to: Vector2 = Vector2(words[j].to_float(), words[j + 1].to_float())
		problem = _boundary_edge(from, to, boundary_gaps.get(edge, 0.0) / CELL, kit)
		if not problem.is_empty():
			return problem
		boundary.append(Vector2(float(words[i]), float(words[i + 1])) * CELL)
	for edge: int in boundary_gaps:
		if edge >= boundary.size():
			return "boundary gap refers to a missing edge"
	if Geometry2D.triangulate_polygon(boundary).is_empty():
		return "invalid boundary"
	return ""


func _boundary_edge(from: Vector2, to: Vector2, width: float, kit: Kit) -> String:
	if width > 0.0 and width >= from.distance_to(to) - 0.25:
		return "boundary gap leaves too little berm"
	var spans: Array[Vector2] = [from, to]
	if width > 0.0:
		var middle: Vector2 = (from + to) * 0.5
		var half: Vector2 = (to - from).normalized() * width * 0.5
		spans = [from, middle - half, middle + half, to]
	for i: int in range(0, spans.size(), 2):
		var a: Vector2 = spans[i]
		var b: Vector2 = spans[i + 1]
		var problem: String = _segment(
			PackedStringArray(["segment", "berm", str(a.x), str(a.y), str(b.x), str(b.y)]), kit
		)
		if not problem.is_empty():
			return problem
	return ""
