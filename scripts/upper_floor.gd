extends RefCounted
## One walkable storey. Keep a separate footprint from the road and rooms below.
var tiles: Dictionary[Vector2i,bool] = {}
var rails: Dictionary[Vector2i,bool] = {}
var landings: Dictionary[Vector2i,int] = {}
var mouths: Array[Vector2i] = []
var runs: Array[Rect2i] = []
var lines := PackedStringArray()


func add(kind: String, rect: Rect2i, side: String) -> String:
	var p := rect.position
	var size := rect.size
	if kind in ["parapet", "bulkhead"]:
		return _rail(kind, p, size)
	if not rect.has_area():
		return "invalid upper footprint"
	if kind == "ramp_bank":
		return _ramp(rect, side)
	if kind != "bridge" and mini(size.x, size.y) < 2:
		return "mezzanines must be at least 8 m deep"
	for x: int in range(p.x, rect.end.x):
		for z: int in range(p.y, rect.end.y):
			var cell := Vector2i(x, z)
			if tiles.has(cell):
				return "overlapping upper floors"
			tiles[cell] = true
	lines.append("floor %s 1 %s *%dx%d" % [p.x + 0.5, p.y + 0.5, size.x, size.y])
	return ""


func validate(ground: Rect2i, errors: Array[String]) -> void:
	for edge: Vector2i in rails:
		var normal := Vector2i.RIGHT if edge.x % 2 == 0 else Vector2i.DOWN
		if not (
			tiles.has((edge + normal - Vector2i.ONE) / 2)
			or tiles.has((edge - normal - Vector2i.ONE) / 2)
		):
			errors.append("unsupported parapet at %s" % (Vector2(edge) * 0.5))
	for mouth: Vector2i in mouths:
		if rails.has(mouth):
			errors.append("upper railing blocks ramp at %s" % (Vector2(mouth) * 0.5))
	for run: Rect2i in runs:
		if not ground.encloses(run):
			errors.append("ramp outside map")
		for cell: Vector2i in tiles:
			if run.has_point(cell):
				errors.append("ramp intersects upper floor")
				break
	for cell: Vector2i in landings:
		if not tiles.has(cell):
			errors.append("missing ramp landing at %s" % cell)
	var remaining := tiles.duplicate()
	while remaining:
		var stack: Array[Vector2i] = [remaining.keys()[0]]
		var exits: Dictionary = {}
		while stack:
			var cell: Vector2i = stack.pop_back()
			if not remaining.erase(cell):
				continue
			if not ground.has_point(cell):
				errors.append("upper floor outside map")
			if cell in landings:
				exits[landings[cell]] = true
			for step: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				if not rails.has(cell * 2 + Vector2i.ONE + step):
					stack.append(cell + step)
		if exits.size() < 2:
			errors.append("upper floor needs two ramp exits")


func _rail(kind: String, p: Vector2i, size: Vector2i) -> String:
	if (size.x == 0) == (size.y == 0) or size.x < 0 or size.y < 0:
		return "expected a straight positive railing"
	for i: int in maxi(size.x, size.y):
		var edge := p * 2 + size.sign() * (i * 2 + 1)
		if rails.has(edge):
			return "overlapping upper walls"
		rails[edge] = true
		lines.append(
			(
				"%s %s 1 %s %d"
				% [
					"low_wall" if kind == "parapet" else "wall",
					edge.x * 0.5,
					edge.y * 0.5,
					size.sign().y
				]
			)
		)
	return ""


func _ramp(rect: Rect2i, side: String) -> String:
	var p := rect.position
	var size := rect.size
	var turn := ["S", "E", "N", "W"].find(side)
	if turn < 0 or size[1 - turn % 2] != 2:
		return "ramp_bank requires two cells of run and a downhill side"
	var downhill: Vector2i = [Vector2i.DOWN, Vector2i.RIGHT, Vector2i.UP, Vector2i.LEFT][turn]
	var across := Vector2i(abs(downhill.y), abs(downhill.x))
	runs.append(rect)
	for i: int in size[turn % 2]:
		var mid := Vector2(p) + Vector2(across) * (i + 0.5) + Vector2(downhill.abs())
		var landing := Vector2i((mid - Vector2(downhill) * 1.5).floor())
		landings[landing] = runs.size()
		mouths.append(landing * 2 + Vector2i.ONE + downhill)
		lines.append("bank %s 0 %s %d" % [mid.x, mid.y, turn])
	return ""
