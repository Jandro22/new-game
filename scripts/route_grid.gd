class_name RouteGrid
extends RefCounted
## Walkable floor as points one metre apart, for finding different ways between two places.


## A stretch of route without cover.
class Gap:
	extends RefCounted
	var length: float = 0.0
	var at: Vector3
	var along: Vector3


## Largest height change between neighbouring points: ramps pass, ledges do not.
const MAX_RISE: float = 0.8
const ROUTES_WANTED: int = 3
## A way round longer than this many times the shortest is not a real choice.
const MAX_DETOUR: float = 1.6
## Later routes must stay this many metres off the ground earlier ones used.
const APART: int = 3
## Routes have to meet at their ends, so this much around each end is not claimed.
const END_LENGTH: float = 6.0
## Rounds of bidding before routes are judged unable to part.
const NEGOTIATIONS: int = 24

## Optional: takes two neighbouring points and returns true if something stands between them.
var blocked: Callable

var shortest: float = 0.0
## Where routes that could not part were squeezed together.
var pinch: Vector3 = Vector3.INF
var _sheltered: Dictionary[int, bool] = {}
## Ground taken by something planned but not built yet.
var _removed: Dictionary[int, bool] = {}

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
				var beside: Vector3 = _astar.get_point_position(other)
				var clear: bool = not blocked.is_valid() or not blocked.call(point, beside)
				if absf(beside.y - point.y) <= MAX_RISE and clear:
					_astar.connect_points(id, other)
	var column: PackedInt64Array = _columns.get(cell, PackedInt64Array())
	column.append(id)
	_columns[cell] = column


## Takes away the floor under a shape standing at `height`. Returns what was taken, for `reopen`.
func close(shape: PackedVector2Array, height: float) -> PackedInt64Array:
	var taken: PackedInt64Array = PackedInt64Array()
	for cell: Vector2i in _columns:
		if not Geometry2D.is_point_in_polygon(Vector2(cell) + Vector2.ONE * 0.5, shape):
			continue
		for id: int in _columns[cell]:
			if absf(_astar.get_point_position(id).y - height) < 1.5 and not _removed.has(id):
				_removed[id] = true
				taken.append(id)
	return taken


func reopen_all() -> void:
	_removed.clear()


func reopen(ids: PackedInt64Array) -> void:
	for id: int in ids:
		_removed.erase(id)


## The cells with floor between two heights.
func cells(low: float, high: float) -> Dictionary[Vector2i, bool]:
	var found: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in _columns:
		for id: int in _columns[cell]:
			var height: float = _astar.get_point_position(id).y
			if height >= low and height <= high:
				found[cell] = true
	return found


## The closest floor at least `low` high and within `reach`, or infinity.
func nearest_raised(at: Vector3, low: float, reach: float) -> Vector3:
	var best: Vector3 = Vector3.INF
	for id: int in _astar.get_point_ids():
		var point: Vector3 = _astar.get_point_position(id)
		if point.y >= low and point.distance_to(at) < reach:
			reach = point.distance_to(at)
			best = point
	return best


## Index usable cover once for the whole plan.
func prefer_cover(points: Array[Vector3], reach: float) -> void:
	_sheltered.clear()
	var radius: int = ceili(reach)
	for point: Vector3 in points:
		var centre := Vector2i(floori(point.x), floori(point.z))
		for x: int in range(-radius, radius + 1):
			for z: int in range(-radius, radius + 1):
				for id: int in _columns.get(centre + Vector2i(x, z), PackedInt64Array()):
					if point.distance_to(_astar.get_point_position(id)) <= reach:
						_sheltered[id] = true


## Checks routes drawn in advance, which is far easier than finding them: each must step from
## floor to joined floor all the way, keep clear of the others and not be too long. Each holds
## the cells where it turns, as x and z in pairs. Empty unless all of them pass.
func prove(from: Vector3, to: Vector3, drawn: Array) -> Array[PackedVector3Array]:
	var found: Array[PackedVector3Array] = []
	if _astar.get_point_count() == 0:
		return found
	for id: int in _astar.get_point_ids():
		_astar.set_point_disabled(id, _removed.has(id))
		_astar.set_point_weight_scale(id, 1.0)
	var start: int = _astar.get_closest_point(from)
	var end: int = _astar.get_closest_point(to)
	shortest = length_of(_astar.get_point_path(start, end))
	for turns: PackedInt32Array in drawn:
		var route: PackedVector3Array = _walk(start, turns)
		if (
			route.is_empty()
			or route[route.size() - 1] != _astar.get_point_position(end)
			or length_of(route) > shortest * MAX_DETOUR
		):
			return []
		found.append(route)
		_claim(route)
	return found


## The shortest way that keeps clear of other routes between the same ends. Empty if too long.
func beside(from: Vector3, to: Vector3, others: Array) -> PackedVector3Array:
	for id: int in _astar.get_point_ids():
		_astar.set_point_disabled(id, _removed.has(id))
		_astar.set_point_weight_scale(id, 1.0)
	var start: int = _astar.get_closest_point(from)
	var end: int = _astar.get_closest_point(to)
	shortest = length_of(_astar.get_point_path(start, end))
	for other: PackedVector3Array in others:
		_claim(other)
	var route: PackedVector3Array = _astar.get_point_path(start, end)
	return route if length_of(route) <= shortest * MAX_DETOUR else PackedVector3Array()


## Follows drawn cells over open, joined floor. Empty if the way is broken.
func _walk(start: int, turns: PackedInt32Array) -> PackedVector3Array:
	var route: PackedVector3Array = PackedVector3Array([_astar.get_point_position(start)])
	var at: int = start
	var cell: Vector2i = Vector2i(floori(route[0].x), floori(route[0].z))
	for i: int in range(0, turns.size() - 1, 2):
		var goal: Vector2i = Vector2i(turns[i], turns[i + 1])
		while cell != goal:
			cell += (goal - cell).sign()
			var next: int = -1
			for id: int in _columns.get(cell, PackedInt64Array()):
				if _astar.are_points_connected(at, id) and not _astar.is_point_disabled(id):
					next = id
			if next < 0:
				return PackedVector3Array()
			at = next
			route.append(_astar.get_point_position(at))
	return route


## The cells where a route turns, for `prove`.
static func turns_of(route: PackedVector3Array) -> PackedInt32Array:
	var turns: PackedInt32Array = PackedInt32Array()
	for i: int in range(1, route.size()):
		var here: Vector2i = Vector2i(floori(route[i].x), floori(route[i].z))
		if i < route.size() - 1:
			var before: Vector2i = Vector2i(floori(route[i - 1].x), floori(route[i - 1].z))
			var after: Vector2i = Vector2i(floori(route[i + 1].x), floori(route[i + 1].z))
			if after - here == here - before:
				continue
		turns.append_array([here.x, here.y])
	return turns


## Try each flank first. A greedy shortest path can close both alternatives.
func routes(from: Vector3, to: Vector3, target_gap: float = 0.0) -> Array[PackedVector3Array]:
	var best: Array[PackedVector3Array] = []
	var ids := _astar.get_point_ids()
	if ids.is_empty():
		return best
	for id: int in ids:
		_astar.set_point_disabled(id, _removed.has(id))
		_astar.set_point_weight_scale(id, 1.0)
	var start := _astar.get_closest_point(from)
	var end := _astar.get_closest_point(to)
	shortest = length_of(_astar.get_point_path(start, end))
	var lateral := (to - from).cross(Vector3.UP).normalized()
	var least_gap := INF
	for bias: float in [0.0, -1.0, 1.0, -2.0, 2.0]:
		var found: Array[PackedVector3Array] = []
		var gap := 0.0
		for id: int in ids:
			_astar.set_point_disabled(id, _removed.has(id))
		while found.size() < ROUTES_WANTED:
			for id: int in ids:
				var cost := 1.0 if _sheltered.is_empty() or _sheltered.has(id) else 2.5
				if found.is_empty() and bias != 0:
					var offset := lateral.dot(_astar.get_point_position(id) - from)
					cost += maxf(0.0, 1.0 - offset * signf(bias) / 16.0) * absf(bias)
				_astar.set_point_weight_scale(id, cost)
			var route := _astar.get_point_path(start, end)
			if length_of(route) > shortest * MAX_DETOUR:
				for id: int in ids:
					_astar.set_point_weight_scale(id, 1.0)
				route = _astar.get_point_path(start, end)
			if route.is_empty() or length_of(route) > shortest * MAX_DETOUR:
				break
			found.append(route)
			var run := 0.0
			for i: int in range(1, route.size()):
				var id := _astar.get_closest_point(route[i])
				run = 0.0 if _sheltered.has(id) else run + route[i].distance_to(route[i - 1])
				gap = maxf(run, gap)
			if not _claim(route):
				break
		if found.size() > best.size() or (found.size() == best.size() and gap < least_gap):
			best = found
			least_gap = gap
		if _sheltered.is_empty() or (best.size() == ROUTES_WANTED and least_gap <= target_gap):
			break
	if best.size() < ROUTES_WANTED:
		# Preferring cover makes better routes, but can hide that three exist at all.
		for bare_cost: float in [1.4, 1.0]:
			var agreed := _negotiate(start, end, bare_cost)
			if not agreed.is_empty():
				return agreed
	return best


## Routes all the ways at once, letting them overlap, and raises the price of shared ground until
## they part (negotiated congestion, as used to wire circuit boards). Empty if they never do;
## `pinch` is then the ground they fought over most.
func _negotiate(start: int, end: int, bare_cost: float) -> Array[PackedVector3Array]:
	var base: Dictionary[int, float] = {}
	for id: int in _astar.get_point_ids():
		_astar.set_point_disabled(id, _removed.has(id))
		base[id] = 1.0 if _sheltered.is_empty() or _sheltered.has(id) else bare_cost
		_astar.set_point_weight_scale(id, base[id])
	var found: Array[PackedVector3Array] = []
	var tubes: Array[Dictionary] = []
	for k: int in ROUTES_WANTED:
		found.append(PackedVector3Array())
		tubes.append({})
	var history: Dictionary[int, float] = {}
	var pressure: float = 1.0
	for attempt: int in NEGOTIATIONS:
		for k: int in ROUTES_WANTED:
			for tube: Dictionary in tubes:
				_price(tube, tubes, k, base, history, pressure)
			found[k] = _astar.get_point_path(start, end)
			if found[k].is_empty():
				return []
			# Ground the old tube leaves goes back to its own price.
			var left: Dictionary = tubes[k]
			tubes[k] = _tube(found[k])
			_price(left, tubes, k, base, history, pressure)
		var shared: int = 0
		for k: int in ROUTES_WANTED:
			for id: int in _astar_ids(found[k]):
				for other: int in ROUTES_WANTED:
					if other != k and tubes[other].has(id):
						history[id] = history.get(id, 0.0) + 1.0
						shared += 1
		if shared == 0 and not _short(found):
			_tighten(found, tubes, start, end)
		if shared == 0 and _short(found):
			found.sort_custom(
				func(a: PackedVector3Array, b: PackedVector3Array) -> bool:
					return length_of(a) < length_of(b)
			)
			return found
		pressure = minf(pressure * 1.4, 60.0)
	var worst: float = 0.0
	for id: int in history:
		if history[id] > worst:
			worst = history[id]
			pinch = _astar.get_point_position(id)
	return []


func _short(found: Array[PackedVector3Array]) -> bool:
	return found.all(
		func(route: PackedVector3Array) -> bool: return length_of(route) <= shortest * MAX_DETOUR
	)


## Pulls routes that have parted tight: each in turn becomes the shortest way round the others.
func _tighten(
	found: Array[PackedVector3Array], tubes: Array[Dictionary], start: int, end: int
) -> void:
	for id: int in _astar.get_point_ids():
		_astar.set_point_weight_scale(id, 1.0)
	for turn: int in 3:
		for k: int in found.size():
			for other: int in found.size():
				for id: int in tubes[other]:
					_astar.set_point_disabled(id, other != k or _removed.has(id))
			# Where two tubes overlap, the other route's claim stands.
			for other: int in found.size():
				if other != k:
					for id: int in tubes[other]:
						_astar.set_point_disabled(id, true)
			var route: PackedVector3Array = _astar.get_point_path(start, end)
			if not route.is_empty() and length_of(route) < length_of(found[k]):
				for other: int in found.size():
					for id: int in tubes[other]:
						_astar.set_point_disabled(id, _removed.has(id))
				found[k] = route
				tubes[k] = _tube(route)
	for tube: Dictionary in tubes:
		for id: int in tube:
			_astar.set_point_disabled(id, _removed.has(id))


## Sets what route `k` pays for some ground: more for each other route beside it.
func _price(
	ids: Dictionary,
	tubes: Array[Dictionary],
	k: int,
	base: Dictionary[int, float],
	history: Dictionary[int, float],
	pressure: float
) -> void:
	for id: int in ids:
		var users: int = 0
		for other: int in tubes.size():
			if other != k and tubes[other].has(id):
				users += 1
		var cost: float = base[id] + history.get(id, 0.0) * 0.5 + users * pressure
		_astar.set_point_weight_scale(id, cost)


func _astar_ids(route: PackedVector3Array) -> PackedInt64Array:
	var ids: PackedInt64Array = PackedInt64Array()
	for point: Vector3 in route:
		ids.append(_astar.get_closest_point(point))
	return ids


## The ground a route claims: the same as `_claim` closes.
func _tube(route: PackedVector3Array) -> Dictionary:
	var tube: Dictionary = {}
	for point: Vector3 in route:
		if _near_end(point, route):
			continue
		var cell: Vector2i = Vector2i(floori(point.x), floori(point.z))
		for x: int in range(-APART, APART + 1):
			for z: int in range(-APART, APART + 1):
				for id: int in _columns.get(cell + Vector2i(x, z), PackedInt64Array()):
					var at: Vector3 = _astar.get_point_position(id)
					if (
						not tube.has(id)
						and absf(at.y - point.y) < 1.75
						and not _near_end(at, route)
					):
						tube[id] = true
	return tube


static func length_of(route: PackedVector3Array) -> float:
	var total: float = 0.0
	for i: int in range(1, route.size()):
		total += route[i - 1].distance_to(route[i])
	return total


## The longest stretch of a route with no cover point within `reach`.
static func cover_gap(route: PackedVector3Array, covers: Array[Vector3], reach: float) -> float:
	return worst_gap(route, covers, reach).length


## Every stretch of a route longer than `over` with no cover within `reach`.
static func bare(
	route: PackedVector3Array, covers: Array[Vector3], reach: float, over: float
) -> Array[PackedVector3Array]:
	var found: Array[PackedVector3Array] = []
	var run: PackedVector3Array = PackedVector3Array()
	for i: int in route.size() + 1:
		var ended: bool = i == route.size()
		if not ended:
			ended = covers.any(
				func(cover: Vector3) -> bool: return cover.distance_to(route[i]) <= reach
			)
		if not ended:
			run.append(route[i])
		else:
			if length_of(run) > over:
				found.append(run.duplicate())
			run.clear()
	return found


## That stretch: how long it is, its middle and its heading.
static func worst_gap(route: PackedVector3Array, covers: Array[Vector3], reach: float) -> Gap:
	var worst: Gap = Gap.new()
	var run: PackedVector3Array = PackedVector3Array()
	var length: float = 0.0
	for i: int in range(1, route.size()):
		var near: bool = covers.any(
			func(cover: Vector3) -> bool: return cover.distance_to(route[i]) <= reach
		)
		if near:
			run.clear()
			length = 0.0
			continue
		run.append(route[i])
		length += route[i - 1].distance_to(route[i])
		if length > worst.length:
			worst.length = length
			var middle: int = floori(run.size() * 0.5)
			worst.at = run[middle]
			worst.along = (route[i] - route[i - 1]).normalized()
	return worst


## How many separate ways, up to `wanted`, lead from a place to `radius` metres away.
func ways_out(from: Vector3, radius: float, wanted: int) -> int:
	if _astar.get_point_count() == 0:
		return 0
	for id: int in _astar.get_point_ids():
		_astar.set_point_disabled(id, _removed.has(id))
	var start: int = _astar.get_closest_point(from)
	var count: int = 0
	while count < wanted:
		var way: PackedVector3Array = _way_out(start, radius)
		if way.is_empty():
			break
		count += 1
		# Near the middle every way out meets, so only the outer part is claimed.
		for point: Vector3 in way:
			if _flat_distance(point, way[0]) > radius * 0.5:
				_close(point, way[0], radius * 0.5)
	return count


## The shortest open path from `start` to anywhere `radius` away across the ground.
func _way_out(start: int, radius: float) -> PackedVector3Array:
	var centre: Vector3 = _astar.get_point_position(start)
	var came: Dictionary[int, int] = {start: -1}
	var queue: Array[int] = [start]
	var head: int = 0
	while head < queue.size():
		var id: int = queue[head]
		head += 1
		if _flat_distance(_astar.get_point_position(id), centre) >= radius:
			var way: PackedVector3Array = PackedVector3Array()
			while id >= 0:
				way.append(_astar.get_point_position(id))
				id = came[id]
			way.reverse()
			return way
		for next: int in _astar.get_point_connections(id):
			if not came.has(next) and not _astar.is_point_disabled(next):
				came[next] = id
				queue.append(next)
	return PackedVector3Array()


## Closes the points beside `point`, except those within `keep` of `centre`.
func _close(point: Vector3, centre: Vector3, keep: float) -> void:
	var cell: Vector2i = Vector2i(floori(point.x), floori(point.z))
	for x: int in range(-APART, APART + 1):
		for z: int in range(-APART, APART + 1):
			for id: int in _columns.get(cell + Vector2i(x, z), PackedInt64Array()):
				if (
					absf(_astar.get_point_position(id).y - point.y) < 1.75
					and _flat_distance(_astar.get_point_position(id), centre) > keep
				):
					_astar.set_point_disabled(id, true)


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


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
					if (
						absf(_astar.get_point_position(id).y - point.y) < 1.75
						and not _near_end(_astar.get_point_position(id), route)
					):
						_astar.set_point_disabled(id, true)
	return claimed


static func _near_end(point: Vector3, route: PackedVector3Array) -> bool:
	return (
		point.distance_to(route[0]) < END_LENGTH
		or point.distance_to(route[route.size() - 1]) < END_LENGTH
	)


func sheltered_points() -> Dictionary:
	var result: Dictionary = {}
	for id: int in _sheltered:
		result[_astar.get_point_position(id)] = true
	return result
