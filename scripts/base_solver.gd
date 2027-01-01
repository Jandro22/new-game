class_name BaseSolver
extends RefCounted
## Turns what the layout checker measured into repairs, one exact method per kind of fault.
## Works on parsed blueprint data, in metres. See docs/base-design.md, "How a base is solved".

const LANE: float = 5.0
const RAMP_LANDING: float = 3.0
## Hubs joined by a bridge keep between these distances.
const BRIDGE: Vector2 = Vector2(6.0, 10.0)
## Footprints to choose from: a closed shed, a long container, a short one and a blast wall.
const BLOCKS: Array[Vector2] = [
	Vector2(16.0, 8.0), Vector2(12.0, 2.5), Vector2(6.0, 2.5), Vector2(5.0, 1.2)
]
const CONTAINER_HEIGHT: float = 2.9
const MAX_CONTAINERS: int = 64
const ROUTE_CLEAR: float = 1.0
## Room to walk between containers, and for a vehicle to weave between two on a road.
const WALK_GAP: float = 2.5
const DRIVE_GAP: float = 6.0
const DECK: float = 3.0
## Cover goes at most this far apart along a bare stretch, leaving room under the limit.
const COVER_STEP: float = 12.0
## The ground a cover island takes.
const ISLAND: Vector2 = Vector2(4.0, 3.2)
## Walkable ground left between the outermost buildings or roads and the boundary.
const MARGIN: float = 8.0
## Lines left before it is worth asking whether they are only lanes.
const LANE_CROWD: int = 150
## Blocks stand at least this far from an objective that is out in the open.
const OPEN_YARD: float = 17.0
const PINCH_REACH: float = 30.0
const PASSES: int = 800
## Halls that still overlap after this many passes start to shrink.
const SHRINK_AFTER: int = 250


## A footprint that moves as one: a building with its ramps, a spawn bunker, a yard or a road.
class Body:
	extends RefCounted
	var entry: Dictionary
	var kind: String
	var id: String
	var give: float = 1.0
	## Each [centre, size], both local.
	var boxes: Array[PackedVector2Array] = []

	func pos() -> Vector2:
		return SpaceYaml.to_vec2(entry["pos"]) if entry.has("pos") else Vector2.ZERO

	func move(by: Vector2) -> void:
		if give > 0.0:
			var at: Vector2 = pos() + by * give
			entry["pos"] = [at.x, at.y]

	## Makes a small hall smaller, never below what its doors need. Hubs keep their size.
	func shrink() -> void:
		if kind != "building" or int(entry.get("floors", 1)) > 1:
			return
		var least: Vector2 = Vector2(8.0, 8.0)
		for door: Dictionary in entry.get("doors", []):
			var need: float = (
				absf(float(door.get("offset", 0.0))) * 2.0 + float(door["width"]) + 1.5
			)
			if door["side"] in ["N", "S"]:
				least.x = maxf(least.x, need)
			else:
				least.y = maxf(least.y, need)
		var size: Vector2 = boxes[0][1]
		size = (size * 0.995).max(least.min(size))
		boxes[0] = PackedVector2Array([Vector2.ZERO, size])
		entry["size"] = [size.x, size.y]

	func polygons(grow: float = 0.0) -> Array[PackedVector2Array]:
		var found: Array[PackedVector2Array] = []
		var angle: float = float(entry.get("angle", 0.0))
		for box: PackedVector2Array in boxes:
			var centre: Vector2 = SpaceGeom.local_to_world(pos(), angle, box[0])
			found.append(SpaceGeom.obb_poly(centre, box[1] + Vector2.ONE * grow * 2.0, angle))
		return found


## A place a container could stand, and the lines it would cut.
class Site:
	extends RefCounted
	var at: Vector2
	var angle: float
	var size: Vector2
	var level: int = 0
	var on_road: bool = false
	var on_route: bool = false
	var cuts: PackedInt32Array = PackedInt32Array()
	## Height of each of those lines where it crosses.
	var heights: PackedFloat32Array = PackedFloat32Array()
	var left: int = 0

	func shape(grow: float = 0.0) -> PackedVector2Array:
		return SpaceGeom.obb_poly(at, size + Vector2.ONE * grow * 2.0, angle)

	func is_shed() -> bool:
		return size == BLOCKS[0]


static func bodies(data: Dictionary) -> Array[Body]:
	var found: Array[Body] = []
	for spec: Dictionary in data["buildings"]:
		var body: Body = _body(spec, "building", 0.5 if int(spec.get("floors", 1)) > 1 else 1.0)
		var size: Vector2 = SpaceYaml.to_vec2(spec["size"])
		body.boxes.append(PackedVector2Array([Vector2.ZERO, size]))
		for ramp: Dictionary in spec.get("ramps", []):
			var edge: Dictionary = SpaceGeom.box_edge(Vector2.ZERO, size, 0.0, ramp["side"])
			var tangent: Vector2 = ((edge["b"] as Vector2) - edge["a"]).normalized()
			var run: float = float(ramp.get("run", 8.0)) + RAMP_LANDING
			var outward: Vector2 = edge["normal"]
			var middle: Vector2 = edge["mid"] + tangent * float(ramp.get("offset", 0.0))
			var extent: Vector2 = (
				tangent.abs() * float(ramp.get("width", 8.0)) + outward.abs() * run
			)
			body.boxes.append(PackedVector2Array([middle + outward * run * 0.5, extent]))
		found.append(body)
	for team: String in data["spawns"]:
		var spec: Dictionary = data["spawns"][team]
		var body: Body = _body(spec, "spawn", 0.5)
		body.id = team
		var size: Vector2 = SpaceYaml.to_vec2(spec["size"])
		# The bunker's porch faces the field and its wings reach past both sides.
		var front: float = -1.0 if team == "blue" else 1.0
		body.boxes.append(
			PackedVector2Array([Vector2(0.0, front * 3.75), size + Vector2(9.6, 7.5)])
		)
		found.append(body)
	for spec: Dictionary in (data["voids"] as Dictionary).get("plazas", []):
		var body: Body = _body(spec, "plaza", 1.0)
		body.boxes.append(PackedVector2Array([Vector2.ZERO, SpaceYaml.to_vec2(spec["size"])]))
		found.append(body)
	return found


static func _body(entry: Dictionary, kind: String, give: float) -> Body:
	var body: Body = Body.new()
	body.entry = entry
	body.kind = kind
	body.id = entry.get("id", "")
	body.give = give
	return body


static func road_polygons(data: Dictionary) -> Array[PackedVector2Array]:
	var found: Array[PackedVector2Array] = []
	for road: Dictionary in (data["voids"] as Dictionary).get("roads", []):
		var points: Array = road["pts"]
		for i: int in range(1, points.size()):
			found.append(
				SpaceGeom.thick_segment_poly(
					SpaceYaml.to_vec2(points[i - 1]),
					SpaceYaml.to_vec2(points[i]),
					float(road["width"])
				)
			)
	return found


## Pushes footprints apart, off roads, inside the boundary and into reach of the defender, a little
## at a time until every rule holds. `detours` gives how much longer than a straight line the
## defender's run to each objective was. `pinches` are places to open up. Returns what is left over,
## in metres.
static func relax(data: Dictionary, detours: Dictionary, pinches: Array[Vector2]) -> float:
	var all: Array[Body] = bodies(data)
	var roads: Array[PackedVector2Array] = road_polygons(data)
	var outline: PackedVector2Array = SpaceBlueprint.outline(data)
	var joined: Dictionary[String, bool] = {}
	for bridge: Dictionary in data.get("bridges", []):
		var ends: Array[String] = [
			(bridge["from"] as String).get_slice(".", 0), (bridge["to"] as String).get_slice(".", 0)
		]
		joined["%s %s" % [ends[0], ends[1]]] = true
		joined["%s %s" % [ends[1], ends[0]]] = true
	var worst: float = 0.0
	for turn: int in PASSES:
		worst = 0.0
		var tight: PackedFloat32Array = PackedFloat32Array()
		tight.resize(all.size())
		for i: int in all.size():
			for j: int in range(i):
				var bridged: bool = joined.has("%s %s" % [all[i].id, all[j].id])
				var by: float = _hold_bridge(all[i], all[j]) if bridged else _part(all[i], all[j])
				tight[i] = maxf(tight[i], by)
				tight[j] = maxf(tight[j], by)
			tight[i] = maxf(tight[i], _settle(all[i], roads, outline, pinches))
		for i: int in all.size():
			worst = maxf(worst, tight[i])
			if turn > SHRINK_AFTER and tight[i] > 0.2:
				all[i].shrink()
		# Run times are a preference: they pull hard at first, then let the hard rules settle.
		_hold_runs(data, all, detours, 0.5 * maxf(0.0, 1.0 - 1.5 * turn / PASSES))
		if worst < 0.05:
			break
	for body: Body in all:
		var at: Vector2 = body.pos().snappedf(0.1)
		body.entry["pos"] = [at.x, at.y]
		if body.kind == "building":
			var size: Vector2 = body.boxes[0][1].snappedf(0.1)
			body.entry["size"] = [size.x, size.y]
	return worst


## Draws the boundary in around what was built, since empty corners only add long sightlines.
static func fit_boundary(data: Dictionary) -> void:
	var points: PackedVector2Array = PackedVector2Array()
	for body: Body in bodies(data):
		for polygon: PackedVector2Array in body.polygons():
			points.append_array(polygon)
	for road: PackedVector2Array in road_polygons(data):
		points.append_array(road)
	var hull: PackedVector2Array = Geometry2D.convex_hull(points)
	hull.remove_at(hull.size() - 1)
	var wide: PackedVector2Array = Geometry2D.offset_polygon(hull, MARGIN)[0]
	var kept: PackedVector2Array = (
		Geometry2D.intersect_polygons(wide, SpaceBlueprint.outline(data))[0]
	)
	var corners: Array = []
	for corner: Vector2 in kept:
		if corners.is_empty() or SpaceYaml.to_vec2(corners[-1]).distance_to(corner) > 3.0:
			corners.append([snappedf(corner.x, 0.1), snappedf(corner.y, 0.1)])
	data["boundary"] = corners
	data.erase("north_clip")


static func _part(a: Body, b: Body) -> float:
	var yards: int = int(a.kind == "plaza") + int(b.kind == "plaza")
	if yards == 2 or (yards == 1 and (a.kind == "spawn" or b.kind == "spawn")):
		return 0.0
	var gap: float = 0.5 if yards == 1 else LANE
	var worst: float = 0.0
	for i: int in a.boxes.size():
		for j: int in b.boxes.size():
			# The compiler lets ramps land in a yard. Only walls must stay out of it.
			if yards == 1 and i + j > 0:
				continue
			# Ramps already carry their landing, so they need less room around them, except in
			# front of a spawn, where three routes have to part.
			var open: bool = i + j == 0 or a.kind == "spawn" or b.kind == "spawn"
			var room: float = gap if open else minf(gap, 1.0)
			var push: Vector2 = overlap(a.polygons(room * 0.5)[i], b.polygons(room * 0.5)[j])
			worst = maxf(worst, push.length())
			a.move(push * 0.5)
			b.move(-push * 0.5)
	return worst


## Two hubs side by side, level with each other and a bridge's length apart.
static func _hold_bridge(a: Body, b: Body) -> float:
	var apart: Vector2 = a.pos() - b.pos()
	var reach: float = (a.boxes[0][1].x + b.boxes[0][1].x) * 0.5
	var wanted: float = clampf(absf(apart.x), reach + BRIDGE.x, reach + BRIDGE.y) * signf(apart.x)
	var fix: Vector2 = Vector2(wanted - apart.x, clampf(apart.y, -4.0, 4.0) - apart.y)
	a.move(fix * 0.5)
	b.move(-fix * 0.5)
	return fix.length()


static func _settle(
	body: Body,
	roads: Array[PackedVector2Array],
	outline: PackedVector2Array,
	pinches: Array[Vector2]
) -> float:
	var worst: float = 0.0
	if body.kind == "building":
		# Ramps may land on a road, as they may in a yard.
		for road: PackedVector2Array in roads:
			var push: Vector2 = overlap(body.polygons(0.3)[0], road)
			worst = maxf(worst, push.length())
			body.move(push)
		for pinch: Vector2 in pinches:
			var disc: PackedVector2Array = SpaceGeom.disc_poly(pinch, 4.0, 8)
			for polygon: PackedVector2Array in body.polygons():
				# A pinch inside a building is a matter of doors, not of where it stands.
				if not Geometry2D.is_point_in_polygon(pinch, polygon):
					body.move(overlap(polygon, disc) * 0.5)
	for corner: Vector2 in body.polygons(SpaceBlueprint.CONTAINMENT + 0.3)[0]:
		if not Geometry2D.is_point_in_polygon(corner, outline):
			var push: Vector2 = _nearest_edge(corner, outline) - corner
			worst = maxf(worst, push.length())
			body.move(push)
	return worst


static func _nearest_edge(point: Vector2, outline: PackedVector2Array) -> Vector2:
	var best: Vector2 = Vector2.INF
	for i: int in outline.size():
		var near: Vector2 = Geometry2D.get_closest_point_to_segment(
			point, outline[i - 1], outline[i]
		)
		if near.distance_squared_to(point) < best.distance_squared_to(point):
			best = near
	return best


## Draws the defender's spawn and an objective together until the run fits its time.
static func _hold_runs(
	data: Dictionary, all: Array[Body], detours: Dictionary, pull: float
) -> void:
	var team: String = data.get("defender", "red")
	var spawn: Body = null
	for body: Body in all:
		if body.kind == "spawn" and body.id == team:
			spawn = body
	for body: Body in all:
		var name: String = str(body.entry.get("objective", "")).to_lower()
		if not detours.has(name):
			continue
		var apart: Vector2 = body.pos() - spawn.pos()
		var limit: float = (LayoutCheck.RUN_DEFEND.y - 0.3) * Bot.RUN_SPEED / float(detours[name])
		var excess: float = apart.length() - limit
		if excess > 0.0:
			spawn.move(apart.normalized() * excess * pull)
			body.move(-apart.normalized() * excess * pull)


## The shortest move that takes convex `a` off convex `b`, or zero if they are apart.
static func overlap(a: PackedVector2Array, b: PackedVector2Array) -> Vector2:
	var best: Vector2 = Vector2.ZERO
	var least: float = INF
	for shape: PackedVector2Array in [a, b]:
		for i: int in shape.size():
			var axis: Vector2 = (shape[i] - shape[i - 1]).orthogonal().normalized()
			var one: Vector2 = _span(a, axis)
			var two: Vector2 = _span(b, axis)
			var forward: float = two.y - one.x
			var back: float = one.y - two.x
			if forward <= 0.0 or back <= 0.0:
				return Vector2.ZERO
			if minf(forward, back) < least:
				least = minf(forward, back)
				best = axis * (forward if forward < back else -back)
	return best


static func _span(shape: PackedVector2Array, axis: Vector2) -> Vector2:
	var span: Vector2 = Vector2(INF, -INF)
	for point: Vector2 in shape:
		var along: float = point.dot(axis)
		span = Vector2(minf(span.x, along), maxf(span.y, along))
	return span


## Stands containers so that together they cut every line, always taking the site that cuts most of
## what is left, and stops early once only the lanes a base may keep remain. Ground no route uses
## goes first. `allowed` is asked about each site, and says no if the routes could not go round it.
## Each line is a pair of eye positions. `decks` holds the upper floor's cells. Blocks keep
## `walk_gap` between them, or may touch at 0. Returns how many lines no site could cut.
static func cut_lines(
	data: Dictionary,
	lines: Array[PackedVector3Array],
	routes: Array,
	decks: Dictionary[Vector2i, bool],
	allowed: Callable,
	walk_gap: float = WALK_GAP
) -> int:
	var placed: Array = data.get("containers", [])
	var taken: Array[Site] = []
	for spot: Array in placed:
		taken.append(_site_of(spot))
	var sites: Array[Site] = _sites(data, routes, decks)
	var index: Dictionary[Vector2i, PackedInt32Array] = _index(lines)
	var users: Array[PackedInt32Array] = []
	users.resize(lines.size())
	for s: int in sites.size():
		_find_cuts(sites[s], lines, index)
		for line: int in sites[s].cuts:
			users[line].append(s)
	var open: PackedByteArray = PackedByteArray()
	open.resize(lines.size())
	open.fill(1)
	var remaining: int = lines.size()
	var chosen: Array[Site] = []
	for on_route: bool in [false, true]:
		while placed.size() + chosen.size() < MAX_CONTAINERS and remaining > 0:
			var best: Site = null
			for site: Site in sites:
				if site.on_route == on_route and site.left > (best.left if best else 0):
					best = site
			if best == null:
				break
			if taken.any(_crowds.bind(best, walk_gap)) or not allowed.call(best):
				best.left = 0
				continue
			taken.append(best)
			chosen.append(best)
			for line: int in best.cuts:
				if open[line] == 1:
					open[line] = 0
					remaining -= 1
					for s: int in users[line]:
						sites[s].left -= 1
			if remaining < LANE_CROWD and _only_lanes(lines, open):
				remaining = 0
	placed.append_array(_prune(chosen, lines.size()))
	data["containers"] = placed
	return remaining


## Drops containers whose every line another one cuts too, and lowers stacks that need not be high.
static func _prune(chosen: Array[Site], lines: int) -> Array[Array]:
	var times: PackedInt32Array = PackedInt32Array()
	times.resize(lines)
	for site: Site in chosen:
		for line: int in site.cuts:
			times[line] += 1
	var kept: Array[Site] = []
	for site: Site in chosen:
		var needed: bool = false
		for line: int in site.cuts:
			needed = needed or times[line] == 1
		if needed:
			kept.append(site)
			continue
		for line: int in site.cuts:
			times[line] -= 1
	var entries: Array[Array] = []
	for site: Site in kept:
		var over: PackedInt32Array = PackedInt32Array()
		for k: int in site.cuts.size():
			if site.level == 0 and site.heights[k] > CONTAINER_HEIGHT:
				over.append(site.cuts[k])
		var stacked: bool = false
		for line: int in over:
			stacked = stacked or times[line] == 1
		if not stacked:
			for line: int in over:
				times[line] -= 1
		var high: int = 2 if stacked or site.is_shed() else 1
		entries.append(
			[site.at.x, site.at.y, site.angle, high, site.level, site.size.x, site.size.y]
		)
	return entries


## Whether all that is left is a few lanes a base may keep.
static func _only_lanes(lines: Array[PackedVector3Array], open: PackedByteArray) -> bool:
	var left: Array[PackedVector3Array] = []
	for i: int in lines.size():
		if open[i] == 0:
			continue
		# A line into a spawn ends at chest height and is never allowed.
		if minf(lines[i][0].y, lines[i][1].y) < 1.5 or lines[i][0].distance_to(lines[i][1]) > 88.0:
			return false
		left.append(lines[i])
	return LayoutCheck.lanes_of(left).size() <= LayoutCheck.MAX_LANES


static func _site_of(spot: Array) -> Site:
	var site: Site = Site.new()
	site.at = SpaceYaml.to_vec2(spot)
	site.angle = float(spot[2])
	site.level = int(spot[4])
	site.size = Vector2(spot[5], spot[6])
	return site


static func _crowds(other: Site, site: Site, walk_gap: float) -> bool:
	if other.level != site.level:
		return false
	var gap: float = DRIVE_GAP if site.on_road else walk_gap
	return overlap(site.shape(gap), other.shape()) != Vector2.ZERO


## Which lines pass through each 4 m cell.
static func _index(lines: Array[PackedVector3Array]) -> Dictionary[Vector2i, PackedInt32Array]:
	var index: Dictionary[Vector2i, PackedInt32Array] = {}
	for i: int in lines.size():
		var from: Vector2 = Vector2(lines[i][0].x, lines[i][0].z)
		var to: Vector2 = Vector2(lines[i][1].x, lines[i][1].z)
		var steps: int = ceili(from.distance_to(to) / 2.0)
		var last: Vector2i = Vector2i.MAX
		for step: int in steps + 1:
			var cell: Vector2i = Vector2i((from.lerp(to, float(step) / steps) / 4.0).floor())
			if cell != last:
				last = cell
				if not index.has(cell):
					index[cell] = PackedInt32Array()
				index[cell].append(i)
	return index


## Everywhere a container fits, every 2 m and 30 degrees, on the ground and on decks.
static func _sites(
	data: Dictionary, routes: Array, decks: Dictionary[Vector2i, bool]
) -> Array[Site]:
	var outline: PackedVector2Array = SpaceBlueprint.outline(data)
	var ground: Dictionary[Vector2i, bool] = {}
	var inside: Dictionary[Vector2i, bool] = {}
	_fill(outline, inside)
	var shapes: Array[PackedVector2Array] = []
	var deck: Dictionary[Vector2i, bool] = {}
	for body: Body in bodies(data):
		if body.kind != "plaza":
			# A spawn's doors need more room in front of them than a hall's walls do.
			shapes.append_array(body.polygons(3.0 if body.kind == "spawn" else 1.5))
		if str(body.entry.get("objective", "")) != "":
			# An objective in an open yard is meant to stay open.
			var clear: float = OPEN_YARD if body.kind == "plaza" else 9.0
			shapes.append(SpaceGeom.disc_poly(body.pos(), clear, 12))
		if body.kind == "building" and int(body.entry.get("floors", 1)) > 1:
			_fill(body.polygons(-1.5)[0], deck)
	for island: Array in data.get("islands", []):
		shapes.append(SpaceGeom.disc_poly(SpaceYaml.to_vec2(island), 3.0, 8))
	for shape: PackedVector2Array in shapes:
		_fill(shape, ground)
	var free: Array[Dictionary] = [{}, {}]
	for cell: Vector2i in inside:
		if not ground.has(cell):
			free[0][cell] = true
	for cell: Vector2i in deck:
		if decks.has(cell):
			free[1][cell] = true
	var walked: Array[Dictionary] = [{}, {}]
	for route: PackedVector3Array in routes:
		for point: Vector3 in route:
			var disc: PackedVector2Array = SpaceGeom.disc_poly(
				Vector2(point.x, point.z), ROUTE_CLEAR + 0.5, 8
			)
			_fill(disc, walked[int(point.y > DECK * 0.5)])
	# Which side of a road's middle each cell lies on, as bits: 1 left, 2 right.
	var paved: Dictionary[Vector2i, int] = {}
	for road: Dictionary in (data["voids"] as Dictionary).get("roads", []):
		_fill_sides(road, paved)
	var found: Array[Site] = []
	for level: int in 2:
		for cell: Vector2i in free[level]:
			if posmod(cell.x, 2) + posmod(cell.y, 2) > 0:
				continue
			for size: Vector2 in BLOCKS:
				# Sheds stand on the ground, on a coarser grid because they are large.
				if size == BLOCKS[0] and (level > 0 or posmod(cell.x, 4) + posmod(cell.y, 4) > 0):
					continue
				for turn: int in 6:
					var site: Site = Site.new()
					site.at = Vector2(cell)
					site.angle = turn * 30.0
					site.size = size
					site.level = level
					if _fits(site, free[level], walked[level], paved):
						found.append(site)
	return found


static func _fill_sides(road: Dictionary, paved: Dictionary[Vector2i, int]) -> void:
	var points: Array = road["pts"]
	for i: int in range(1, points.size()):
		var from: Vector2 = SpaceYaml.to_vec2(points[i - 1])
		var to: Vector2 = SpaceYaml.to_vec2(points[i])
		var cells: Dictionary = {}
		_fill(SpaceGeom.thick_segment_poly(from, to, float(road["width"])), cells)
		for cell: Vector2i in cells:
			var side: float = (to - from).cross(Vector2(cell) + Vector2.ONE * 0.5 - from)
			paved[cell] = paved.get(cell, 0) | (1 if side < 0.0 else 2)


static func _fill(shape: PackedVector2Array, cells: Dictionary) -> void:
	var across: Vector2 = _span(shape, Vector2.RIGHT)
	var down: Vector2 = _span(shape, Vector2.DOWN)
	for x: int in range(floori(across.x), ceili(across.y)):
		for y: int in range(floori(down.x), ceili(down.y)):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), shape):
				cells[Vector2i(x, y)] = true


static func _fits(site: Site, free: Dictionary, walked: Dictionary, paved: Dictionary) -> bool:
	var corners: PackedVector2Array = site.shape()
	var along: Vector2 = (corners[1] - corners[0]).normalized()
	var across: Vector2 = along.orthogonal()
	var half: int = roundi(site.size.x * 0.5)
	var sides: int = 0
	for i: int in range(-half, half + 1):
		for k: int in range(-ceili(site.size.y * 0.5), ceili(site.size.y * 0.5) + 1):
			var side: float = clampf(k, -site.size.y * 0.5, site.size.y * 0.5)
			var cell: Vector2i = Vector2i((site.at + (along * i + across * side) * 0.98).floor())
			if not free.has(cell):
				return false
			site.on_route = site.on_route or walked.has(cell)
			if site.level == 0:
				sides |= paved.get(cell, 0)
	site.on_road = sides > 0
	# Never across the middle of a road, so half of it always stays open to vehicles.
	return sides < 3


static func _find_cuts(
	site: Site, lines: Array[PackedVector3Array], index: Dictionary[Vector2i, PackedInt32Array]
) -> void:
	var corners: PackedVector2Array = site.shape()
	# A line that crosses a box crosses a diagonal, give or take its corners.
	var diagonals: Array[PackedVector2Array] = [
		PackedVector2Array([corners[0], corners[2]]), PackedVector2Array([corners[1], corners[3]])
	]
	var low: float = site.level * DECK
	var high: float = low + CONTAINER_HEIGHT * (2.0 - site.level)
	var tried: Dictionary[int, bool] = {}
	for diagonal: PackedVector2Array in diagonals:
		for step: int in 9:
			var at: Vector2 = diagonal[0].lerp(diagonal[1], step / 8.0)
			for line: int in index.get(Vector2i((at / 4.0).floor()), PackedInt32Array()):
				if tried.has(line):
					continue
				var from: Vector3 = lines[line][0]
				var to: Vector3 = lines[line][1]
				var start: Vector2 = Vector2(from.x, from.z)
				var end: Vector2 = Vector2(to.x, to.z)
				var hit: Variant = Geometry2D.segment_intersects_segment(
					start, end, diagonal[0], diagonal[1]
				)
				if hit == null:
					continue
				tried[line] = true
				var height: float = lerpf(
					from.y, to.y, start.distance_to(hit as Vector2) / start.distance_to(end)
				)
				if height > low and height < high:
					site.cuts.append(line)
					site.heights.append(height)
	site.left = site.cuts.size()


## Cover at even steps along each bare stretch, 2 m to one side of it. `allowed` is asked as in
## `cut_lines`.
static func fill_gaps(
	data: Dictionary, stretches: Array[PackedVector3Array], allowed: Callable
) -> void:
	var islands: Array = data.get("islands", [])
	var solid: Array[PackedVector2Array] = []
	for body: Body in bodies(data):
		if body.kind != "plaza":
			solid.append_array(body.polygons(1.0))
	for spot: Array in data.get("containers", []):
		solid.append(_site_of(spot).shape(0.5))
	for stretch: PackedVector3Array in stretches:
		var wanted: int = ceili(RouteGrid.length_of(stretch) / COVER_STEP)
		for i: int in range(1, wanted + 1):
			var k: int = roundi(stretch.size() * float(i) / (wanted + 1))
			for shift: int in [0, 2, -2, 4, -4]:
				var n: int = clampi(k + shift, 1, stretch.size() - 1)
				var heading: Vector3 = (stretch[n] - stretch[n - 1]).normalized()
				var ahead: Vector2 = Vector2(heading.x, heading.z)
				if _place_island(islands, solid, stretch[n], ahead, allowed):
					break
	data["islands"] = islands


## Takes out the small hall nearest a place where routes could not part. Returns its name.
static func clear_pinch(data: Dictionary, pinch: Vector2) -> String:
	var nearest: float = PINCH_REACH
	var found: Dictionary = {}
	for building: Dictionary in data["buildings"]:
		var away: float = SpaceYaml.to_vec2(building["pos"]).distance_to(pinch)
		if int(building.get("floors", 1)) == 1 and away < nearest:
			nearest = away
			found = building
	(data["buildings"] as Array).erase(found)
	return found.get("id", "")


## The islands that still leave room for the routes, marking their ground as taken.
static func keep_islands(data: Dictionary, allowed: Callable) -> Array:
	return (data.get("islands", []) as Array).filter(
		func(spot: Array) -> bool:
			return allowed.call(_island_site(SpaceYaml.to_vec2(spot), float(spot[2])))
	)


static func _island_site(at: Vector2, angle: float) -> Site:
	var site: Site = Site.new()
	# The crates stand on the side away from the route.
	site.at = at + Vector2.from_angle(deg_to_rad(angle)).rotated(PI * 0.5) * 1.1
	site.angle = angle
	site.size = ISLAND
	return site


static func _place_island(
	islands: Array,
	solid: Array[PackedVector2Array],
	on: Vector3,
	heading: Vector2,
	allowed: Callable
) -> bool:
	for side: float in [1.0, -1.0]:
		var ahead: Vector2 = heading * side
		var at: Vector2 = Vector2(on.x, on.z) + Vector2(-ahead.y, ahead.x) * 2.2
		if SpaceGeom.point_in_any_poly(at, solid, 0.5):
			continue
		if islands.any(
			func(other: Array) -> bool: return SpaceYaml.to_vec2(other).distance_to(at) < 5.0
		):
			return true
		if not allowed.call(_island_site(at, rad_to_deg(ahead.angle()))):
			continue
		islands.append(
			[snappedf(at.x, 0.1), snappedf(at.y, 0.1), roundf(rad_to_deg(ahead.angle()))]
		)
		return true
	return false
