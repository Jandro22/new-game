class_name Blueprint
extends RefCounted
## Buildings and roads written one to a line, compiled into layout text. Units are 4 m cells.
## Roads are claimed first. Anything built on one, or on another structure, is an error.
##
##   ground, spawn, objective, defender       copied into the layout as they are
##   segment kind x1 z1 x2 z2 [level]         continuous oriented wall
##   boundary x1 z1 x2 z2 ...                 closed retaining edge
##   road x z w d                             kept clear
##   hall x z w d [openings...]               landmark at least 8 x 6 cells
##   mezzanine / bridge x z w d              upper slabs, ground stays walkable
##   ramp_bank x z w d S                     two-cell run, side names downhill
##   terrace x z w d N S                     half-height podium with full-width ramps
##   parapet / bulkhead x z w d              low / full upper wall
##   machinery / wood / columns x z w d      repeated kit fixtures
##   low_wall / gantry x z w d               low cover / overhead beam
##   building x z w d [openings...]           walls round a rectangle; N0 is a doorway,
##                                            W1:2 a two-cell bay, ~S1:2 two windows
##   screen x z w d                           4 m tall wall for deck sightlines
##   wall x z w d                             one straight wall; w or d must be 0
##   block x z [w d]                          solid 4 m blocks
##   deck x z w d [ramps...]                  1.5 m platform with a ramp on the named sides
##   cover [spacing]                          roadside and objective cover pockets

const UpperFloor = preload("res://scripts/upper_floor.gd")
const STEPS: Array[Vector2i] = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]
const SIDES: String = "NSWE"
const COPIED: Array[String] = ["ground", "spawn", "objective", "defender", "boundary"]
const COVER_SPACING: int = 3

## One message for each line that could not be compiled.
var errors: Array[String] = []

var _upper := UpperFloor.new()
var _out: PackedStringArray = PackedStringArray()
var _roads: Array[Rect2i] = []
## Footprints. Blocks and decks may stand inside a building, but nothing else may overlap.
var _buildings: Array[Rect2i] = []
var _solids: Array[Rect2i] = []
## Cells that cover must stay out of.
var _taken: Dictionary[Vector2i, bool] = {}
var _ground: Rect2i
# Edge keys are doubled midpoints so they stay integral on both axes.
var _cuts: Dictionary[Vector2i,bool] = {}
var _edges: Dictionary[Vector2i, String] = {}
var _blocks: Dictionary[Vector2i, bool] = {}
var _anchors: Array[Vector2i] = []
var _start: Vector2i
var _spacing: int = 0


## The layout text for a blueprint. Check `errors` before using it.
func compile(text: String) -> String:
	errors.clear()
	_upper = UpperFloor.new()
	_out.clear()
	_roads.clear()
	_solids.clear()
	_buildings.clear()
	_taken.clear()
	_edges.clear()
	_cuts.clear()
	_blocks.clear()
	_anchors.clear()
	_spacing = 0
	_ground = Rect2i()
	_start = Vector2i.ZERO
	var number: int = 0
	var lines: PackedStringArray = text.split("\n")
	# Roads first, so that the order of lines never decides whether one is respected.
	for line: String in lines:
		var words: PackedStringArray = _words(line)
		if words.size() == 5 and words[0] == "road" and _rect(words).has_area():
			_roads.append(_rect(words))
	for line: String in lines:
		number += 1
		var words: PackedStringArray = _words(line)
		if words.is_empty():
			continue
		var problem: String = _read(words)
		if not problem.is_empty():
			errors.append("line %d: %s" % [number, problem])
	_upper.validate(_ground, errors)
	_out.append_array(_upper.lines)
	if errors.is_empty() and _ground.has_area():
		_connect_rooms()
	for edge: Vector2i in _edges:
		if _edges[edge] != "open":
			_out.append(
				"%s %s 0 %s %d" % [_edges[edge], edge.x * 0.5, edge.y * 0.5, absi(edge.y) % 2]
			)
	if _spacing > 0:
		_scatter_cover()
	return "\n".join(_out) + "\n"


static func _words(line: String) -> PackedStringArray:
	return line.get_slice("#", 0).strip_edges().split(" ", false)


static func _rect(words: PackedStringArray) -> Rect2i:
	return Rect2i(words[1].to_int(), words[2].to_int(), words[3].to_int(), words[4].to_int())


func _read(words: PackedStringArray) -> String:
	if words[0] in COPIED:
		return _copy(words)
	var problem: String = ""
	match words[0]:
		"segment":
			problem = _segment_line(words)
		"road":
			problem = (
				""
				if words.size() == 5 and _rect(words).has_area()
				else "road takes x z and positive w d"
			)
		"cover":
			_spacing = words[1].to_int() if words.size() > 1 else COVER_SPACING
			problem = "" if _spacing > 1 else "cover spacing must be 2 or more"
		"hall":
			if (
				words.size() < 5
				or maxi(_rect(words).size.x, _rect(words).size.y) < 8
				or mini(_rect(words).size.x, _rect(words).size.y) < 6
			):
				return "hall requires at least 32 by 24 m"
			words[0] = "building"
			return _structure(words)
		"mezzanine", "bridge", "parapet", "bulkhead", "ramp_bank":
			problem = _upper_piece(words)
		"machinery", "wood", "columns":
			problem = _fixture(words)
		"block":
			problem = _block(words)
		"wall", "screen", "low_wall", "gantry":
			problem = _wall(words)
		"building", "deck", "terrace":
			problem = _structure(words)
		_:
			problem = "unknown statement '%s'" % words[0]
	return problem


func _structure(words: PackedStringArray) -> String:
	if words.size() < 5:
		return "%s takes x z w d" % words[0]
	var rect: Rect2i = _rect(words)
	var other: String = _claim(rect, words[0] == "building")
	if not other.is_empty():
		return "%s stands on %s" % [words[0], other]
	if words[0] == "terrace":
		return _terrace(rect, words.slice(5))
	if words[0] == "deck":
		_take(rect)
		return _deck(rect, words.slice(5))
	_take(rect)
	return _building(rect, words.slice(5))


func _copy(words: PackedStringArray) -> String:
	_out.append(" ".join(words))
	if words[0] == "ground" and words.size() == 3:
		var size: Vector2i = Vector2i(words[1].to_int(), words[2].to_int())
		_ground = Rect2i(-Vector2i(Vector2(size) * 0.5), size)
	# Keep cover off spawns and objectives.
	if (words[0] == "spawn" or words[0] == "objective") and words.size() == 5:
		var at: Vector2i = Vector2i(floori(words[2].to_float()), floori(words[4].to_float()))
		if words[0] == "objective":
			_anchors.append(at)
		elif words[1] == "blue":
			_start = at
		for x: int in range(-1, 2):
			for z: int in range(-1, 2):
				_taken[at + Vector2i(x, z)] = true
	return ""


## Records a footprint. Returns what it collides with, or nothing.
func _claim(rect: Rect2i, building: bool) -> String:
	if not rect.has_area():
		return "an invalid footprint"
	for road: Rect2i in _roads:
		if road.intersects(rect):
			return "a road"
	for other: Rect2i in _solids:
		if other.intersects(rect):
			return "a block or deck"
	for other: Rect2i in _buildings:
		if other.intersects(rect) and (building or not other.encloses(rect)):
			return "a building"
	if building:
		_buildings.append(rect)
	else:
		_solids.append(rect)
	return ""


## Keeps cover out of these cells.
func _take(rect: Rect2i) -> void:
	for x: int in range(rect.position.x, rect.end.x):
		for z: int in range(rect.position.y, rect.end.y):
			_taken[Vector2i(x, z)] = true


func _block(words: PackedStringArray) -> String:
	if words.size() != 3 and words.size() != 5:
		return "block takes x z and an optional w d"
	var size: Vector2i = Vector2i.ONE
	if words.size() == 5:
		size = Vector2i(words[3].to_int(), words[4].to_int())
	var rect: Rect2i = Rect2i(Vector2i(words[1].to_int(), words[2].to_int()), size)
	var other: String = _claim(rect, false)
	if not other.is_empty():
		return "block stands on %s" % other
	_take(rect)
	for x: int in range(rect.position.x, rect.end.x):
		for z: int in range(rect.position.y, rect.end.y):
			_blocks[Vector2i(x, z)] = true
	var at: Vector2 = Vector2(rect.position) + Vector2(0.5, 0.5)
	_out.append("mass %s 0 %s *%dx%d" % [at.x, at.y, size.x, size.y])
	return ""


func _wall(words: PackedStringArray) -> String:
	if words.size() != 5 or (words[3].to_int() == 0) == (words[4].to_int() == 0):
		return "wall takes x z w d, with one of w and d zero"
	var rect: Rect2i = _rect(words)
	if _crosses_road(rect):
		return "wall stands across a road"
	if rect.size.x < 0 or rect.size.y < 0:
		return "negative wall length"
	for i: int in maxi(rect.size.x, rect.size.y):
		_segment(words[0], rect.position * 2 + rect.size.sign() * (2 * i + 1))
	return ""


## Whether any piece of a wall lies inside a road. Running along its edge is fine.
func _crosses_road(wall: Rect2i) -> bool:
	var along: Vector2 = Vector2(wall.size).sign()
	for i: int in maxi(wall.size.x, wall.size.y):
		var middle: Vector2 = Vector2(wall.position) + along * (i + 0.5)
		for road: Rect2i in _roads:
			var from: Vector2 = Vector2(road.position)
			var to: Vector2 = Vector2(road.end)
			if middle.x > from.x and middle.x < to.x and middle.y > from.y and middle.y < to.y:
				return true
	return false


func _building(rect: Rect2i, openings: PackedStringArray) -> String:
	## Side and cell along it, to "door" or "open".
	var holes: Dictionary[String, String] = {}
	for word: String in openings:
		var window := word.begins_with("~")
		word = word.trim_prefix("~")
		var side: String = word.left(1)
		var parts: PackedStringArray = word.substr(1).split(":")
		var length: int = rect.size.x if side in ["N", "S"] else rect.size.y
		var first: int = parts[0].to_int()
		var count: int = parts[1].to_int() if parts.size() > 1 else 1
		if (
			first < 0
			or count < 1
			or parts.size() > 2
			or not SIDES.contains(side)
			or not parts[0].is_valid_int()
			or first + count > length
		):
			return "'%s' is not an opening in this building" % word
		for i: int in count:
			if holes.has("%s%d" % [side, first + i]):
				return "overlapping openings"
			holes["%s%d" % [side, first + i]] = (
				"window" if window else ("open" if parts.size() > 1 else "door")
			)
	for i: int in rect.size.x:
		var x := 2 * (rect.position.x + i) + 1
		_segment(holes.get("N%d" % i, "wall"), Vector2i(x, 2 * rect.position.y))
		_segment(holes.get("S%d" % i, "wall"), Vector2i(x, 2 * rect.end.y))
	for i: int in rect.size.y:
		var z := 2 * (rect.position.y + i) + 1
		_segment(holes.get("W%d" % i, "wall"), Vector2i(2 * rect.position.x, z))
		_segment(holes.get("E%d" % i, "wall"), Vector2i(2 * rect.end.x, z))
	return ""


func _segment(kind: String, edge: Vector2i) -> void:
	if _edges.has(edge):
		errors.append("overlapping wall at %s" % (Vector2(edge) * 0.5))
		return
	# Keep low cover clear of doors, corners and ramp approaches.
	var normal := Vector2i.RIGHT if edge.x % 2 == 0 else Vector2i.DOWN
	for signum: int in [-1, 1]:
		_taken[Vector2i((Vector2(edge + signum * normal) * 0.5).floor())] = true
	_edges[edge] = "doorway" if kind == "door" else kind


func _walkable(cell: Vector2i) -> bool:
	return _ground.has_point(cell) and not _blocks.has(cell)


func _flood() -> Dictionary[Vector2i,bool]:
	var seen: Dictionary[Vector2i,bool] = {}
	var queue: Array[Vector2i] = [_start]
	while queue:
		var cell: Vector2i = queue.pop_back()
		if seen.has(cell) or not _walkable(cell):
			continue
		seen[cell] = true
		for step: Vector2i in STEPS:
			if (
				not _cuts.has(2 * cell + Vector2i.ONE + step)
				and (
					_edges.get(2 * cell + Vector2i.ONE + step, "")
					not in ["wall", "screen", "window", "low_wall"]
				)
			):
				queue.append(cell + step)
	return seen


## Use two perpendicular exterior faces. Only count doors with clear landings.
func _entrances(rect: Rect2i, seen: Dictionary[Vector2i,bool]) -> void:
	for axis: int in 2:
		var candidates: Array[Vector2i] = []
		var found := false
		for side: int in [axis, axis + 2]:
			var step := STEPS[side]
			var length := rect.size[axis]
			for i: int in length:
				var cell := rect.position
				cell[axis] += (i + (length >> 1)) % length
				if step[1 - axis] > 0:
					cell[1 - axis] = rect.end[1 - axis] - 1
				if (
					not _walkable(cell)
					or not _walkable(cell + step)
					or (not seen.has(cell + step) and not rect.has_point(_start))
				):
					continue
				var edge := 2 * cell + Vector2i.ONE + step
				if _cuts.has(edge):
					continue
				if _edges[edge] in ["doorway", "open"]:
					found = true
				else:
					candidates.append(edge)
		if not found:
			if candidates.is_empty():
				errors.append("no accessible entrance on axis %d of %s" % [axis, rect])
			else:
				_edges[candidates[0]] = "doorway"


func _connect_rooms() -> void:
	if _buildings.is_empty():
		return
	var seen := _flood()
	for rect: Rect2i in _buildings:
		if rect.has_point(_start):
			_entrances(rect, seen)
			seen = _flood()
	for rect: Rect2i in _buildings:
		if not rect.has_point(_start):
			_entrances(rect, seen)
	seen = _flood()
	for rect: Rect2i in _buildings:
		# Each pass opens a partition from a reachable cell into one new component.
		while true:
			var missing := false
			var door := Vector2i.ZERO
			for x: int in range(rect.position.x, rect.end.x):
				for z: int in range(rect.position.y, rect.end.y):
					var cell := Vector2i(x, z)
					if not _walkable(cell) or seen.has(cell):
						continue
					missing = true
					for step: Vector2i in STEPS:
						if (
							rect.has_point(cell + step)
							and seen.has(cell + step)
							and not _cuts.has(2 * cell + Vector2i.ONE + step)
						):
							door = 2 * cell + Vector2i.ONE + step
			if not missing:
				break
			if door == Vector2i.ZERO:
				errors.append("unreachable room in %s" % rect)
				break
			_edges[door] = "doorway"
			seen = _flood()


func _deck(rect: Rect2i, ramps: PackedStringArray) -> String:
	var centre: Vector2 = Vector2(rect.position) + Vector2(rect.size) * 0.5
	var first: Vector2 = Vector2(rect.position) + Vector2(0.5, 0.5)
	_out.append("plinth %s 0 %s *%dx%d" % [first.x, first.y, rect.size.x, rect.size.y])
	for side: String in ramps:
		# A half ramp rises toward -Z before turning, and its foot is one cell from the deck.
		var foot: Vector2
		var turn: int
		match side:
			"S":
				foot = Vector2(centre.x, rect.end.y + 1)
				turn = 0
			"E":
				foot = Vector2(rect.end.x + 1, centre.y)
				turn = 1
			"N":
				foot = Vector2(centre.x, rect.position.y - 1)
				turn = 2
			"W":
				foot = Vector2(rect.position.x - 1, centre.y)
				turn = 3
			_:
				return "'%s' is not a side" % side
		# Kit positions ramps by centre, half a cell uphill from the foot.
		var midpoint := foot.move_toward(centre, 0.5)
		var half := Vector2(0.375, 0.5) if turn % 2 == 0 else Vector2(0.5, 0.375)
		var bounds := Rect2i(Vector2i((midpoint - half).floor()), Vector2i.ONE)
		bounds.end = Vector2i((midpoint + half).ceil())
		var collision := _claim(bounds, false)
		if not collision.is_empty():
			return "ramp stands on %s" % collision
		_take(bounds)
		_out.append("half_ramp %s 0 %s %d" % [midpoint.x, midpoint.y, turn])
	return ""


## An L of low wall and barrier every few cells of open ground, turned differently each time.
## Keep the full pavement clear, including the inside of turns.
func _scatter_cover() -> void:
	var row: int = 0
	for z: int in range(_ground.position.y + 1, _ground.end.y - 1, _spacing):
		var shift: int = row % _spacing
		row += 1
		for x: int in range(_ground.position.x + 1 + shift, _ground.end.x - 1, _spacing):
			var cell: Vector2i = Vector2i(x, z)
			if _taken.has(cell) or not _near_lane(cell):
				continue
			var turn: int = posmod(x + z, 4)
			var arm: Vector2 = [Vector2(0.5, 0.25), Vector2(-0.25, 0.5)][turn % 2]
			if turn >= 2:
				arm = -arm
			var at: Vector2 = Vector2(cell) + Vector2(0.5, 0.5)
			_out.append("low_wall %s 0 %s %d" % [at.x, at.y, turn % 2])
			_out.append("barrier %s 0 %s %d" % [at.x + arm.x, at.y + arm.y, (turn + 1) % 2])


func _near_lane(cell: Vector2i) -> bool:
	for road: Rect2i in _roads:
		if road.has_point(cell):
			return false
	for road: Rect2i in _roads:
		if road.grow(2).has_point(cell):
			return true
	for anchor: Vector2i in _anchors:
		if cell.distance_squared_to(anchor) <= 16:
			return true
	return false


func _upper_piece(words: PackedStringArray) -> String:
	if words.size() != (6 if words[0] == "ramp_bank" else 5):
		return "expected x z w d and a downhill side for ramps"
	var rect := _rect(words)
	if words[0] == "ramp_bank":
		var other := _claim(rect, false)
		if other != "":
			return "ramp stands on " + other
		_take(rect)
	return _upper.add(words[0], rect, words[-1])


func _fixture(words: PackedStringArray) -> String:
	if words.size() != 5:
		return "expected x z w d"
	var rect := _rect(words)
	var other := _claim(rect, false)
	if other != "":
		return words[0] + " stands on " + other
	_take(rect)
	var kind: String = {"machinery": "machine", "wood": "crates", "columns": "pillar"}[words[0]]
	_out.append(
		(
			"%s %s 0 %s *%dx%d"
			% [kind, rect.position.x + 0.5, rect.position.y + 0.5, rect.size.x, rect.size.y]
		)
	)
	return ""


func _terrace(rect: Rect2i, sides: PackedStringArray) -> String:
	_take(rect)
	_out.append(
		(
			"plinth %s 0 %s *%dx%d"
			% [rect.position.x + 0.5, rect.position.y + 0.5, rect.size.x, rect.size.y]
		)
	)
	for side: String in sides:
		var turn := ["S", "E", "N", "W"].find(side)
		if turn < 0:
			return "invalid terrace ramp"
		var downhill: Vector2i = [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT][turn]
		var run := rect
		run.size[1 - turn % 2] = 1
		run.position += downhill * (rect.size if turn < 2 else Vector2i.ONE)
		var obstruction := _claim(run, false)
		if obstruction != "":
			return "ramp stands on " + obstruction
		_take(run)
		_out.append(
			(
				"apron %s 0 %s %d *%dx%d"
				% [run.position.x + 0.5, run.position.y + 0.5, turn, run.size.x, run.size.y]
			)
		)
	return ""


func _segment_line(words: PackedStringArray) -> String:
	var problem := Layout.segment_error(words)
	if problem != "":
		return problem
	var a := Vector2(float(words[2]), float(words[3]))
	var b := Vector2(float(words[4]), float(words[5]))
	var limits := Rect2(_ground).grow(0.0001)
	if not limits.has_point(a) or not limits.has_point(b):
		return "segment outside ground"
	if words.size() == 6 or float(words[6]) == 0:
		for road: Rect2i in _roads:
			var bounds := Rect2(road).grow(-0.0001)
			var box := AABB(
				Vector3(bounds.position.x, -1, bounds.position.y),
				Vector3(bounds.size.x, 2, bounds.size.y)
			)
			if box.intersects_segment(Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y)) != null:
				return "segment crosses a road"
		# Rasterize only for the room graph. Physics retains exact endpoints.
		for x: int in range(floori(minf(a.x, b.x)) - 1, ceili(maxf(a.x, b.x)) + 1):
			for z: int in range(floori(minf(a.y, b.y)) - 1, ceili(maxf(a.y, b.y)) + 1):
				var centre := Vector2(x + 0.5, z + 0.5)
				for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
					if (
						Geometry2D.segment_intersects_segment(a, b, centre, centre + Vector2(step))
						!= null
					):
						_cuts[2 * Vector2i(x, z) + Vector2i.ONE + step] = true
		for i: int in ceili(a.distance_to(b) * 4) + 1:
			var sample := a.move_toward(b, i * 0.25)
			_taken[Vector2i(sample.floor())] = true
	_out.append(" ".join(words))
	return ""
