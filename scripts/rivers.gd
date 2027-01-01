class_name Rivers
extends RefCounted
## Cuts the continent's rivers into the fine ground: a winding channel, its banks and flood plain.
## Width and depth follow from flow (hydraulic geometry), and lakes fill to where they spill.

## Smallest flow that is drawn as a river, in cubic metres a second.
const LEAST: float = Transport.BRIDGE_FLOW
## How far a river wanders to each side between grid points, in metres.
const WANDER: float = 45.0
const BANK: float = 1.5


## The river from one grid point to the next.
class Reach:
	extends RefCounted
	var from: Vector2
	var to: Vector2
	var width: Vector2
	var level: Vector2
	var depth: float
	var wander: float

	## Distance from the water's edge (negative in the water), and the water level there.
	func edge(at: Vector2) -> Vector2:
		var along: Vector2 = to - from
		var length: float = along.length()
		var t: float = clampf((at - from).dot(along) / (length * length), 0.0, 1.0)
		var side: Vector2 = along.orthogonal() / length
		var away: float = at.distance_to(middle(t, side, along))
		return Vector2(away - lerpf(width.x, width.y, t) * 0.5, lerpf(level.x, level.y, t))

	func middle(t: float, side: Vector2, along: Vector2) -> Vector2:
		return from + along * t + side * wander * sin(TAU * t) * sin(PI * t)


## Water level at each grid point.
var levels: PackedFloat32Array = PackedFloat32Array()

var _land: Terrain
## Reaches that could touch each grid cell.
var _by_cell: Dictionary[Vector2i, Array] = {}


static func on(land: Terrain) -> Rivers:
	var made: Rivers = Rivers.new()
	made._land = land
	made.levels.resize(land.heights.size())
	for id: int in land.order:
		var down: int = land.receivers[id]
		var below: float = 0.0 if down == id else made.levels[down]
		made.levels[id] = maxf(land.heights[id], below)
	for id: int in land.order:
		if land.receivers[id] != id and made.has_river(id):
			made._add(id)
	return made


func has_river(id: int) -> bool:
	return not _land.is_sea(id) and _land.discharge(id) >= LEAST


## Distance from the nearest water's edge and the level of that water. INF where there is none.
func edge(at: Vector2) -> Vector3:
	var best: Vector3 = Vector3(INF, 0.0, 0.0)
	for reach: Reach in _by_cell.get(cell_of(at), []):
		var found: Vector2 = reach.edge(at)
		if found.x < best.x:
			best = Vector3(found.x, found.y, reach.depth)
	return best


## The ground as it was before anyone built on it.
func ground(at: Vector2) -> float:
	var high: float = _land.height(at)
	var water: Vector3 = edge(at)
	if water.x > 400.0:
		return high
	var plain: float = 40.0 + water.z * 40.0
	var bank: float = water.y + BANK + maxf(water.x, 0.0) * 0.03
	high = lerpf(bank, high, smoothstep(0.0, plain, water.x))
	if water.x < 0.0:
		high -= (BANK + water.z) * smoothstep(0.0, 6.0, -water.x)
	return high


func reaches_in(area: Rect2) -> Array[Reach]:
	var found: Array[Reach] = []
	var first: Vector2i = cell_of(area.position)
	var last: Vector2i = cell_of(area.end)
	for x: int in range(first.x, last.x + 1):
		for y: int in range(first.y, last.y + 1):
			for reach: Reach in _by_cell.get(Vector2i(x, y), []):
				if reach not in found:
					found.append(reach)
	return found


func cell_of(at: Vector2) -> Vector2i:
	return Vector2i((at / _land.spacing).floor())


func _add(id: int) -> void:
	var down: int = _land.receivers[id]
	var reach: Reach = Reach.new()
	reach.from = _land.point_of(id)
	reach.to = _land.point_of(down)
	var wide: float = _land.river_width(id)
	reach.width = Vector2(wide, wide if _land.is_sea(down) else _land.river_width(down))
	reach.level = Vector2(levels[id], levels[down])
	reach.depth = 0.27 * pow(_land.discharge(id), 0.39) + 0.3
	reach.wander = WANDER * (1.0 if id % 2 == 0 else -1.0)
	# Where it joins a far larger river, it may not be wider than where it came from.
	reach.width.y = minf(reach.width.y, wide * 1.5)
	var area: Rect2 = Rect2(reach.from, Vector2.ZERO).expand(reach.to).grow(450.0)
	var first: Vector2i = cell_of(area.position)
	var last: Vector2i = cell_of(area.end)
	for x: int in range(first.x, last.x + 1):
		for y: int in range(first.y, last.y + 1):
			_by_cell.get_or_add(Vector2i(x, y), []).append(reach)
