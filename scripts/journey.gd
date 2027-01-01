class_name Journey
extends RefCounted
## A trip a soldier really makes, leg by leg, with the time each takes. Nobody skips any of it.

enum Means { LAND, SEA, AIR }
enum Ride { TRUCK, BOAT, SHIP, PLANE }

const MEANS_NAMES: Array[String] = ["land", "sea", "air"]
const RIDE_NAMES: Array[String] = ["truck", "river boat", "ship", "plane"]
const KMH: float = 1.0 / 3.6
## A loaded army truck on a main road and on a track. Hills slow it further.
const TRUNK_SPEED: float = 75.0 * KMH
const TRACK_SPEED: float = 45.0 * KMH
## River landing craft, and a troop ship at about 18 knots.
const BOAT_SPEED: float = 22.0 * KMH
const SHIP_SPEED: float = 33.0 * KMH
## A four-engined turboprop transport.
const PLANE_SPEED: float = 540.0 * KMH
## Boarding, loading and casting off, or boarding, taxiing and climbing out, in seconds.
const BOARD_SHIP: float = 1800.0
const BOARD_PLANE: float = 1500.0
## Going by sea or air, soldiers accept a much longer trip to spend less of it on the road.
const ROAD_DISLIKE: float = 4.0


## One stretch in one vehicle.
class Leg:
	extends RefCounted
	var ride: Ride
	## Terrain points passed, in order.
	var points: PackedInt32Array = PackedInt32Array()
	var length: float = 0.0
	## Seconds, including boarding.
	var time: float = 0.0


var legs: Array[Leg] = []


func time() -> float:
	return legs.reduce(func(sum: float, leg: Leg) -> float: return sum + leg.time, 0.0)


func length() -> float:
	return legs.reduce(func(sum: float, leg: Leg) -> float: return sum + leg.length, 0.0)


func describe() -> String:
	var parts: PackedStringArray = PackedStringArray()
	for leg: Leg in legs:
		parts.append("%s %.0f km %s" % [RIDE_NAMES[leg.ride], leg.length / 1000.0, clock(leg.time)])
	return ", ".join(parts)


static func clock(seconds: float) -> String:
	var minutes: int = roundi(seconds / 60.0)
	@warning_ignore("integer_division")
	return "%d:%02d" % [minutes / 60, minutes % 60]


## Finds the best journeys over one transport network.
class Planner:
	extends RefCounted

	var _land: Terrain
	var _count: int
	## By state: [next state, seconds, metres, ride]. States above `_count` are on the water.
	var _ways: Dictionary[int, Array] = {}
	var _airfields: Array[int] = []

	func _init(land: Terrain, transport: Transport, airfields: Array[int]) -> void:
		_land = land
		_count = land.heights.size()
		_airfields = airfields
		var links: Array[Array] = transport.links()
		var busiest: float = 1.0
		for link: Array in links:
			busiest = maxf(busiest, link[3])
		for link: Array in links:
			_add_link(link, busiest)
		for point: int in transport.landings():
			_ways.get_or_add(point, []).append([point + _count, BOARD_SHIP, 0.0, Ride.SHIP])
			_ways.get_or_add(point + _count, []).append([point, BOARD_SHIP * 0.5, 0.0, Ride.SHIP])

	## The quickest journey by the given means, or null if there is none.
	func plan(from: int, to: int, means: Means) -> Journey:
		var cost: Dictionary[int, float] = {from: 0.0}
		var came: Dictionary[int, Array] = {}
		var heap: MinHeap = MinHeap.new()
		heap.push(0.0, from)
		while not heap.is_empty():
			var state: int = heap.pop()
			if heap.key > cost[state]:
				continue
			if state == to:
				return _retrace(came, from, to)
			for way: Array in _from(state, means):
				var effort: float = way[1]
				if means != Means.LAND and way[3] == Ride.TRUCK:
					effort *= ROAD_DISLIKE
				var total: float = cost[state] + effort
				if total < cost.get(way[0], INF):
					cost[way[0]] = total
					came[way[0]] = [state, way]
					heap.push(total, way[0])
		return null

	## Every goal the given rides can reach from a state: [points, seconds since leaving, metres].
	## The way never leads through one goal to another when `stop` is set.
	func reach(
		from: int, rides: Array[Ride], goals: Dictionary[int, bool], stop: bool
	) -> Dictionary:
		var cost: Dictionary[int, float] = {from: 0.0}
		var metres: Dictionary[int, float] = {from: 0.0}
		var came: Dictionary[int, int] = {}
		var found: Dictionary[int, Array] = {}
		var heap: MinHeap = MinHeap.new()
		heap.push(0.0, from)
		while not heap.is_empty():
			var state: int = heap.pop()
			if heap.key > cost[state]:
				continue
			if state != from and goals.has(state):
				found[state] = []
				if stop:
					continue
			for way: Array in _ways.get(state, []):
				if way[2] == 0.0 or way[3] not in rides:
					continue
				var total: float = cost[state] + way[1]
				if total < cost.get(way[0], INF):
					cost[way[0]] = total
					metres[way[0]] = metres[state] + way[2]
					came[way[0]] = state
					heap.push(total, way[0])
		for goal: int in found:
			var points: PackedInt32Array = PackedInt32Array()
			var times: PackedFloat32Array = PackedFloat32Array()
			var state: int = goal
			while true:
				points.append(state % _count)
				times.append(cost[state])
				if state == from:
					break
				state = came[state]
			points.reverse()
			times.reverse()
			found[goal] = [points, times, metres[goal]]
		return found

	## The same place on the water, if there is a quay.
	func afloat(point: int) -> int:
		return point + _count

	func _add_link(link: Array, busiest: float) -> void:
		var a: int = link[0]
		var b: int = link[1]
		var apart: float = _land.point_of(a).distance_to(_land.point_of(b))
		if link[2] == Transport.Mode.ROAD:
			var main: float = clampf(1.0 + log(link[3] / busiest) / 7.0, 0.0, 1.0)
			var grade: float = absf(_land.heights[a] - _land.heights[b]) / apart
			var speed: float = lerpf(TRACK_SPEED, TRUNK_SPEED, main) / (1.0 + grade * 8.0)
			_join(a, b, apart, speed, Ride.TRUCK)
		elif link[2] == Transport.Mode.RIVER:
			_join(a + _count, b + _count, apart, BOAT_SPEED, Ride.BOAT)
		else:
			_join(a + _count, b + _count, apart, SHIP_SPEED, Ride.SHIP)

	func _join(a: int, b: int, apart: float, speed: float, ride: Ride) -> void:
		_ways.get_or_add(a, []).append([b, apart / speed, apart, ride])
		_ways.get_or_add(b, []).append([a, apart / speed, apart, ride])

	func _from(state: int, means: Means) -> Array:
		var found: Array = _ways.get(state, [])
		if means != Means.SEA:
			found = found.filter(func(way: Array) -> bool: return way[3] == Ride.TRUCK)
		if means == Means.AIR and state in _airfields:
			for field: int in _airfields:
				if field != state:
					var apart: float = _land.point_of(state).distance_to(_land.point_of(field))
					found.append([field, BOARD_PLANE + apart / PLANE_SPEED, apart, Ride.PLANE])
		return found

	## Joins single steps into legs, one for each vehicle boarded.
	func _retrace(came: Dictionary[int, Array], from: int, to: int) -> Journey:
		var steps: Array[Array] = []
		var state: int = to
		while state != from:
			var step: Array = came[state]
			steps.push_front([step[0], step[1]])
			state = step[0]
		var made: Journey = Journey.new()
		var leg: Leg = null
		for step: Array in steps:
			var way: Array = step[1]
			var ride: Ride = way[3]
			# A river boat and a ship board at the same quay, so the wait counts toward either.
			var waiting: bool = way[2] == 0.0
			if leg == null or (leg.ride != ride and not waiting) or ride == Ride.PLANE:
				if leg != null and leg.length == 0.0:
					leg.ride = ride
				else:
					leg = Leg.new()
					leg.ride = ride
					leg.points.append(step[0] % _count)
					made.legs.append(leg)
			elif waiting and way[0] >= _count:
				leg = Leg.new()
				leg.ride = ride
				leg.points.append(step[0] % _count)
				made.legs.append(leg)
			leg.points.append(int(way[0]) % _count)
			leg.time += way[1]
			leg.length += way[2]
		return made
