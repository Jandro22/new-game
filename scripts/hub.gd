class_name Hub
extends RefCounted
## A place people settled for a reason the land gives: a harbour, a river meeting, a pass, a mine.

enum Kind { PORT, RIVER_TOWN, PASS, MINE, FARM_TOWN }

const KIND_NAMES: Array[String] = ["port", "river town", "pass", "mine", "farm town"]
## How many capitals, regional centres and towns, and how many grid points lie between them.
const COUNTS: Array[int] = [4, 10, 28]
const SPACING: Array[float] = [60.0, 30.0, 14.0]
const LARGEST_CITY: float = 900000.0
## Farmland this many points away still feeds a hub.
const FARM_REACH: int = 8
## River flow, in cubic metres a second, that makes a stream count.
const ARM_FLOW: float = 12.0

## Grid point on the terrain.
var point: int
var at: Vector2
var kind: Kind
## 1 capital, 2 regional centre, 3 town.
var tier: int = 3
var people: float = 0.0


## Chooses hubs on a terrain, best sites first, with larger ones kept farther apart (weighted
## Poisson-disk sampling), and sizes them by Zipf's law and the farmland around them.
static func settle(land: Terrain) -> Array[Hub]:
	var farms: PackedFloat32Array = farmland(land)
	var around: PackedFloat32Array = _gather(land, farms, FARM_REACH)
	var sites: Array[Hub] = []
	var scores: Dictionary[Hub, float] = {}
	var busiest: float = 0.0
	for id: int in land.heights.size():
		busiest = maxf(busiest, around[id])
	var passes: Dictionary[int, float] = _passes(land)
	for id: int in land.heights.size():
		if land.is_sea(id):
			continue
		var site: Hub = Hub.new()
		site.point = id
		site.at = land.point_of(id)
		var draw: float = site._judge(land, passes) + around[id] / maxf(busiest, 0.001)
		sites.append(site)
		scores[site] = draw
	sites.sort_custom(func(a: Hub, b: Hub) -> bool: return scores[a] > scores[b])
	var chosen: Array[Hub] = []
	for tier: int in COUNTS.size():
		var wanted: int = chosen.size() + COUNTS[tier]
		for site: Hub in sites:
			if chosen.size() == wanted:
				break
			var apart: float = land.spacing * SPACING[tier]
			if chosen.all(func(other: Hub) -> bool: return other.at.distance_to(site.at) >= apart):
				site.tier = tier + 1
				chosen.append(site)
	for i: int in chosen.size():
		var fed: float = 0.5 + around[chosen[i].point] / maxf(busiest, 0.001)
		chosen[i].people = LARGEST_CITY / (i + 1.0) * fed
	return chosen


## How many people a point can feed, from 0 to 1: flat, low, watered, and not under a river.
static func farmland(land: Terrain) -> PackedFloat32Array:
	var found: PackedFloat32Array = PackedFloat32Array()
	found.resize(land.heights.size())
	for id: int in found.size():
		if land.is_sea(id):
			continue
		var flat: float = clampf(1.0 - land.slope(land.point_of(id)) / 0.06, 0.0, 1.0)
		var low: float = clampf(1.0 - land.heights[id] / 1500.0, 0.0, 1.0)
		var wet: float = exp(-pow((land.rain[id] - 0.9) / 0.5, 2.0))
		# Rivers spread rich soil beside them, but a very large one floods its own point.
		var silt: float = 1.0 + minf(land.discharge(id) / 20.0, 1.0)
		var flood: float = clampf(land.discharge(id) / 400.0, 0.0, 0.8)
		found[id] = flat * low * wet * silt * (1.0 - flood) * 0.5
	return found


## Sets the kind that suits this point best and returns how good it is.
func _judge(land: Terrain, passes: Dictionary[int, float]) -> float:
	var flow: float = land.discharge(point)
	var coast: bool = false
	var arms: int = 0
	for step: Vector2i in Terrain.NEIGHBOURS:
		var other: int = point + step.x + step.y * land.side
		coast = coast or land.is_sea(other)
		if land.receivers[other] == point and land.discharge(other) > ARM_FLOW:
			arms += 1
	var flat: float = clampf(1.0 - land.slope(at) / 0.08, 0.0, 1.0)
	var draws: Dictionary[Kind, float] = {
		Kind.PORT: (0.5 + minf(flow / 150.0, 1.5)) * flat if coast else 0.0,
		Kind.RIVER_TOWN: (0.5 + minf(flow / 200.0, 1.0)) * flat if arms >= 2 else 0.0,
		Kind.PASS: passes.get(point, 0.0),
		Kind.MINE: _ore(land),
		Kind.FARM_TOWN: 0.25 * flat,
	}
	kind = Kind.FARM_TOWN
	for option: Kind in draws:
		if draws[option] > draws[kind]:
			kind = option
	return draws[kind]


## Hard rock pushed up fast, where deep ore comes to the surface.
func _ore(land: Terrain) -> float:
	var lifted: float = minf(land.uplift[point] / Terrain.UPLIFT, 1.0)
	return 1.3 * smoothstep(0.75, 1.0, land.hardness[point]) * smoothstep(0.6, 1.0, lifted)


## The lowest crossing between each pair of large neighbouring river basins, scored by their size.
static func _passes(land: Terrain) -> Dictionary[int, float]:
	var outlet: PackedInt32Array = PackedInt32Array()
	outlet.resize(land.heights.size())
	for id: int in land.order:
		outlet[id] = id if land.receivers[id] == id else outlet[land.receivers[id]]
	var lowest: Dictionary[Vector2i, int] = {}
	for id: int in land.heights.size():
		if land.is_sea(id):
			continue
		for other: int in [id + 1, id + land.side]:
			if land.is_sea(other) or outlet[other] == outlet[id]:
				continue
			var a: int = mini(outlet[id], outlet[other])
			var pair: Vector2i = Vector2i(a, maxi(outlet[id], outlet[other]))
			if not lowest.has(pair) or land.heights[id] < land.heights[lowest[pair]]:
				lowest[pair] = id
	var found: Dictionary[int, float] = {}
	for pair: Vector2i in lowest:
		var smaller: float = minf(land.discharge(pair.x), land.discharge(pair.y))
		# Only a pass over real mountains is worth a town.
		if land.heights[lowest[pair]] > 250.0 and smaller > ARM_FLOW:
			found[lowest[pair]] = 0.7 + minf(smaller / 200.0, 0.5)
	return found


## Mean of a field over a square `reach` points to each side, in one pass each way.
static func _gather(land: Terrain, field: PackedFloat32Array, reach: int) -> PackedFloat32Array:
	var result: PackedFloat32Array = field
	for along: int in [1, land.side]:
		var across: int = land.side if along == 1 else 1
		var next: PackedFloat32Array = PackedFloat32Array()
		next.resize(result.size())
		for line: int in land.side:
			var total: float = 0.0
			for i: int in land.side + reach:
				if i < land.side:
					total += result[line * across + i * along]
				if i > 2 * reach:
					total -= result[line * across + (i - 2 * reach - 1) * along]
				if i >= reach:
					next[line * across + (i - reach) * along] = total / (2 * reach + 1)
		result = next
	return result
