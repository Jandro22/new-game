class_name Terrain
extends RefCounted
## Land shaped by uplift, rivers and creeping soil, on a square grid with sea around it:
##   dh/dt = U - K (PA)^m S + D lap(h)
## where P is rain carried in by a west wind, so mountains have a wet side and a dry one.
## Rivers are solved implicitly from the sea upward in one pass (FastScape, Braun & Willett 2013),
## and lakes spill over their lowest pass (a basin graph, after Cordonnier et al.). Soil creep is
## solved implicitly along rows, then columns. Heights and distances are in metres, time in years.

const AREA_POWER: float = 0.5
## How easily rock erodes, before geology makes it softer or harder.
const ERODIBILITY: float = 2.5e-6
const CREEP: float = 0.04
const UPLIFT: float = 4.2e-4
const STEP_YEARS: float = 100000.0
## The continent: 512 km across with points 2 km apart.
const WIDTH: float = 512000.0
const POINTS: int = 257
## Each doubling of the grid runs this many steps; coarse grids settle the large shapes cheaply.
const STEPS: Array[int] = [80, 40, 15]
const DETAIL_OCTAVES: int = 9
## The coarsest detail wave, in metres. Anything larger is the erosion model's business.
const DETAIL_WAVE: float = 1600.0
## Detail height on a slope of 1 in the hardest rock.
const DETAIL_HEIGHT: float = 900.0
## Rain in metres a year where the wind comes ashore.
const RAIN: float = 1.4
const SECONDS_A_YEAR: float = 3.156e7
const NEIGHBOURS: Array[Vector2i] = [
	Vector2i(-1, -1),
	Vector2i(0, -1),
	Vector2i(1, -1),
	Vector2i(-1, 0),
	Vector2i(1, 0),
	Vector2i(-1, 1),
	Vector2i(0, 1),
	Vector2i(1, 1),
]

## Points along each side.
var side: int
## Metres between points.
var spacing: float
var heights: PackedFloat32Array = PackedFloat32Array()
## Rock hardness from 0 to 1 at each point.
var hardness: PackedFloat32Array = PackedFloat32Array()
## Yearly rain at each point, in metres.
var rain: PackedFloat32Array = PackedFloat32Array()
## Rain draining through each point, in cubic metres a year.
var drainage: PackedFloat32Array = PackedFloat32Array()
## The point each point drains to. The sea drains to itself.
var receivers: PackedInt32Array = PackedInt32Array()
## Every point after the one it drains to.
var order: PackedInt32Array = PackedInt32Array()
## Flat ground for bases: [centre, radius, height].
var pads: Array[Array] = []

var uplift: PackedFloat32Array = PackedFloat32Array()
## The seed it was grown from.
var seed_value: int = 0

var _sea: PackedByteArray = PackedByteArray()
var _lengths: PackedFloat32Array = PackedFloat32Array()
var _detail: FastNoiseLite = FastNoiseLite.new()


## Grows a continent `width` metres across. `finest` is the final number of points along a side.
static func grow(from_seed: int, width: float = WIDTH, finest: int = POINTS) -> Terrain:
	var land: Terrain = Terrain.new()
	var coarse: int = maxi((finest - 1) >> (STEPS.size() - 1), 8) + 1
	land._start(from_seed, width, coarse)
	for level: int in STEPS.size():
		if level > 0:
			land._refine(from_seed, width, mini(land.side * 2 - 1, finest))
		for step: int in STEPS[level]:
			land.erode(STEP_YEARS)
	land.drain()
	return land


## One step of uplift, river cutting and soil creep.
func erode(years: float) -> void:
	drain()
	for id: int in order:
		var down: int = receivers[id]
		if down == id:
			continue
		var raised: float = heights[id] + uplift[id] * years
		var soft: float = ERODIBILITY * (1.6 - 1.2 * hardness[id])
		var cut: float = soft * years * pow(drainage[id], AREA_POWER) / _lengths[id]
		# The river can lower a point to its outlet but never below it. A lake bed just rises.
		if raised > heights[down]:
			raised = (raised + cut * heights[down]) / (1.0 + cut)
		heights[id] = raised
	_creep(years)


## Works out where every point drains and how much land drains through it.
func drain() -> void:
	_steepest()
	_spill()
	_sort()
	_blow_rain()
	drainage.resize(side * side)
	for id: int in drainage.size():
		drainage[id] = rain[id] * spacing * spacing
	for i: int in range(order.size() - 1, -1, -1):
		var id: int = order[i]
		if receivers[id] != id:
			drainage[receivers[id]] += drainage[id]


## Height of the ground, with detail finer than the grid and base pads levelled.
func height(at: Vector2) -> float:
	var ground: float = _sample(heights, at)
	if ground > 0.5:
		ground += _roughness(at, ground)
	for pad: Array in pads:
		var centre: Vector2 = pad[0]
		var radius: float = pad[1]
		var away: float = centre.distance_to(at)
		if away < radius * 2.0:
			ground = lerpf(pad[2], ground, smoothstep(radius, radius * 2.0, away))
	return ground


## Any per-point field (hardness, rain) between the points.
func field_at(field: PackedFloat32Array, at: Vector2) -> float:
	return _sample(field, at)


## The grid's slope, as rise over run.
func slope(at: Vector2) -> float:
	var across: float = _sample(heights, at + Vector2(spacing, 0.0))
	across -= _sample(heights, at - Vector2(spacing, 0.0))
	var along: float = _sample(heights, at + Vector2(0.0, spacing))
	along -= _sample(heights, at - Vector2(0.0, spacing))
	return Vector2(across, along).length() / (2.0 * spacing)


func flatten(centre: Vector2, radius: float) -> void:
	pads.append([centre, radius, maxf(_sample(heights, centre), 2.0)])


func is_sea(id: int) -> bool:
	return _sea[id] == 1


## River flow at a point, in cubic metres a second.
func discharge(id: int) -> float:
	return drainage[id] / SECONDS_A_YEAR


## River width in metres, from flow (Leopold and Maddock's hydraulic geometry).
func river_width(id: int) -> float:
	return 4.8 * sqrt(discharge(id))


func point_of(id: int) -> Vector2:
	@warning_ignore("integer_division")
	return (Vector2(id % side, id / side) - Vector2.ONE * (side - 1) * 0.5) * spacing


## Everything needed to bring this land back without growing it again.
func save() -> Dictionary:
	return {
		"seed": seed_value,
		"side": side,
		"spacing": spacing,
		"heights": heights,
		"hardness": hardness,
		"rain": rain,
		"drainage": drainage,
		"receivers": receivers,
		"order": order,
		"uplift": uplift,
		"sea": _sea,
	}


static func restore(data: Dictionary) -> Terrain:
	var land: Terrain = Terrain.new()
	land.side = data["side"]
	land.spacing = data["spacing"]
	land.heights = data["heights"]
	land.hardness = data["hardness"]
	land.rain = data["rain"]
	land.drainage = data["drainage"]
	land.receivers = data["receivers"]
	land.order = data["order"]
	land.uplift = data["uplift"]
	land._sea = data["sea"]
	land._seed_detail(data["seed"])
	return land


## The grid point nearest a place.
func point_at(at: Vector2) -> int:
	var cell: Vector2i = Vector2i((at / spacing + Vector2.ONE * (side - 1) * 0.5).round())
	return cell.x + cell.y * side


func _seed_detail(from_seed: int) -> void:
	seed_value = from_seed
	_detail.seed = from_seed + 7
	_detail.noise_type = FastNoiseLite.TYPE_SIMPLEX
	_detail.fractal_type = FastNoiseLite.FRACTAL_NONE
	_detail.frequency = 1.0


func _start(from_seed: int, width: float, points: int) -> void:
	side = points
	spacing = width / (points - 1)
	_geology(from_seed, width)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = from_seed
	heights.resize(side * side)
	for id: int in heights.size():
		heights[id] = 0.0 if is_sea(id) else rng.randf_range(0.1, 2.0)
	_seed_detail(from_seed)


## Doubles the grid, keeping the land's shape.
func _refine(from_seed: int, width: float, points: int) -> void:
	var finer: PackedFloat32Array = PackedFloat32Array()
	finer.resize(points * points)
	var step: float = width / (points - 1)
	for id: int in finer.size():
		@warning_ignore("integer_division")
		var at: Vector2 = Vector2(id % points, id / points) * step - Vector2.ONE * width * 0.5
		finer[id] = maxf(_sample(heights, at), 0.1)
	side = points
	spacing = step
	heights = finer
	_geology(from_seed, width)
	for id: int in heights.size():
		if is_sea(id):
			heights[id] = 0.0


## Uplift along a winding mountain belt, and bands of harder and softer rock.
func _geology(from_seed: int, width: float) -> void:
	var folds: FastNoiseLite = FastNoiseLite.new()
	folds.seed = from_seed
	folds.frequency = 1.4 / width
	folds.fractal_octaves = 3
	var rock: FastNoiseLite = FastNoiseLite.new()
	rock.seed = from_seed + 1
	rock.frequency = 4.0 / width
	rock.fractal_octaves = 3
	uplift.resize(side * side)
	hardness.resize(side * side)
	_sea.resize(side * side)
	for id: int in side * side:
		var at: Vector2 = point_of(id)
		var belt: float = 1.0 - absf(folds.get_noise_2dv(at)) * 2.5
		var coast: float = 1.0 - at.length() / (width * 0.46)
		coast += folds.get_noise_2dv(at * 2.0 + Vector2.ONE * width) * 0.35
		uplift[id] = UPLIFT * smoothstep(0.0, 0.35, coast) * (0.25 + 0.75 * clampf(belt, 0.0, 1.0))
		var x: int = id % side
		@warning_ignore("integer_division")
		var y: int = id / side
		var edge: bool = x == 0 or y == 0 or x == side - 1 or y == side - 1
		_sea[id] = int(edge or coast <= 0.0)
		hardness[id] = clampf(0.5 + rock.get_noise_2dv(at) * 1.2, 0.0, 1.0)
	_drain_ponds()


## Only water joined to the map's edge is sea. Low ground inland becomes land.
func _drain_ponds() -> void:
	var open: PackedByteArray = PackedByteArray()
	open.resize(side * side)
	open[0] = 1
	var queue: PackedInt32Array = PackedInt32Array([0])
	var head: int = 0
	while head < queue.size():
		var id: int = queue[head]
		head += 1
		var x: int = id % side
		for other: int in [
			id - side, id + side, id - 1 if x > 0 else -1, id + 1 if x < side - 1 else -1
		]:
			if other >= 0 and other < open.size() and open[other] == 0 and _sea[other] == 1:
				open[other] = 1
				queue.append(other)
	_sea = open


## Carries moisture east along each row. Air drops more of it where the ground makes it climb.
func _blow_rain() -> void:
	rain.resize(side * side)
	var keep: float = exp(-spacing / 900000.0)
	for y: int in side:
		var moisture: float = 1.0
		for x: int in side:
			var id: int = x + y * side
			if _sea[id] == 1:
				moisture = minf(moisture + spacing / 60000.0, 1.0)
				rain[id] = RAIN * moisture
				continue
			var climb: float = maxf(heights[id] - heights[id - 1], 0.0)
			rain[id] = RAIN * moisture * (0.55 + minf(climb / spacing * 30.0, 1.6)) + 0.05
			moisture *= keep * exp(-climb / 6000.0)
			# Wet ground and plants give some of it back.
			moisture = maxf(moisture, 0.35)


## Each point drains to its steepest lower neighbour. A pit or the sea drains to itself.
func _steepest() -> void:
	receivers.resize(side * side)
	_lengths.resize(side * side)
	var diagonal: float = spacing * sqrt(2.0)
	for id: int in side * side:
		receivers[id] = id
		_lengths[id] = spacing
		if is_sea(id):
			continue
		var best: float = 0.0
		for step: Vector2i in NEIGHBOURS:
			var other: int = id + step.x + step.y * side
			var away: float = diagonal if step.x != 0 and step.y != 0 else spacing
			var fall: float = (heights[id] - heights[other]) / away
			if fall > best:
				best = fall
				receivers[id] = other
				_lengths[id] = away


## Joins each closed basin to the next over its lowest pass, so all water reaches the sea.
func _spill() -> void:
	_sort()
	# Basin 0 is the sea and everything that already reaches it.
	var basin: PackedInt32Array = PackedInt32Array()
	basin.resize(side * side)
	var pits: PackedInt32Array = PackedInt32Array([-1])
	for id: int in order:
		if receivers[id] != id:
			basin[id] = basin[receivers[id]]
		elif not is_sea(id):
			basin[id] = pits.size()
			pits.append(id)
	if pits.size() == 1:
		return
	# The lowest pass between each pair of touching basins: [height, from, to].
	var passes: Dictionary[Vector2i, Array] = {}
	for id: int in side * side:
		if is_sea(id):
			continue
		for step: Vector2i in NEIGHBOURS:
			var other: int = id + step.x + step.y * side
			if basin[other] >= basin[id]:
				continue
			var pair: Vector2i = Vector2i(basin[other], basin[id])
			var level: float = maxf(heights[id], heights[other])
			if not passes.has(pair) or level < passes[pair][0]:
				passes[pair] = [level, other, id]
	_reroute(passes, basin, pits)


## Keeps the lowest passes that join every basin (a minimum spanning tree), then points each pit
## across its pass toward the sea.
func _reroute(
	passes: Dictionary[Vector2i, Array], basin: PackedInt32Array, pits: PackedInt32Array
) -> void:
	var ranked: Array[Array] = passes.values()
	ranked.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var group: PackedInt32Array = PackedInt32Array(range(pits.size()))
	var links: Array[Array] = []
	links.resize(pits.size())
	for crossing: Array in ranked:
		var a: int = basin[crossing[1]]
		var b: int = basin[crossing[2]]
		var root_a: int = _root(group, a)
		var root_b: int = _root(group, b)
		if root_a == root_b:
			continue
		group[root_a] = root_b
		links[a].append([b, crossing[1]])
		links[b].append([a, crossing[2]])
	var seen: PackedByteArray = PackedByteArray()
	seen.resize(pits.size())
	seen[0] = 1
	var queue: PackedInt32Array = PackedInt32Array([0])
	var head: int = 0
	while head < queue.size():
		var here: int = queue[head]
		head += 1
		for link: Array in links[here]:
			var next: int = link[0]
			if seen[next] == 0:
				seen[next] = 1
				receivers[pits[next]] = link[1]
				_lengths[pits[next]] = maxf(
					point_of(pits[next]).distance_to(point_of(link[1])), spacing
				)
				queue.append(next)


static func _root(group: PackedInt32Array, id: int) -> int:
	while group[id] != id:
		id = group[id]
	return id


## Orders points so that each comes after the one it drains to, in one pass.
func _sort() -> void:
	var count: int = side * side
	var waiting: PackedInt32Array = PackedInt32Array()
	waiting.resize(count)
	for id: int in count:
		if receivers[id] != id:
			waiting[receivers[id]] += 1
	order.resize(count)
	var last: int = count
	var head: int = count
	# Filled from the back: springs first, then whatever all its springs have reached.
	for id: int in count:
		if waiting[id] == 0:
			last -= 1
			order[last] = id
	while head > last:
		head -= 1
		var id: int = order[head]
		var down: int = receivers[id]
		if down != id:
			waiting[down] -= 1
			if waiting[down] == 0:
				last -= 1
				order[last] = down


## Soil creep, implicit along every row and then every column, so any time step is stable.
func _creep(years: float) -> void:
	var pull: float = CREEP * years / (spacing * spacing)
	for row: int in range(1, side - 1):
		_creep_line(row * side, 1, pull)
	for column: int in range(1, side - 1):
		_creep_line(column, side, pull)


## Solves one line of the grid by the Thomas algorithm. Its two ends stay where they are.
func _creep_line(first: int, step: int, pull: float) -> void:
	var upper: PackedFloat32Array = PackedFloat32Array()
	var value: PackedFloat32Array = PackedFloat32Array()
	upper.resize(side)
	value.resize(side)
	value[0] = heights[first]
	for i: int in range(1, side - 1):
		var pivot: float = 1.0 + 2.0 * pull + pull * upper[i - 1]
		upper[i] = -pull / pivot
		value[i] = (heights[first + i * step] + pull * value[i - 1]) / pivot
	var after: float = heights[first + (side - 1) * step]
	for i: int in range(side - 2, 0, -1):
		after = value[i] - upper[i] * after
		heights[first + i * step] = after


## Detail below the grid's reach. Each octave is scaled by what the larger ones made, so ridges get
## rougher and hollows stay smooth (a multifractal), and it grows with slope and hard rock.
func _roughness(at: Vector2, ground: float) -> float:
	var steep: float = minf(slope(at), 1.0)
	var rock: float = _sample(hardness, at)
	var strength: float = DETAIL_HEIGHT * (0.02 + steep) * (0.35 + 0.65 * rock)
	var total: float = 0.0
	var weight: float = 1.0
	var size: float = 0.5
	var wave: float = 1.0 / DETAIL_WAVE
	for octave: int in DETAIL_OCTAVES:
		var ridge: float = 1.0 - absf(_detail.get_noise_2dv(at * wave)) * 2.0
		total += ridge * size * weight
		weight = clampf(weight * (ridge + 0.5), 0.0, 1.0)
		size *= 0.5
		wave *= 2.0
	# Fades out at the shore, so the coastline stays where the grid put it.
	var river: float = 0.0
	if drainage.size() == heights.size() and not drainage.is_empty():
		river = smoothstep(
			Transport.BRIDGE_FLOW * 0.5,
			Transport.BRIDGE_FLOW * 2.0,
			_sample(drainage, at) / SECONDS_A_YEAR
		)
	return total * strength * smoothstep(0.5, 6.0, ground) * (1.0 - 0.8 * river)


func _sample(field: PackedFloat32Array, at: Vector2) -> float:
	var grid: Vector2 = at / spacing + Vector2.ONE * (side - 1) * 0.5
	grid = grid.clamp(Vector2.ZERO, Vector2.ONE * (side - 1.001))
	var cell: Vector2i = Vector2i(grid)
	var part: Vector2 = grid - Vector2(cell)
	var id: int = cell.x + cell.y * side
	return lerpf(
		lerpf(field[id], field[id + 1], part.x),
		lerpf(field[id + side], field[id + side + 1], part.x),
		part.y
	)
