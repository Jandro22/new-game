class_name SupplyNet
extends RefCounted
## The physical network that never changes: every direct trip between landing zones and bases, by
## each kind of vehicle. Who may use a trip is the war's business (see War).

## How far a base can threaten what passes, in metres. The threat fades with distance.
const THREAT_REACH: float = 25000.0
## A ridge between hides the road; a pass or a river crossing leaves no way round.
const MASKED: float = 0.4
const PASS: float = 1.4
const CROSSING: float = 1.25
## A stretch this close to water counts as a crossing.
const CROSSING_NEAR: float = 40.0
## Metres either side of a road that ground must rise to make it a pass.
const PASS_SIDE: float = 400.0
const PASS_RISE: float = 60.0
## A tactical transport's range with a full load. It is longer than the continent is wide.
const AIR_RANGE: float = 1800000.0


## One direct trip.
class Trip:
	extends RefCounted
	var from: int
	var to: int
	var mode: Journey.Ride
	var metres: float = 0.0
	## Total metres climbed on the way, which costs trucks fuel.
	var climb: float = 0.0
	var path: PackedVector2Array = PackedVector2Array()
	## Seconds since leaving, for each place on the path.
	var times: PackedFloat32Array = PackedFloat32Array()
	## Nodes that could threaten it, each from 0 to 1.
	var near: Dictionary[int, float] = {}

	func seconds() -> float:
		return times[-1]

	## Where a vehicle is this long after leaving.
	func where(since: float) -> Vector2:
		if since >= times[-1]:
			return path[-1]
		var i: int = maxi(times.bsearch(since), 1)
		return path[i - 1].lerp(path[i], inverse_lerp(times[i - 1], times[i], maxf(since, 0.0)))

	## The way back from the place reached after `since` seconds.
	func back(since: float) -> Trip:
		var made: Trip = Trip.new()
		made.from = to
		made.to = from
		made.mode = mode
		made.near = near
		var gone: float = clampf(since, 0.01, seconds())
		made.path.append(where(gone))
		made.times.append(0.0)
		for i: int in range(times.size() - 1, -1, -1):
			if times[i] < gone:
				made.path.append(path[i])
				made.times.append(gone - times[i])
		made.metres = metres * gone / seconds()
		made.climb = climb * gone / seconds()
		return made


## Landing zones first, then bases.
var nodes: Array[Hub] = []
## Theatre.Type of each node, or -1 for a landing zone.
var types: Array[int] = []
## By mode, then by node: the trips leaving it.
var trips: Array[Array] = []


static func build(continent: Continent) -> SupplyNet:
	var net: SupplyNet = SupplyNet.new()
	for hub: Hub in continent.theatre.landings:
		net.nodes.append(hub)
		net.types.append(-1)
	for site: Theatre.Site in continent.theatre.sites:
		net.nodes.append(site.hub)
		net.types.append(site.type)
	for mode: int in Journey.Ride.size():
		var by_node: Array = []
		for node: int in net.nodes.size():
			by_node.append([] as Array[Trip])
		net.trips.append(by_node)
	net._add_surface(continent, Journey.Ride.TRUCK, [Journey.Ride.TRUCK])
	net._add_surface(continent, Journey.Ride.BOAT, [Journey.Ride.BOAT, Journey.Ride.SHIP])
	net._add_surface(continent, Journey.Ride.SHIP, [Journey.Ride.SHIP])
	net._add_air()
	return net


func has_road(node: int) -> bool:
	return not trips[Journey.Ride.TRUCK][node].is_empty()


## The vehicles a faction starts with, by mode.
func fleet_of(faction: int) -> Array[int]:
	return War.FLEET if has_road(faction) else War.SEA_FLEET


func is_airfield(node: int) -> bool:
	return types[node] == -1 or types[node] == Theatre.Type.AIRFIELD


func name_of(node: int) -> String:
	if types[node] == -1:
		return Theatre.NAMES[node] + " landing zone"
	return "%s %d" % [Theatre.TYPE_NAMES[types[node]], node]


## Roads stop at every node, so that holding one matters. Ships may sail past a harbour.
func _add_surface(continent: Continent, mode: Journey.Ride, rides: Array[Journey.Ride]) -> void:
	var road: bool = mode == Journey.Ride.TRUCK
	var rivers: Rivers = Rivers.on(continent.land) if road else null
	var goals: Dictionary[int, bool] = {}
	var node_at: Dictionary[int, int] = {}
	for node: int in nodes.size():
		var state: int = nodes[node].point
		state = state if road else continent.planner.afloat(state)
		goals[state] = true
		node_at[state] = node
	for state: int in goals:
		var found: Dictionary = continent.planner.reach(state, rides, goals, road)
		for goal: int in found:
			var trip: Trip = Trip.new()
			trip.from = node_at[state]
			trip.to = node_at[goal]
			trip.mode = mode
			trip.times = found[goal][1]
			trip.metres = found[goal][2]
			var before: float = INF
			for point: int in found[goal][0]:
				trip.path.append(continent.land.point_of(point))
				trip.climb += maxf(continent.land.heights[point] - before, 0.0)
				before = continent.land.heights[point]
			_find_threats(trip, continent.land, rivers)
			trips[mode][trip.from].append(trip)


func _add_air() -> void:
	for a: int in nodes.size():
		for b: int in nodes.size():
			if a == b or not is_airfield(a) or not is_airfield(b):
				continue
			var trip: Trip = fly(nodes[a].at, nodes[b].at)
			trip.from = a
			trip.to = b
			if trip.metres <= AIR_RANGE:
				_find_threats(trip)
				trips[Journey.Ride.PLANE][a].append(trip)


static func fly(from: Vector2, to: Vector2) -> Trip:
	var trip: Trip = Trip.new()
	trip.mode = Journey.Ride.PLANE
	trip.metres = maxf(from.distance_to(to), 1.0)
	trip.path = PackedVector2Array([from, to])
	trip.times = PackedFloat32Array([0.0, trip.metres / Journey.PLANE_SPEED])
	return trip


## Without `land`, as for aircraft, only distance counts.
func _find_threats(trip: Trip, land: Terrain = null, rivers: Rivers = null) -> void:
	for node: int in nodes.size():
		if node == trip.from or node == trip.to:
			continue
		var at: Vector2 = nodes[node].at
		var least: float = INF
		var nearest: Vector2 = at
		var along: Vector2 = Vector2.RIGHT
		for i: int in trip.path.size() - 1:
			var close: Vector2 = Geometry2D.get_closest_point_to_segment(
				at, trip.path[i], trip.path[i + 1]
			)
			if close.distance_to(at) < least:
				least = close.distance_to(at)
				nearest = close
				along = (trip.path[i + 1] - trip.path[i]).normalized()
		if least < THREAT_REACH * 3.0:
			var weight: float = exp(-least / THREAT_REACH)
			if land != null and trip.mode == Journey.Ride.TRUCK:
				weight *= _ground(land, at, nearest, along)
				if rivers != null and rivers.edge(nearest).x < CROSSING_NEAR:
					weight *= CROSSING
			trip.near[node] = weight


## How the ground between a base and a stretch of road changes what it can do there.
static func _ground(land: Terrain, from: Vector2, road: Vector2, along: Vector2) -> float:
	var weight: float = 1.0
	var eye: float = land.height(from) + 12.0
	var seen: float = land.height(road) + 2.0
	for i: int in range(1, 12):
		var t: float = i / 12.0
		if land.height(from.lerp(road, t)) > lerpf(eye, seen, t):
			weight = MASKED
			break
	var side: Vector2 = along.orthogonal() * PASS_SIDE
	var floor_height: float = land.height(road) + PASS_RISE
	if land.height(road + side) > floor_height and land.height(road - side) > floor_height:
		weight *= PASS
	return weight
