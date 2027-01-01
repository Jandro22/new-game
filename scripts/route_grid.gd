class_name RouteGrid
extends RefCounted
## Walkable floor as points one metre apart, for finding different ways between two places.

## Largest height change between neighbouring points: ramps pass, ledges do not.
const MAX_RISE: float = 0.8
const ROUTES_WANTED: int = 3
## A way round longer than this many times the shortest is not a real choice.
const MAX_DETOUR: float = 1.6
## Later routes must stay this many metres off the ground earlier ones used.
const APART: int = 3
## Routes have to meet at their ends, so this much around each end is not claimed.
const END_LENGTH: float = 6.0

var _astar: AStar3D = AStar3D.new()
var _columns: Dictionary[Vector2i, PackedInt64Array] = {}


## Adds a floor point and joins it to its neighbours.
func add(point: Vector3) -> void:
	var cell: Vector2i = Vector2i(floori(point.x), floori(point.z))
	var id: int = _astar.get_point_count()
	_astar.add_point(id, point)
	for x: int in [-1, 0, 1]:
		for z: int in [-1, 0, 1]:
			for other: int in _columns.get(cell + Vector2i(x, z), PackedInt64Array()):
				if absf(_astar.get_point_position(other).y - point.y) <= MAX_RISE:
					_astar.connect_points(id, other)
	var column: PackedInt64Array = _columns.get(cell, PackedInt64Array())
	column.append(id)
	_columns[cell] = column


## Up to ROUTES_WANTED routes that share no ground between their ends, shortest first.
## Empty if there is no way.
func routes(from: Vector3, to: Vector3) -> Array[PackedVector3Array]:
	var found: Array[PackedVector3Array] = []
	if _astar.get_point_count() == 0:
		return found
	for id: int in _astar.get_point_ids():
		_astar.set_point_disabled(id, false)
	var start: int = _astar.get_closest_point(from)
	var end: int = _astar.get_closest_point(to)
	while found.size() < ROUTES_WANTED:
		var route: PackedVector3Array = _astar.get_point_path(start, end)
		if route.is_empty() or (found and length_of(route) > length_of(found[0]) * MAX_DETOUR):
			break
		found.append(route)
		# A route too short to claim anything would only be found again.
		if not _claim(route):
			break
	return found


static func length_of(route: PackedVector3Array) -> float:
	var total: float = 0.0
	for i: int in range(1, route.size()):
		total += route[i - 1].distance_to(route[i])
	return total


## The longest stretch of a route with no cover point within `reach`.
static func cover_gap(route: PackedVector3Array, covers: Array[Vector3], reach: float) -> float:
	var longest: float = 0.0
	var run: float = 0.0
	for i: int in range(1, route.size()):
		var near: bool = covers.any(
			func(cover: Vector3) -> bool: return cover.distance_to(route[i]) <= reach
		)
		run = 0.0 if near else run + route[i - 1].distance_to(route[i])
		longest = maxf(longest, run)
	return longest


## Closes the ground around a route's middle. Returns false if it has no middle.
func _claim(route: PackedVector3Array) -> bool:
	var claimed: bool = false
	for point: Vector3 in route:
		if _near_end(point, route):
			continue
		claimed = true
		var cell: Vector2i = Vector2i(floori(point.x), floori(point.z))
		for x: int in range(-APART, APART + 1):
			for z: int in range(-APART, APART + 1):
				for id: int in _columns.get(cell + Vector2i(x, z), PackedInt64Array()):
					if not _near_end(_astar.get_point_position(id), route):
						_astar.set_point_disabled(id, true)
	return claimed


static func _near_end(point: Vector3, route: PackedVector3Array) -> bool:
	return (
		point.distance_to(route[0]) < END_LENGTH
		or point.distance_to(route[route.size() - 1]) < END_LENGTH
	)
