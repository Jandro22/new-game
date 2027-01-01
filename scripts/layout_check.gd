class_name LayoutCheck
extends RefCounted
## Measures a built layout against docs/base-design.md. Errors are broken; warnings are off target.

const EYE: float = 1.65
const CHEST: float = 1.3
const CROUCHED: float = 1.1
const SIGHT_SPACING: int = 3
## Pairs of sight spots grow with the square of their number, so large layouts are thinned to this.
const MAX_PAIRED: int = 900
## Run times in seconds for a test field, an attacker and a defender.
const RUN_ANY: Vector2 = Vector2(8.0, 25.0)
const RUN_ATTACK: Vector2 = Vector2(20.0, 40.0)
const RUN_DEFEND: Vector2 = Vector2(8.0, 15.0)
const MAX_COVER_GAP: float = 8.0
const BROKEN_COVER_GAP: float = 16.0
## Stretches longer than this are offered to the solver, which leaves it some slack.
const BARE: float = 13.0
const COVER_REACH: float = 3.0
const MAX_SIGHTLINE: float = 60.0
## A base may keep a few deliberate long lanes, up to this length.
const MAX_LANE: float = 90.0
const MAX_LANES: int = 3
## Long lines inside one strip this wide are the same lane.
const LANE_WIDTH: float = 10.0
## Enemies closer than this to a spawn are inside it, not firing into it.
const SPAWN_ZONE: float = 16.0
const SPAWN_EXITS: int = 3
## Ways into an objective are counted from this far out.
const ENTRY_RADIUS: float = 12.0
const ENTRIES: int = 4
const OBJECTIVES: int = 2
const FULL_HEIGHT: float = 2.5
const FULL_SHARE: float = 0.4
const BASE_SPAN: float = 140.0
## An overlook sees this share of the field and is seen from less than half as much.
const OVERLOOK_SHARE: float = 0.2

## The measurements, one line each.
var interest := preload("res://scripts/layout_interest.gd").new()
var lines: Array[String] = []
var errors: Array[String] = []
var warnings: Array[String] = []

## The routes by objective and team, as "name team".
var found: Dictionary[String, Array] = {}
## For the solver: the worst cover gap on any route, and how many routes are short of the target.
var worst_gap: RouteGrid.Gap = RouteGrid.Gap.new()
var missing_routes: int = 0
## Every open line near or over the limit and every line into a spawn, as pairs of eye positions.
var long_lines: Array[PackedVector3Array] = []
## The lanes over the limit, each as its longest line.
var lanes: Array[PackedVector3Array] = []
## Stretches of route with too little cover.
var bare: Array[PackedVector3Array] = []
## Where routes could not be parted.
var pinches: Array[Vector2] = []
## The defender's run to each objective over the straight distance.
var detours: Dictionary = {}

## What the measurements found, for drawing. Routes are indexed by team.
var routes: Array[Array] = [[], []]
var firing_points: Array[Vector3] = []
var covers: Array[Vector3] = []
## Both ends of the longest sightline.
var sightline: Array[Vector3] = []
var deck_views: Array[Vector3] = []
var transfer := PackedVector3Array()
var overlooks: Array[Vector3] = []
## Spots that can fire into each team's spawn.
var exposed: Array[Array] = [[], []]

## The walking grid, which the solver reuses to try things before they are built.
var grid: RouteGrid = RouteGrid.new()

var _entries: Array[int] = []
var _visibility := Vector2.ZERO
var _world: Skirmish
## Floor points spread out, for sight measurements.
var _spots: Array[Vector3] = []
## Routes the layout draws, by objective and team.
var _drawn: Dictionary[String, Array] = {}
var _defender: int = -1


## `world` must already have checked its cover, so that navigation is ready.
static func run(world: Skirmish, layout: Layout) -> LayoutCheck:
	var check: LayoutCheck = LayoutCheck.new()
	check._world = world
	# Thin walls can fall between two grid points that both count as floor.
	check.grid.blocked = func(a: Vector3, b: Vector3) -> bool:
		var chest: Vector3 = Vector3.UP * CHEST
		return not (
			world.clear_line(a + chest, b + chest) and world.clear_line(b + chest, a + chest)
		)
	check._defender = layout.defender
	check._drawn = layout.routes
	check.covers = world.cover.points.duplicate()
	check.firing_points = world.cover.firing_points()
	check._sample(layout.ground, layout.boundary)
	check._size(layout)
	check._massing(layout)
	check.grid.prefer_cover(check.covers, COVER_REACH)
	check._objectives(layout)
	check._deck_views()
	check._transfer(layout)
	check._sightlines()
	check._longest()
	check._spawns(layout)
	check.interest.measure(
		layout,
		check,
		check._spots,
		check._entries,
		check.grid.sheltered_points(),
		check._visibility
	)
	if check.interest.upper_floating > 0:
		check._broken(
			"%d upper wall segments extend outside floor slabs" % check.interest.upper_floating
		)
	return check


## Reports a broken rule: an error in a real base, a warning in a test field.
func _broken(problem: String) -> void:
	(errors if _defender >= 0 else warnings).append(problem)


## Footprint, and how much of the walling blocks a standing soldier's sight.
func _massing(layout: Layout) -> void:
	var kit: Kit = Kit.load_file()
	var full: float = 0.0
	var total: float = 0.0
	for placement: Layout.Placement in layout.placements:
		if placement.module == "berm":
			continue
		var tallest: float = 0.0
		var length: float = 0.0
		for piece: Kit.Piece in placement.pieces(kit):
			# Floor slabs and ramps are ground, not walls.
			if piece.ramp or piece.size.y < 1.0:
				continue
			tallest = maxf(tallest, piece.at.y + piece.size.y * 0.5 - placement.at.y)
			length = maxf(length, maxf(piece.size.x, piece.size.z))
		total += length
		full += length if tallest >= FULL_HEIGHT else 0.0
	var share: float = full / total if total > 0.0 else 0.0
	lines.append("full-height walls: %.0f%% of wall length" % (share * 100.0))
	if share < FULL_SHARE:
		_broken("under %.0f%% of wall length is full height" % (FULL_SHARE * 100.0))
	if _defender >= 0 and minf(layout.ground.x, layout.ground.y) < BASE_SPAN:
		warnings.append("footprint under %.0f m" % BASE_SPAN)


## Finds every floor a soldier could stand on, on a one metre grid.
func _sample(ground: Vector2, boundary: PackedVector2Array) -> void:
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	var map: RID = _world.get_world_3d().navigation_map
	var half: Vector2i = Vector2i(ground * 0.5)
	for x: int in range(-half.x, half.x):
		for z: int in range(-half.y, half.y):
			if boundary and not Geometry2D.is_point_in_polygon(Vector2(x + 0.5, z + 0.5), boundary):
				continue
			var top: float = 30.0
			while top > -0.5:
				var from: Vector3 = Vector3(x + 0.5, top, z + 0.5)
				var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					from, Vector3(from.x, -0.5, from.z), Skirmish.WALL_LAYER
				)
				query.exclude = [_world.player.get_rid()]
				var hit: Dictionary = space.intersect_ray(query)
				if hit.is_empty():
					break
				var at: Vector3 = hit["position"]
				_add_floor(at, map, posmod(x, SIGHT_SPACING) == 0 and posmod(z, SIGHT_SPACING) == 0)
				top = at.y - 0.5


func _add_floor(at: Vector3, map: RID, spread: bool) -> void:
	var near: Vector3 = NavigationServer3D.map_get_closest_point(map, at)
	var rise: float = near.y - at.y
	if Vector2(near.x - at.x, near.z - at.z).length() > 0.3 or rise < -0.1 or rise > 0.8:
		return
	grid.add(at)
	if spread and _world.reachable(at):
		_spots.append(at)


func _size(layout: Layout) -> void:
	var boxes: int = _world.find_children("*", "StaticBody3D", true, false).size()
	lines.append(
		"%d modules, %d boxes, %d triangles" % [layout.placements.size(), boxes, boxes * 12]
	)
	lines.append(
		"cover: %d usable of %d offered" % [_world.cover.points.size(), _world.cover_offered]
	)
	if _world.cover.points.is_empty():
		errors.append("there is no usable cover")


func _objectives(layout: Layout) -> void:
	if layout.objectives.is_empty():
		errors.append("there is no objective")
	elif layout.objectives.size() < OBJECTIVES and _defender >= 0:
		_broken("fewer than %d objectives" % OBJECTIVES)
	for objective: Layout.Objective in layout.objectives:
		for team: int in Layout.TEAMS.size():
			_approach(objective, team, layout.spawns[team])
		var entries: int = grid.ways_out(objective.at, ENTRY_RADIUS, ENTRIES)
		_entries.append(entries)
		lines.append("%s: ways in %d" % [objective.name, entries])
		if entries < ENTRIES:
			_broken("%s: fewer than %d ways in" % [objective.name, ENTRIES])


func _approach(objective: Layout.Objective, team: int, spawn: Vector3) -> void:
	var title: String = "%s from %s" % [objective.name, Layout.TEAMS[team]]
	var ways: Array[PackedVector3Array] = []
	if _world.reachable(objective.at):
		ways = grid.prove(spawn, objective.at, _drawn.get("%s %d" % [objective.name, team], []))
		if ways.size() < RouteGrid.ROUTES_WANTED:
			ways = grid.routes(spawn, objective.at, MAX_COVER_GAP)
	# The grid takes the nearest floor, so make sure the route really arrives.
	if ways.is_empty() or ways[0][ways[0].size() - 1].distance_to(objective.at) > 1.5:
		errors.append("%s: no way there" % title)
		return
	var seconds: float = grid.shortest / Bot.RUN_SPEED
	var gap: float = 0.0
	routes[team].append_array(ways)
	found["%s %d" % [objective.name, team]] = ways
	for route: PackedVector3Array in ways:
		var stretch: RouteGrid.Gap = RouteGrid.worst_gap(route, _world.cover.points, COVER_REACH)
		gap = maxf(gap, stretch.length)
		if stretch.length > worst_gap.length:
			worst_gap = stretch
		bare.append_array(RouteGrid.bare(route, _world.cover.points, COVER_REACH, BARE))
	missing_routes += maxi(RouteGrid.ROUTES_WANTED - ways.size(), 0)
	if ways.size() < RouteGrid.ROUTES_WANTED and grid.pinch != Vector3.INF:
		pinches.append(Vector2(grid.pinch.x, grid.pinch.z))
	if team == _defender:
		detours[objective.name] = grid.shortest / maxf(spawn.distance_to(objective.at), 1.0)
	lines.append(
		"%s: %.1f s run, routes %d, longest cover gap %.0f m" % [title, seconds, ways.size(), gap]
	)
	var allowed: Vector2 = RUN_ANY
	if _defender >= 0:
		allowed = RUN_DEFEND if team == _defender else RUN_ATTACK
	if seconds < allowed.x or seconds > allowed.y:
		warnings.append("%s: run outside %.0f to %.0f s" % [title, allowed.x, allowed.y])
	if ways.size() < RouteGrid.ROUTES_WANTED:
		_broken("%s: fewer than %d routes" % [title, RouteGrid.ROUTES_WANTED])
	if gap > BROKEN_COVER_GAP:
		_broken("%s: cover gap over %.0f m" % [title, BROKEN_COVER_GAP])
	elif gap > MAX_COVER_GAP:
		warnings.append("%s: cover gap over %.0f m" % [title, MAX_COVER_GAP])


## Mark reachable elevated firing positions with a view down into a nearby fight.
## The separate overlook warning measures dominance across the whole map.
func _deck_views() -> void:
	for spot: Vector3 in _spots:
		if (
			spot.y < 1.4
			or deck_views.any(func(other: Vector3) -> bool: return other.distance_to(spot) < 10.0)
		):
			continue
		for target: Vector3 in _spots:
			var distance := spot.distance_to(target)
			if spot.y - target.y < 1.4 or distance < 8.0 or distance > 20.0:
				continue
			if _world.clear_line(spot + Vector3.UP * EYE, target + Vector3.UP * CHEST):
				deck_views.append(spot)
				break
	# Require actual fire onto a lower approach, a return angle and two ways out.
	for spot: Vector3 in deck_views:
		if interest.zones.any(func(other: Vector3) -> bool: return other.distance_to(spot) < 10.5):
			continue
		for team: Array in routes:
			for route: PackedVector3Array in team:
				for target: Vector3 in route:
					if (
						spot.y - target.y < 1.4
						or spot.distance_to(target) > 28
						or spot.distance_to(target) < 8
					):
						continue
					if (
						_world.clear_line(spot + Vector3.UP * EYE, target + Vector3.UP * CHEST)
						and _world.clear_line(target + Vector3.UP * EYE, spot + Vector3.UP * CHEST)
						and grid.ways_out(spot, 10, 2) == 2
					):
						interest.zones.append(spot)
						break
				if spot in interest.zones:
					break
			if spot in interest.zones:
				break
	lines.append("deck views: %d" % deck_views.size())


## Find an actual elevated path between two objective approaches.
func _transfer(layout: Layout) -> void:
	if layout.objectives.size() != 2:
		return
	var ends: Array[Vector3] = []
	for objective: Layout.Objective in layout.objectives:
		var best := grid.nearest_raised(objective.at, 2.9, 16.0)
		if best == Vector3.INF:
			return
		ends.append(best)
	var path := _world.path(ends[0], ends[1])
	if path.is_empty() or path[-1].distance_to(ends[1]) > 1:
		return
	for point: Vector3 in path:
		if point.y < 2.9:
			return
	transfer = path
	lines.append("upper transfer: %.0f m" % RouteGrid.length_of(path))


## Places that see much while being hard to see.
func _sightlines() -> void:
	var stride: int = maxi(ceili(float(_spots.size()) / MAX_PAIRED), 1)
	var paired: Array[Vector3] = []
	for i: int in range(0, _spots.size(), stride):
		paired.append(_spots[i])
	var sees: PackedInt32Array = PackedInt32Array()
	var seen: PackedInt32Array = PackedInt32Array()
	sees.resize(paired.size())
	seen.resize(paired.size())
	var distances := PackedFloat32Array()
	for i: int in paired.size():
		for j: int in paired.size():
			if i == j:
				continue
			var eye: Vector3 = paired[i] + Vector3.UP * EYE
			if _world.clear_line(eye, paired[j] + Vector3.UP * CHEST):
				sees[i] += 1
				distances.append(paired[i].distance_to(paired[j]))
			if _world.clear_line(eye, paired[j] + Vector3.UP * CROUCHED):
				seen[j] += 1
	distances.sort()
	if distances:
		_visibility.x = minf(1, distances[floori(0.9 * distances.size())] / MAX_SIGHTLINE)
	var comparisons := 0
	for i: int in paired.size():
		for j: int in range(i):
			if (
				paired[i].distance_squared_to(paired[j]) <= 64
				and absf(paired[i].y - paired[j].y) < 1
			):
				_visibility.y += absf(sees[i] - sees[j]) / maxf(1, maxi(sees[i], sees[j]))
				comparisons += 1
	_visibility.y /= maxi(1, comparisons)
	_overlooks(paired, sees, seen)


## Every open line over the limit, between all spots rather than a thinned share of them.
func _longest() -> void:
	var longest: float = 0.0
	var limit: float = MAX_SIGHTLINE - 1.0
	sightline = [Vector3.ZERO, Vector3.ZERO]
	for i: int in _spots.size():
		var a: Vector3 = _spots[i]
		for j: int in i:
			var length: float = a.distance_to(_spots[j])
			if length <= longest and length <= limit:
				continue
			if not _world.clear_line(a + Vector3.UP * EYE, _spots[j] + Vector3.UP * EYE):
				continue
			if length > limit:
				long_lines.append(
					PackedVector3Array([a + Vector3.UP * EYE, _spots[j] + Vector3.UP * EYE])
				)
			if length > longest:
				longest = length
				sightline = [a, _spots[j]]
	lines.append(
		"longest sightline: %.0f m, %s to %s" % [longest, _spot(sightline[0]), _spot(sightline[1])]
	)
	lanes = lanes_of(long_lines)
	lines.append("long lanes: %d" % lanes.size())
	if longest > MAX_LANE:
		_broken("a sightline is over %.0f m" % MAX_LANE)
	if lanes.size() > MAX_LANES:
		_broken("more than %d lanes are over %.0f m" % [MAX_LANES, MAX_SIGHTLINE])


## The lanes that lines over the limit fall into, each as its longest line.
static func lanes_of(open: Array[PackedVector3Array]) -> Array[PackedVector3Array]:
	var left: Array[PackedVector3Array] = open.filter(
		func(line: PackedVector3Array) -> bool: return line[0].distance_to(line[1]) > MAX_SIGHTLINE
	)
	left.sort_custom(
		func(a: PackedVector3Array, b: PackedVector3Array) -> bool:
			return a[0].distance_squared_to(a[1]) > b[0].distance_squared_to(b[1])
	)
	var found: Array[PackedVector3Array] = []
	while not left.is_empty():
		var lane: PackedVector3Array = left[0]
		found.append(lane)
		var from: Vector2 = Vector2(lane[0].x, lane[0].z)
		var across: Vector2 = (Vector2(lane[1].x, lane[1].z) - from).normalized().orthogonal()
		left = left.filter(
			func(line: PackedVector3Array) -> bool:
				for end: Vector3 in line:
					if absf((Vector2(end.x, end.z) - from).dot(across)) > LANE_WIDTH * 0.5:
						return true
				return false
		)
	return found


func _overlooks(paired: Array[Vector3], sees: PackedInt32Array, seen: PackedInt32Array) -> void:
	var count: int = 0
	var worst: int = -1
	for i: int in paired.size():
		if sees[i] < paired.size() * OVERLOOK_SHARE or seen[i] * 2 >= sees[i]:
			continue
		count += 1
		overlooks.append(paired[i])
		if worst < 0 or sees[i] - seen[i] > sees[worst] - seen[worst]:
			worst = i
	lines.append("overlooks: %d of %d spots" % [count, paired.size()])
	if count > 0:
		warnings.append(
			(
				"overlook at %s sees %d spots, seen from %d"
				% [_spot(paired[worst]), sees[worst], seen[worst]]
			)
		)


## Nothing far outside a spawn should be able to fire into it.
func _spawns(layout: Layout) -> void:
	for team: int in Layout.TEAMS.size():
		var spawn: Vector3 = layout.spawns[team]
		var firing: int = 0
		for spot: Vector3 in _spots:
			if spot.distance_to(spawn) < SPAWN_ZONE:
				continue
			for offset: float in [-6.0, -2.0, 2.0, 6.0]:
				var body: Vector3 = spawn + Vector3(offset, CHEST, 0.0)
				if _world.clear_line(spot + Vector3.UP * EYE, body):
					firing += 1
					exposed[team].append(spot)
					long_lines.append(PackedVector3Array([spot + Vector3.UP * EYE, body]))
					break
		(
			lines
			. append(
				(
					"%s spawn: exposed to %d of %d spots%s"
					% [
						Layout.TEAMS[team],
						firing,
						_spots.size(),
						(" (e.g. %s)" % _spot(exposed[team][0])) if firing > 0 else "",
					]
				)
			)
		)
		if firing > 0:
			_broken("%s spawn can be fired into from outside" % Layout.TEAMS[team])
		var exits: int = grid.ways_out(spawn, SPAWN_ZONE, SPAWN_EXITS)
		lines.append("%s spawn: ways out %d" % [Layout.TEAMS[team], exits])
		if exits < SPAWN_EXITS:
			_broken("%s spawn has fewer than %d ways out" % [Layout.TEAMS[team], SPAWN_EXITS])


static func _spot(at: Vector3) -> String:
	return "(%.0f, %.0f, %.0f)" % [at.x, at.y, at.z]
