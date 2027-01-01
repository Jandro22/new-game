class_name Transport
extends RefCounted
## Roads, river traffic and sea lanes between hubs, on the terrain's own grid. Trade is routed from
## the largest flow to the smallest, and each route makes its ground cheaper for the next, so trunk
## roads, feeders and bridges appear by themselves (gravity-ordered routing with reuse).
## Costs are in metres of flat road.

enum Mode { ROAD, RIVER, SEA }

const MAX_GRADE: float = 0.07
## Past this many times the usual grade no road is built at all.
const GRADE_WALL: float = 3.0
const SLOPE_COST: float = 3.0
const MARSH_COST: float = 0.8
const REUSE: float = 0.35
## Building a bridge, and what each square metre of river width adds.
const BRIDGE_BASE: float = 3000.0
const BRIDGE_WIDTH: float = 1.5
const BRIDGE_FLOW: float = 5.0
const NAVIGABLE_FLOW: float = 60.0
const RAPIDS_GRADE: float = 0.003
const DOWNSTREAM: float = 0.35
const UPSTREAM: float = 0.5
const SEA_LANE: float = 0.12
## Loading or unloading between land and water.
const PORT_COST: float = 20000.0
const TRADE_SIZE: float = 0.9
const TRADE_DISTANCE: float = 1.7
## Long-distance pairs routed on top of the neighbours.
const FAR_PAIRS: int = 30

var hubs: Array[Hub] = []
## Trade carried by each link. A link is the lower state times 16, plus its direction.
var flow: Dictionary[int, float] = {}

var _land: Terrain
var _count: int
## Each point twice: on land, then `_count` later on water.
var _cost: PackedFloat32Array = PackedFloat32Array()
var _from: PackedInt32Array = PackedInt32Array()
var _river: PackedByteArray = PackedByteArray()
var _heap_keys: PackedFloat32Array = PackedFloat32Array()
var _heap_states: PackedInt32Array = PackedInt32Array()


static func build(land: Terrain, places: Array[Hub]) -> Transport:
	var made: Transport = Transport.new()
	made._land = land
	made._count = land.heights.size()
	made.hubs = places
	made._river.resize(made._count)
	for id: int in made._count:
		made._river[id] = int(not land.is_sea(id) and land.discharge(id) >= BRIDGE_FLOW)
	for pair: Vector2i in made._pairs():
		made._ship(places[pair.x], places[pair.y])
	return made


## Trade between two hubs, by the gravity model.
static func trade(a: Hub, b: Hub) -> float:
	var apart: float = maxf(a.at.distance_to(b.at) / 1000.0, 1.0)
	return pow(a.people * b.people, TRADE_SIZE) / pow(apart, TRADE_DISTANCE)


## Every link in use: [from point, to point, mode, trade].
func links() -> Array[Array]:
	var found: Array[Array] = []
	for key: int in flow:
		@warning_ignore("integer_division")
		var state: int = key / 16
		var slot: int = key % 16
		if slot == 8:
			continue
		var step: Vector2i = Terrain.NEIGHBOURS[slot]
		var point: int = state % _count
		var other: int = point + step.x + step.y * _land.side
		var mode: Mode = Mode.ROAD
		if state >= _count:
			mode = Mode.SEA if _land.is_sea(point) or _land.is_sea(other) else Mode.RIVER
		found.append([point, other, mode, flow[key]])
	return found


## Neighbouring hubs (a Gabriel graph) and the largest long-distance pairs, most trade first.
func _pairs() -> Array[Vector2i]:
	var near: Array[Vector2i] = []
	var far: Array[Vector2i] = []
	for i: int in hubs.size():
		for j: int in range(i + 1, hubs.size()):
			var middle: Vector2 = (hubs[i].at + hubs[j].at) * 0.5
			var reach: float = hubs[i].at.distance_to(hubs[j].at) * 0.5
			var clear: bool = true
			for k: int in hubs.size():
				if k != i and k != j and hubs[k].at.distance_to(middle) < reach:
					clear = false
					break
			(near if clear else far).append(Vector2i(i, j))
	var busier: Callable = func(a: Vector2i, b: Vector2i) -> bool:
		return trade(hubs[a.x], hubs[a.y]) > trade(hubs[b.x], hubs[b.y])
	far.sort_custom(busier)
	near.append_array(far.slice(0, FAR_PAIRS))
	near.sort_custom(busier)
	return near


## Routes one pair's trade and adds it to every link on the way.
func _ship(a: Hub, b: Hub) -> void:
	var amount: float = trade(a, b)
	_search(a.point, b.point)
	var state: int = b.point
	while _from[state] >= 0:
		var before: int = _from[state]
		var key: int = _key(before, state)
		flow[key] = flow.get(key, 0.0) + amount
		state = before


## Cheapest way from one land point to another (Dijkstra, stopping at the goal).
func _search(start: int, goal: int) -> void:
	_cost.resize(_count * 2)
	_cost.fill(INF)
	_from.resize(_count * 2)
	_from.fill(-1)
	_heap_keys.clear()
	_heap_states.clear()
	_cost[start] = 0.0
	_push(0.0, start)
	while not _heap_states.is_empty():
		var key: float = _heap_keys[0]
		var state: int = _pop()
		if key > _cost[state]:
			continue
		if state == goal:
			return
		if state < _count:
			_expand_land(state)
		else:
			_expand_water(state - _count)


func _expand_land(point: int) -> void:
	var land: Terrain = _land
	var here: float = land.heights[point]
	var by_sea: bool = false
	for slot: int in 8:
		var step: Vector2i = Terrain.NEIGHBOURS[slot]
		var other: int = point + step.x + step.y * land.side
		if land.is_sea(other):
			by_sea = true
			continue
		var length: float = land.spacing * (1.0 if step.x == 0 or step.y == 0 else 1.41421)
		var steep: float = absf(land.heights[other] - here) / length / MAX_GRADE
		if steep > GRADE_WALL:
			continue
		var cost: float = length * (1.0 + SLOPE_COST * steep * steep)
		if land.rain[other] > 1.2 and steep < 0.03:
			cost += length * MARSH_COST
		var key: int = _key(point, other)
		var built: bool = flow.has(key)
		if built:
			cost = maxf(cost * REUSE, length * REUSE)
		elif _river[other] + _river[point] > 0 and not _follows(point, other):
			# Half a bridge at each bank, so that running along a river is free.
			cost += _half_bridge(point) + _half_bridge(other)
		_relax(point, other, cost)
	if by_sea or land.discharge(point) >= NAVIGABLE_FLOW:
		_relax(point, point + _count, PORT_COST)


func _expand_water(point: int) -> void:
	var land: Terrain = _land
	var sea: bool = land.is_sea(point)
	if not sea:
		_relax(point + _count, point, PORT_COST)
	var x: int = point % land.side
	@warning_ignore("integer_division")
	var y: int = point / land.side
	for slot: int in 8:
		var step: Vector2i = Terrain.NEIGHBOURS[slot]
		if x + step.x < 0 or x + step.x >= land.side or y + step.y < 0 or y + step.y >= land.side:
			continue
		var other: int = point + step.x + step.y * land.side
		var length: float = land.spacing * (1.0 if step.x == 0 or step.y == 0 else 1.41421)
		if sea or land.is_sea(other):
			# Open water, or the short hop between a harbour and the sea.
			_relax(point + _count, other + _count, length * SEA_LANE)
		elif land.receivers[point] == other and _navigable(point, length):
			_relax(point + _count, other + _count, length * DOWNSTREAM)
		elif land.receivers[other] == point and _navigable(other, length):
			_relax(point + _count, other + _count, length * UPSTREAM)


## Whether boats can use the river between a point and the one it drains to.
func _navigable(point: int, length: float) -> bool:
	var fall: float = _land.heights[point] - _land.heights[_land.receivers[point]]
	return _land.discharge(point) >= NAVIGABLE_FLOW and fall / length <= RAPIDS_GRADE


func _follows(a: int, b: int) -> bool:
	return _land.receivers[a] == b or _land.receivers[b] == a


func _half_bridge(point: int) -> float:
	if _river[point] == 0:
		return 0.0
	var width: float = _land.river_width(point)
	return (BRIDGE_BASE + BRIDGE_WIDTH * width * width) * 0.5


func _relax(from: int, to: int, cost: float) -> void:
	var total: float = _cost[from] + cost
	if total < _cost[to]:
		_cost[to] = total
		_from[to] = from
		_push(total, to)


## One number for a link, the same in both directions.
func _key(a: int, b: int) -> int:
	if absi(a - b) == _count:
		return mini(a, b) * 16 + 8
	var low: int = mini(a, b)
	var away: int = maxi(a, b) - low
	# The higher point lies east (1), or in the next row: west, below or east of it.
	var slot: int = 4 if away == 1 else 6 + away - _land.side
	return low * 16 + slot


func _push(key: float, state: int) -> void:
	var i: int = _heap_keys.size()
	_heap_keys.append(key)
	_heap_states.append(state)
	while i > 0:
		var up: int = (i - 1) >> 1
		if _heap_keys[up] <= key:
			break
		_heap_keys[i] = _heap_keys[up]
		_heap_states[i] = _heap_states[up]
		i = up
	_heap_keys[i] = key
	_heap_states[i] = state


func _pop() -> int:
	var top: int = _heap_states[0]
	var last: int = _heap_keys.size() - 1
	var key: float = _heap_keys[last]
	var state: int = _heap_states[last]
	_heap_keys.resize(last)
	_heap_states.resize(last)
	if last == 0:
		return top
	var i: int = 0
	while true:
		var child: int = i * 2 + 1
		if child >= last:
			break
		if child + 1 < last and _heap_keys[child + 1] < _heap_keys[child]:
			child += 1
		if _heap_keys[child] >= key:
			break
		_heap_keys[i] = _heap_keys[child]
		_heap_states[i] = _heap_states[child]
		i = child
	_heap_keys[i] = key
	_heap_states[i] = state
	return top
