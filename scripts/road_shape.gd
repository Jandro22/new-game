class_name RoadShape
extends RefCounted
## The real line of one road between two grid points: where it bends, how high it runs, and where it
## needs a cutting, an embankment, a bridge or a tunnel.
## The line is found by A* over position and heading, so bends are ones a truck can take and steep
## ground gets switchbacks. The height is the middle of the two closest curves that never exceed
## the steepest grade, which balances what is dug out against what is filled in.

enum Kind { GROUND, BRIDGE, TUNNEL }

## Steepest grade a main road is built at.
const GRADE: float = 0.08
const STEP: float = 45.0
## Turn radii tried: straight, a normal bend and a hairpin.
const BENDS: Array[float] = [0.0, 1.0 / 120.0, -1.0 / 120.0, 1.0 / 40.0, -1.0 / 40.0]
const BEND_COST: Array[float] = [0.0, 4.0, 4.0, 45.0, 45.0]
const HEADINGS: int = 16
const CELL: float = 40.0
## Room to each side for the road to wander, in metres.
const ROOM: float = 700.0
const SLOPE_COST: float = 3.0
## Each metre of road costs this much more for each metre it runs above or below the ground, up to
## the price of a bridge or tunnel.
const EARTH_COST: float = 0.5
const STRUCTURE_COST: float = 12.0
const RIVER_COST: float = 9.0
## Searching a little greedily finds nearly the best line in a fraction of the time.
const HASTE: float = 1.4
const MOST_SEARCHED: int = 120000
## Distance between points of the finished line.
const SPACING: float = 10.0
const CLEARANCE: float = 4.0
## Structures start where the road is this far off the ground, and run on until the second figure.
const BRIDGE_HEIGHT: Vector2 = Vector2(7.0, 3.0)
const TUNNEL_DEPTH: Vector2 = Vector2(14.0, 8.0)
const SHORTEST_TUNNEL: int = 5

## Everything is measured from here, so small distances stay exact far from the map's middle.
var base: Vector2
## Road surface points, `SPACING` apart. y is height above the sea.
var points: PackedVector3Array = PackedVector3Array()
## Kind of each stretch, from its point to the next.
var kinds: PackedByteArray = PackedByteArray()
## Stretches with no surface of their own: a settlement's streets lie there.
var buried: Dictionary[int, bool] = {}
## Natural ground under each point.
var ground: PackedFloat32Array = PackedFloat32Array()
var length: float = 0.0

var _rivers: Rivers
var _corner: Vector2
var _columns: int
var _rows: int
var _heights: PackedFloat32Array = PackedFloat32Array()
var _water: PackedFloat32Array = PackedFloat32Array()


## `from` and `to` are measured from `base`, with the heading the road must have at each.
static func build(
	rivers: Rivers, at: Vector2, from: Vector2, to: Vector2, leave: Vector2, arrive: Vector2
) -> RoadShape:
	var shape: RoadShape = RoadShape.new()
	shape._rivers = rivers
	shape.base = at
	shape._survey(from, to)
	shape._smooth(shape._search(from, to, leave, arrive), leave, arrive)
	shape._level()
	shape._rivers = null
	shape._heights.clear()
	shape._water.clear()
	return shape


func kind_name(i: int) -> String:
	return ["ground", "bridge", "tunnel"][kinds[i]]


func steepest() -> float:
	var worst: float = 0.0
	for i: int in points.size() - 1:
		var run: float = (
			Vector2(points[i + 1].x - points[i].x, points[i + 1].z - points[i].z).length()
		)
		worst = maxf(worst, absf(points[i + 1].y - points[i].y) / maxf(run, 0.1))
	return worst


## Samples the ground once over the whole area the road may use.
func _survey(from: Vector2, to: Vector2) -> void:
	var area: Rect2 = Rect2(from, Vector2.ZERO).expand(to).grow(ROOM)
	_corner = area.position
	_columns = ceili(area.size.x / CELL) + 2
	_rows = ceili(area.size.y / CELL) + 2
	_heights.resize(_columns * _rows)
	_water.resize(_columns * _rows)
	for i: int in _heights.size():
		@warning_ignore("integer_division")
		var at: Vector2 = base + _corner + Vector2(i % _columns, i / _columns) * CELL
		_heights[i] = _rivers.ground(at)
		_water[i] = minf(_rivers.edge(at).x, 500.0)


func _read(field: PackedFloat32Array, at: Vector2) -> float:
	var cell: Vector2 = ((at - _corner) / CELL).clamp(
		Vector2.ZERO, Vector2(_columns - 1.01, _rows - 1.01)
	)
	var x: int = int(cell.x)
	var y: int = int(cell.y)
	var i: int = x + y * _columns
	return lerpf(
		lerpf(field[i], field[i + 1], cell.x - x),
		lerpf(field[i + _columns], field[i + _columns + 1], cell.x - x),
		cell.y - y
	)


## A* over position and heading. If it runs out of time, it goes on from the closest it came.
func _search(from: Vector2, to: Vector2, leave: Vector2, arrive: Vector2) -> PackedVector2Array:
	var places: PackedVector2Array = PackedVector2Array([from])
	var angles: PackedFloat32Array = PackedFloat32Array([leave.angle()])
	var costs: PackedFloat32Array = PackedFloat32Array([0.0])
	var parents: PackedInt32Array = PackedInt32Array([-1])
	# The road's own height, which can only follow the ground as fast as the grade allows.
	var levels: PackedFloat32Array = PackedFloat32Array([_read(_heights, from)])
	var finish: float = _read(_heights, to)
	var nearest: float = INF
	var closed: Dictionary[int, bool] = {}
	# Finish by lining up with the far end from a little way short of it.
	var gate: Vector2 = to - arrive * STEP * 1.5
	var area: Rect2 = Rect2(_corner, Vector2(_columns - 1, _rows - 1) * CELL).grow(-CELL)
	var heap: MinHeap = MinHeap.new()
	heap.push(0.0, 0)
	var end: int = -1
	while not heap.is_empty() and closed.size() < MOST_SEARCHED:
		var node: int = heap.pop()
		var here: Vector2 = places[node]
		var angle: float = angles[node]
		if (
			here.distance_to(gate) < STEP * 0.8
			and absf(angle_difference(angle, arrive.angle())) < 0.7
			and absf(levels[node] - finish) < STEP * GRADE * 2.0
		):
			end = node
			break
		if here.distance_to(gate) < nearest:
			nearest = here.distance_to(gate)
			end = node
		var bin: int = _bin(here, angle)
		if closed.has(bin):
			continue
		closed[bin] = true
		var wet: bool = _read(_water, here) < 8.0
		for bend: int in BENDS.size():
			var turn: float = angle + BENDS[bend] * STEP
			var next: Vector2 = here + Vector2.from_angle((angle + turn) * 0.5) * STEP
			if not area.has_point(next) or closed.has(_bin(next, turn)):
				continue
			var high: float = _read(_heights, next)
			var level: float = clampf(
				high, levels[node] - GRADE * STEP, levels[node] + GRADE * STEP
			)
			var steep: float = absf(level - levels[node]) / STEP / GRADE
			var cost: float = STEP * (1.0 + SLOPE_COST * steep * steep) + BEND_COST[bend]
			cost += STEP * minf(absf(level - high) * EARTH_COST, STRUCTURE_COST)
			if _read(_water, next) < 8.0:
				cost += STEP * RIVER_COST + (0.0 if wet else 200.0)
			var total: float = costs[node] + cost
			heap.push(total + next.distance_to(gate) * HASTE, places.size())
			places.append(next)
			angles.append(wrapf(turn, -PI, PI))
			costs.append(total)
			levels.append(level)
			parents.append(node)
	var line: PackedVector2Array = PackedVector2Array([to])
	while end > 0:
		line.append(places[end])
		end = parents[end]
	line.append(from)
	line.reverse()
	return line


func _bin(at: Vector2, angle: float) -> int:
	var cell: Vector2i = Vector2i((at - _corner) / CELL)
	var turn: int = posmod(roundi(angle / TAU * HEADINGS), HEADINGS)
	return (cell.x + cell.y * _columns) * HEADINGS + turn


## A curve through the line (Catmull-Rom), cut into even steps.
func _smooth(line: PackedVector2Array, leave: Vector2, arrive: Vector2) -> void:
	var curve: Curve2D = Curve2D.new()
	curve.bake_interval = 2.0
	for i: int in line.size():
		var before: Vector2 = line[i - 1] if i > 0 else line[i]
		var after: Vector2 = line[i + 1] if i < line.size() - 1 else line[i]
		var pull: Vector2 = (after - before) / 6.0
		if i == 0:
			pull = leave * line[0].distance_to(line[1]) / 3.0
		elif i == line.size() - 1:
			pull = arrive * line[i].distance_to(line[i - 1]) / 3.0
		curve.add_point(line[i], -pull, pull)
	length = curve.get_baked_length()
	var count: int = maxi(roundi(length / SPACING), 2)
	for i: int in count + 1:
		var at: Vector2 = curve.sample_baked(length * i / count, true)
		points.append(Vector3(at.x, 0.0, at.y))


## Sets the road's height, then decides where it leaves the ground.
func _level() -> void:
	var count: int = points.size()
	var step: float = length / (count - 1)
	var needed: PackedFloat32Array = PackedFloat32Array()
	needed.resize(count)
	needed.fill(-INF)
	var wet: PackedByteArray = PackedByteArray()
	wet.resize(count)
	ground.resize(count)
	for i: int in count:
		var at: Vector2 = base + Vector2(points[i].x, points[i].z)
		ground[i] = _rivers.ground(at)
		var water: Vector3 = _rivers.edge(at)
		if water.x < 4.0:
			wet[i] = 1
			needed[i] = water.y + CLEARANCE
	var climb: float = absf(ground[count - 1] - ground[0]) / length * 1.02
	var grade: float = maxf(GRADE, climb) * step
	var upper: PackedFloat32Array = _cone(ground, grade, 1.0)
	var lower: PackedFloat32Array = _cone(ground, grade, -1.0)
	var over: PackedFloat32Array = _cone(needed, grade, 1.0)
	var heights: PackedFloat32Array = PackedFloat32Array()
	heights.resize(count)
	for i: int in count:
		var high: float = maxf((upper[i] + lower[i]) * 0.5, over[i])
		# Both ends are fixed, because other roads meet there.
		var far: int = count - 1 - i
		high = clampf(high, ground[0] - grade * i, ground[0] + grade * i)
		heights[i] = clampf(high, ground[count - 1] - grade * far, ground[count - 1] + grade * far)
	for i: int in count:
		var reach: int = mini(3, mini(i, count - 1 - i))
		var total: float = 0.0
		for j: int in range(i - reach, i + reach + 1):
			total += heights[j]
		points[i].y = total / (2 * reach + 1)
	kinds.resize(count)
	kinds.fill(Kind.GROUND)
	_mark(Kind.BRIDGE, BRIDGE_HEIGHT, 1.0, wet, 1)
	wet.fill(0)
	_mark(Kind.TUNNEL, TUNNEL_DEPTH, -1.0, wet, SHORTEST_TUNNEL)


## The lowest curve above (or, with sign -1, the highest below) a line that is never steeper than
## `grade` a step.
static func _cone(line: PackedFloat32Array, grade: float, sign_of: float) -> PackedFloat32Array:
	var found: PackedFloat32Array = line.duplicate()
	for i: int in range(1, found.size()):
		found[i] = sign_of * maxf(sign_of * found[i], sign_of * found[i - 1] - grade)
	for i: int in range(found.size() - 2, -1, -1):
		found[i] = sign_of * maxf(sign_of * found[i], sign_of * found[i + 1] - grade)
	return found


## Marks stretches off the ground by more than `limits.x` somewhere, out to where it is `limits.y`.
func _mark(
	kind: Kind, limits: Vector2, sign_of: float, always: PackedByteArray, least: int
) -> void:
	var i: int = 1
	while i < points.size() - 2:
		var start: int = i
		var most: float = 0.0
		while i < points.size() - 2:
			var off: float = sign_of * (points[i].y - ground[i])
			if off < limits.y and always[i] == 0:
				break
			most = maxf(most, INF if always[i] == 1 else off)
			i += 1
		if most > limits.x and i - start >= least:
			for j: int in range(start - 1, i):
				kinds[j] = kind
		i += 1
