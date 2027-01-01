class_name Layout
extends RefCounted
## An area written as text: one module per line. See docs/base-design.md for the format.

const CELL: float = 4.0
const STOREY: float = 3.0
## Positions must be a multiple of this many cells (1 m).
const SNAP: float = 0.25
const TEAMS: Array[String] = ["blue", "red"]

var ground: Vector2 = Vector2.ZERO
## Indexed by team.
var spawns: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var placements: Array[Placement] = []
var objectives: Array[Objective] = []
## The defending team of a real base, or -1 for a test field.
var defender: int = -1
## One message for each line that could not be read.
var errors: Array[String] = []


class Placement:
	extends RefCounted
	var module: String
	var at: Vector3
	var turn: int = 0


## A place to be fought over.
class Objective:
	extends RefCounted
	var name: String
	var at: Vector3


static func load_file(path: String, kit: Kit) -> Layout:
	return parse(FileAccess.get_file_as_string(path), kit)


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
	match words[0]:
		"ground":
			return _read_ground(words)
		"spawn":
			return _read_spawn(words, spawned)
		"objective":
			return _read_objective(words)
		"defender":
			defender = TEAMS.find(words[1]) if words.size() == 2 else -1
			return "" if defender >= 0 else "defender takes blue or red"
		_:
			return _read_module(words, kit)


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


func _read_module(words: PackedStringArray, kit: Kit) -> String:
	var problem: String = _check_module(words, kit)
	if not problem.is_empty():
		return problem
	var placement: Placement = Placement.new()
	placement.module = words[0]
	placement.at = _position(words, 1)
	placement.turn = posmod(words[4].to_int(), 4) if words.size() == 5 else 0
	placements.append(placement)
	return ""


static func _check_module(words: PackedStringArray, kit: Kit) -> String:
	if not kit.has(words[0]):
		return "unknown module '%s'" % words[0]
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
