class_name WarAudit
extends RefCounted
## Measures whether a map is fair: what each faction can carry to the middle, how easily that is
## cut, which airfields matter most, and how quickly each gets going.

const PASSES: int = 240
const QUICK_PASSES: int = 60
## How hard each pass avoids what earlier ones used.
const STEP: float = 0.15
const CENTRE_BASES: int = 5
## A patrol closes the water within this distance.
const PATROL: float = 30000.0
const CUT: float = 0.2
const MOST_CUTS: int = 5

var net: SupplyNet
## Bases nearest the middle of the map.
var centre: Array[int] = []
## Every trip goods could take. See _open_hops.
var _hops: Array[Array] = []


static func of(on: SupplyNet) -> WarAudit:
	var audit: WarAudit = WarAudit.new()
	audit.net = on
	var middle: Vector2 = Vector2.ZERO
	var inland: Array[int] = []
	for node: int in range(Theatre.FACTIONS, on.nodes.size()):
		middle += on.nodes[node].at / (on.nodes.size() - Theatre.FACTIONS)
		inland.append(node)
	inland.sort_custom(
		func(a: int, b: int) -> bool:
			return on.nodes[a].at.distance_to(middle) < on.nodes[b].at.distance_to(middle)
	)
	audit.centre = inland.slice(0, CENTRE_BASES)
	return audit


## Tonnes an hour a faction could carry to the middle for good, if it held the whole map. This is a
## packing problem: routes share vehicles and bays. Each pass sends a little by the cheapest route,
## then raises the price of whatever that used (multiplicative weights).
## `closed` are nodes it lacks and `patrols` are patches of water it cannot cross.
func sustained(
	faction: int, closed: Array[int] = [], patrols: Array[Vector2] = [], passes: int = PASSES
) -> float:
	return _solve(faction, closed, patrols, passes)["flow"]


## The fewest losses that cut a faction's flow to the middle by 80%, found by always taking the
## worst one next. The true number may be lower, never higher.
func cuts(faction: int) -> Array[String]:
	var closed: Array[int] = []
	var patrols: Array[Vector2] = []
	var names: Array[String] = []
	var whole: Dictionary = _solve(faction, closed, patrols, QUICK_PASSES)
	var left: Dictionary = whole
	while left["flow"] > whole["flow"] * CUT and names.size() < MOST_CUTS:
		var best: Dictionary = {}
		var best_node: int = -1
		var best_patrol: Vector2 = Vector2.INF
		for node: int in left["busiest"]:
			var with_node: Array[int] = closed.duplicate()
			with_node.append(node)
			var result: Dictionary = _solve(faction, with_node, patrols, QUICK_PASSES)
			if best.is_empty() or result["flow"] < best["flow"]:
				best = result
				best_node = node
		for at: Vector2 in left["waters"]:
			var with_patrol: Array[Vector2] = patrols.duplicate()
			with_patrol.append(at)
			var result: Dictionary = _solve(faction, closed, with_patrol, QUICK_PASSES)
			if best.is_empty() or result["flow"] < best["flow"]:
				best = result
				best_node = -1
				best_patrol = at
		if best.is_empty():
			break
		if best_node >= 0:
			closed.append(best_node)
			names.append(net.name_of(best_node))
		else:
			patrols.append(best_patrol)
			names.append(
				"sea patrol at %.0f, %.0f km" % [best_patrol.x / 1000, best_patrol.y / 1000]
			)
		names[-1] += " (%.0f%% left)" % (100.0 * best["flow"] / whole["flow"])
		left = best
	if left["flow"] > whole["flow"] * CUT:
		names.append("still not cut")
	return names


## For each airfield: how many times longer the average delivery takes a faction without it.
func airfield_worth(faction: int) -> Dictionary[int, float]:
	var found: Dictionary[int, float] = {}
	var usual: float = _mean_time(faction, -1)
	for node: int in range(Theatre.FACTIONS, net.nodes.size()):
		if net.types[node] == Theatre.Type.AIRFIELD:
			found[node] = _mean_time(faction, node) / usual
	return found


## Mean quickest delivery from the landing zone to every base. One that is cut off counts as 48 h.
func _mean_time(faction: int, without: int) -> float:
	var closed: Array[int] = [without]
	var hops: Array[Array] = _open_hops(closed, [])
	var price: Callable = func(hop: Array) -> float: return hop[2]
	var found: Dictionary = _cheapest(faction, hops, price)
	var total: float = 0.0
	for node: int in range(Theatre.FACTIONS, net.nodes.size()):
		if node != without:
			total += minf(found["cost"][node], 2.0 * War.DAY)
	return total / (net.nodes.size() - Theatre.FACTIONS - int(without >= 0))


func _solve(faction: int, closed: Array[int], patrols: Array[Vector2], passes: int) -> Dictionary:
	var hops: Array[Array] = _open_hops(closed, patrols)
	var fleet: Array[int] = net.fleet_of(faction)
	# Resources: each mode's vehicles, then the bays of each node by mode.
	var price: PackedFloat64Array = PackedFloat64Array()
	var used: PackedFloat64Array = PackedFloat64Array()
	price.resize(4 + net.nodes.size() * 4)
	price.fill(1.0)
	used.resize(price.size())
	var cost: Callable = func(hop: Array) -> float:
		return (
			hop[4] / fleet[hop[3]] * price[hop[3]]
			+ hop[5] * price[4 + hop[0] * 4 + hop[3]]
			+ hop[6] * price[4 + hop[1] * 4 + hop[3]]
		)
	var sent: float = 0.0
	var through: Dictionary[int, float] = {}
	var waters: Array[Vector2] = []
	for i: int in passes:
		var found: Dictionary = _cheapest(faction, hops, cost)
		var goal: int = -1
		for node: int in centre:
			if goal == -1 or found["cost"][node] < found["cost"][goal]:
				goal = node
		if found["cost"][goal] == INF:
			break
		var way: Array[Array] = []
		while goal != faction:
			way.append(found["came"][goal])
			goal = way[-1][0]
		var load: Dictionary[int, float] = {}
		for hop: Array in way:
			load[hop[3]] = load.get(hop[3], 0.0) + hop[4] / fleet[hop[3]]
			for end: int in 2:
				var bay: int = 4 + hop[end] * 4 + hop[3]
				load[bay] = load.get(bay, 0.0) + hop[5 + end]
		var heaviest: float = load.values().max()
		sent += 1.0 / heaviest
		for resource: int in load:
			used[resource] += load[resource] / heaviest
			price[resource] *= 1.0 + STEP * load[resource] / heaviest
		for hop: Array in way:
			if hop[1] not in centre:
				through[hop[1]] = through.get(hop[1], 0.0) + 1.0 / heaviest
			if hop[3] in [Journey.Ride.BOAT, Journey.Ride.SHIP]:
				for share: float in [0.15, 0.5, 0.85]:
					var at: Vector2 = hop[7][0].where(hop[2] * share)
					if waters.all(func(o: Vector2) -> bool: return o.distance_to(at) > PATROL):
						waters.append(at)
	var busiest: float = 0.0
	for amount: float in used:
		busiest = maxf(busiest, amount)
	var ranked: Array = through.keys()
	ranked.sort_custom(func(a: int, b: int) -> bool: return through[a] > through[b])
	return {
		"flow": sent / busiest if busiest > 0.0 else 0.0,
		"busiest": ranked.slice(0, 5),
		"waters": waters.slice(0, 5),
	}


## Every open hop: [from, to, seconds, mode, vehicles a tonne an hour needs, bays it needs at each
## end, trips].
func _open_hops(closed: Array[int], patrols: Array[Vector2]) -> Array[Array]:
	if _hops.is_empty():
		_list_hops()
	return _hops.filter(
		func(hop: Array) -> bool:
			for trip: SupplyNet.Trip in hop[7]:
				if trip.from in closed or trip.to in closed:
					return false
				if hop[3] in [Journey.Ride.BOAT, Journey.Ride.SHIP]:
					for at: Vector2 in patrols:
						for place: Vector2 in trip.path:
							if place.distance_to(at) < PATROL:
								return false
			return true
	)


func _list_hops() -> void:
	for mode: int in War.PAYLOAD.size():
		for from: int in net.nodes.size():
			# Goods change vehicles only where there is room for it.
			if net.types[from] in [Theatre.Type.FORT, Theatre.Type.URBAN]:
				continue
			for trip: SupplyNet.Trip in net.trips[mode][from]:
				_list_hop(mode, trip)


func _list_hop(mode: int, trip: SupplyNet.Trip) -> void:
	var from_bays: int = War.BAYS[net.types[trip.from] + 1][mode]
	var to_bays: int = War.BAYS[net.types[trip.to] + 1][mode]
	if from_bays == 0 or to_bays == 0 or trip.to < Theatre.FACTIONS:
		return
	var rate: float = War.HANDLING[mode]
	var cycle: float = 2.0 * trip.seconds() / War.HOUR + 2.0 * War.PAYLOAD[mode] / rate
	var fleet: float = cycle / War.PAYLOAD[mode]
	var at: Array[SupplyNet.Trip] = [trip]
	_hops.append(
		[
			trip.from,
			trip.to,
			trip.seconds(),
			mode,
			fleet,
			1.0 / rate / from_bays,
			1.0 / rate / to_bays,
			at
		]
	)


func _cheapest(from: int, hops: Array[Array], price: Callable) -> Dictionary:
	var leaving: Dictionary[int, Array] = {}
	for hop: Array in hops:
		leaving.get_or_add(hop[0], []).append(hop)
	var cost: PackedFloat64Array = PackedFloat64Array()
	cost.resize(net.nodes.size())
	cost.fill(INF)
	cost[from] = 0.0
	var came: Dictionary[int, Array] = {}
	var heap: MinHeap = MinHeap.new()
	heap.push(0.0, from)
	while not heap.is_empty():
		var node: int = heap.pop()
		if heap.key > cost[node]:
			continue
		for hop: Array in leaving.get(node, []):
			var total: float = cost[node] + price.call(hop)
			if total < cost[hop[1]]:
				cost[hop[1]] = total
				came[hop[1]] = hop
				heap.push(total, hop[1])
	return {"cost": cost, "came": came}
