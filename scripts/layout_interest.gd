extends RefCounted
## Architectural preferences. Never trade a broken safety rule for a higher score.
## Two wall ends facing each other across this much are a doorway or gate, not a loose end.
const PORTAL: float = 8.5
var spread := Vector3.ZERO
var low_share := 0.0
var elevated := 0.0
var utilization := 0.0
var divergence := 0.0
var score := 0.0
var fingerprint := PackedFloat32Array()
var zones: Array[Vector3] = []
var signatures: Array[Vector4] = []
var coherence := 0.0
var strict_coherence := 0.0
var upper_floating := 0
var hub_count := 0
var bridge_share := 0.0
var hub_score := 0.0
var _walls: Array[Kit.Piece] = []
var _lengths: Dictionary[Vector3, Vector2] = {}
var _flow: Dictionary[Vector3i,int] = {}
var _edges: Dictionary[Vector3i,Dictionary] = {}
var _routes: Array[PackedVector3Array] = []
var _advantage := Vector2.ZERO


func _geometry(layout: Layout) -> void:
	var kit := Kit.load_file()
	var total := Vector2.ZERO
	var lines: Array[PackedVector3Array] = []
	var sill_lines: Array[PackedVector3Array] = []
	var floor_polys: Array[PackedVector2Array] = []
	var upper_lines: Array[PackedVector3Array] = []
	var floors: Dictionary = {}
	for placement: Layout.Placement in layout.placements:
		if placement.module == "floor":
			_rasterize_floor(placement, floors, floor_polys)
		if (
			placement.module
			in [
				"plinth", "floor", "catwalk", "bank", "ramp", "half_ramp", "apron", "gantry", "berm"
			]
		):
			continue
		var low := (
			placement.module in ["low_wall", "barrier", "window", "machine", "timber", "crates"]
		)
		var length := 0.0
		for piece: Kit.Piece in placement.pieces(kit):
			length = maxf(length, maxf(piece.size.x, piece.size.z))
			if not low and piece.size.y >= 2.5:
				_walls.append(piece)
			# A container is a closed box: it has no loose wall ends to join.
			if placement.module in ["container", "stack"]:
				continue
			if piece.size.x != piece.size.z and piece.size.y >= 1.2:
				var axis: Vector3 = Vector3.RIGHT if piece.size.x > piece.size.z else Vector3.BACK
				var half := axis.rotated(Vector3.UP, piece.yaw) * length / 2
				var base := piece.at - Vector3.UP * piece.size.y / 2
				var seg := PackedVector3Array([base - half, base + half])
				if piece.size.y >= 2.5:
					lines.append(seg)
				elif placement.module in ["low_wall", "window"]:
					sill_lines.append(seg)
				if placement.at.y >= 2.5 and placement.module in ["wall", "screen", "low_wall"]:
					upper_lines.append(seg)
		if placement.module == "crates":
			length = 3.0
		if low:
			# Long rails can run from a busy junction into a dead corner.
			if placement.span > 0:
				var axis := Vector3.RIGHT.rotated(Vector3.UP, placement.yaw)
				var samples := ceili(placement.span)
				length = 0
				for i: int in samples:
					var along := placement.span * ((i + 0.5) / samples - 0.5)
					if _useful(placement.at + axis * along, layout):
						length += placement.span / samples
			elif not _useful(placement.at, layout):
				continue
		var pair := Vector2(length if low else 0.0, length)
		_lengths[placement.at] = pair
		total += pair
	low_share = total.x / maxf(1, total.y)
	strict_coherence = _coherence(lines, [], layout.boundary)
	coherence = _coherence(lines, sill_lines, layout.boundary)
	upper_floating = _count_upper_floating(upper_lines, floor_polys)
	_hubs(floors, layout.ground.x)


func _rasterize_floor(
	placement: Layout.Placement, floors: Dictionary, floor_polys: Array[PackedVector2Array]
) -> void:
	var w: float = placement.span if placement.span > 0.0 else Layout.CELL
	var d: float = placement.depth if placement.depth > 0.0 else Layout.CELL
	var basis := Basis(Vector3.UP, placement.yaw)
	var hx := basis * Vector3(w * 0.5, 0.0, 0.0)
	var hz := basis * Vector3(0.0, 0.0, d * 0.5)
	var poly := PackedVector2Array(
		[
			Vector2(placement.at.x - hx.x - hz.x, placement.at.z - hx.z - hz.z),
			Vector2(placement.at.x + hx.x - hz.x, placement.at.z + hx.z - hz.z),
			Vector2(placement.at.x + hx.x + hz.x, placement.at.z + hx.z + hz.z),
			Vector2(placement.at.x - hx.x + hz.x, placement.at.z - hx.z + hz.z),
		]
	)
	floor_polys.append(poly)
	if placement.span <= 0.0 or placement.depth <= 0.0:
		floors[Vector2i(floori(placement.at.x / 4), floori(placement.at.z / 4))] = true
		return
	# A narrow bridge (< 2 full 4 m cells wide) should rasterize as a single-cell neck
	# along its centerline so 6 m bridges are never merged into adjacent 2x2 hubs.
	if minf(w, d) < Layout.CELL * 1.9:
		var steps: int = maxi(2, ceili(maxf(w, d) / 2.0))
		var long_axis := hx if w >= d else hz
		for i: int in steps + 1:
			var t: float = lerpf(-1.0, 1.0, float(i) / float(steps))
			var pt := Vector2(placement.at.x + long_axis.x * t, placement.at.z + long_axis.z * t)
			floors[Vector2i(floori(pt.x / 4.0), floori(pt.y / 4.0))] = true
		return
	var min_x: float = INF
	var max_x: float = -INF
	var min_z: float = INF
	var max_z: float = -INF
	for p: Vector2 in poly:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		min_z = minf(min_z, p.y)
		max_z = maxf(max_z, p.y)
	for cx: int in range(floori(min_x / 4.0), ceili(max_x / 4.0)):
		for cz: int in range(floori(min_z / 4.0), ceili(max_z / 4.0)):
			var center := Vector2(cx * 4.0 + 2.0, cz * 4.0 + 2.0)
			if Geometry2D.is_point_in_polygon(center, poly):
				floors[Vector2i(cx, cz)] = true


func _count_upper_floating(
	upper_lines: Array[PackedVector3Array], floor_polys: Array[PackedVector2Array]
) -> int:
	var count := 0
	for line: PackedVector3Array in upper_lines:
		var ok := true
		for p: Vector3 in line:
			var pt := Vector2(p.x, p.z)
			if not _point_on_floor_union(pt, floor_polys, 0.35):
				ok = false
				break
		if not ok:
			count += 1
	return count


static func _point_on_floor_union(
	pt: Vector2, floor_polys: Array[PackedVector2Array], tol: float
) -> bool:
	for poly: PackedVector2Array in floor_polys:
		if Geometry2D.is_point_in_polygon(pt, poly):
			return true
		for i: int in poly.size():
			var d := Geometry2D.get_closest_point_to_segment(pt, poly[i - 1], poly[i]).distance_to(
				pt
			)
			if d <= tol:
				return true
	return false


func _useful(at: Vector3, layout: Layout) -> bool:
	for goal: Layout.Objective in layout.objectives:
		if at.distance_squared_to(goal.at) <= 144:
			return true
	return _active(at)


## Length-weighted endpoint connectivity, including T-junctions and the perimeter.
func _coherence(
	lines: Array[PackedVector3Array],
	sill_lines: Array[PackedVector3Array],
	boundary: PackedVector2Array
) -> float:
	var connected := 0.0
	var total := 0.0
	for i: int in lines.size():
		var line := lines[i]
		var length := line[0].distance_to(line[1])
		total += length
		for point: Vector3 in line:
			if _joins(point, i, lines, sill_lines, boundary):
				connected += length * 0.5
	return connected / maxf(1, total)


func _joins(
	p: Vector3,
	skip: int,
	lines: Array[PackedVector3Array],
	sill_lines: Array[PackedVector3Array],
	boundary: PackedVector2Array
) -> bool:
	for i: int in lines.size():
		if i == skip:
			continue
		var nearest := Geometry3D.get_closest_point_to_segment(p, lines[i][0], lines[i][1])
		if nearest.distance_to(p) < 0.35:
			return true
	for sill: PackedVector3Array in sill_lines:
		var nearest := Geometry3D.get_closest_point_to_segment(p, sill[0], sill[1])
		if absf(nearest.y - p.y) < 0.5 and nearest.distance_to(p) < 0.35:
			return true
	# Collinear portal check: opposing piers facing across a doorway or gate on the
	# same wall line are structurally part of a closed building perimeter, not dangling shards.
	var own_line := lines[skip]
	var own_dir := (own_line[1] - own_line[0]).normalized()
	var other_end := own_line[1] if own_line[0].distance_to(p) < 0.01 else own_line[0]
	var outward := (p - other_end).normalized()
	for i: int in lines.size():
		if i == skip:
			continue
		var other := lines[i]
		var other_dir := (other[1] - other[0]).normalized()
		if absf(own_dir.dot(other_dir)) < 0.995:
			continue
		for q: Vector3 in other:
			if absf(q.y - p.y) > 0.4:
				continue
			var gap := q - p
			var dist := gap.length()
			if dist >= 0.35 and dist <= PORTAL and gap.normalized().dot(outward) > 0.99:
				return true
	var at := Vector2(p.x, p.z)
	for i: int in boundary.size():
		if (
			Geometry2D.get_closest_point_to_segment(at, boundary[i - 1], boundary[i]).distance_to(
				at
			)
			< 1
		):
			return true
	return false


## Remove one-tile necks by retaining only cells in a complete 2x2 square.
## Count the remaining substantial hubs within each connected upper component.
func _hubs(floors: Dictionary, width: float) -> void:
	var remaining := floors.duplicate()
	var widest := 0
	var thin := 0
	while remaining:
		var component := _component(remaining)
		var core: Dictionary = {}
		for cell: Vector2i in component:
			if (
				component.has(cell + Vector2i.RIGHT)
				and component.has(cell + Vector2i.DOWN)
				and component.has(cell + Vector2i.ONE)
			):
				for offset: Vector2i in [
					Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE
				]:
					core[cell + offset] = true
		thin += component.size() - core.size()
		var count := 0
		while core:
			var hub := _component(core)
			if hub.size() < 6:
				continue
			count += 1
			var rect := Rect2i(hub.keys()[0], Vector2i.ONE)
			for cell: Vector2i in hub:
				rect = rect.expand(cell).expand(cell + Vector2i.ONE)
			widest = maxi(widest, maxi(rect.size.x, rect.size.y))
		hub_count = maxi(hub_count, count)
	bridge_share = float(thin) / maxi(1, floors.size())
	if hub_count >= 2:
		hub_score = minf(1, 0.4 * width / maxf(1, widest * Layout.CELL)) * _bridge_quality()


func _bridge_quality() -> float:
	return clampf(minf(bridge_share / 0.05, (0.45 - bridge_share) / 0.2), 0, 1)


func _component(remaining: Dictionary) -> Dictionary:
	var stack: Array[Vector2i] = [remaining.keys()[0]]
	var found: Dictionary = {}
	while stack:
		var cell: Vector2i = stack.pop_back()
		if not remaining.erase(cell):
			continue
		found[cell] = true
		for step: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			stack.append(cell + step)
	return found


## Measure in the collider's local frame, including arbitrary segment angles.
func _clearance(point: Vector3) -> float:
	var best := INF
	for piece: Kit.Piece in _walls:
		var delta := point - piece.at
		if absf(delta.y + 1.65) > piece.size.y * 0.5:
			continue
		if piece.yaw != 0:
			delta = delta.rotated(Vector3.UP, -piece.yaw)
		var dx := maxf(0, absf(delta.x) - piece.size.x * 0.5)
		var dz := maxf(0, absf(delta.z) - piece.size.z * 0.5)
		best = minf(best, dx * dx + dz * dz)
	return sqrt(best)


func _traffic(routes: Array, cover: Dictionary) -> void:
	for team: int in routes.size():
		var count := 0
		for route: PackedVector3Array in routes[team]:
			_routes.append(route)
			var visited: Dictionary = {}
			var prev := Vector3i.ZERO
			for p: Vector3 in route:
				var cell := Vector3i(floori(p.x / 4), roundi(p.y / 3), floori(p.z / 4))
				if not visited.has(cell):
					_flow[cell] = _flow.get(cell, 0) + 1
				if not _edges.has(cell):
					_edges[cell] = {}
				if visited and prev != cell:
					_edges[prev][cell] = true
					_edges[cell][prev] = true
				visited[cell] = true
				prev = cell
				_advantage[team] += float(int(cover.has(p))) + clampf(p.y / 3, 0, 1)
				count += 1
		_advantage[team] /= maxi(1, count)


## Include the verified upper bypass. Navigation paths have long straight
## segments, so test distance to the segment instead of its endpoints.
func _active(point: Vector3) -> bool:
	for route: PackedVector3Array in _routes:
		for i: int in range(1, route.size()):
			if (
				(
					Geometry3D
					. get_closest_point_to_segment(point, route[i - 1], route[i])
					. distance_squared_to(point)
				)
				<= 144
			):
				return true
	return false


func _network() -> Vector2:
	var values := _flow.values()
	values.sort()
	var total := 0.0
	var weighted := 0.0
	for i: int in values.size():
		total += values[i]
		weighted += (2 * i + 1 - values.size()) * values[i]
	var unseen := _edges.duplicate()
	var components := 0
	var degree := 0
	while unseen:
		components += 1
		var stack: Array = [unseen.keys()[0]]
		while stack:
			var cell: Vector3i = stack.pop_back()
			if unseen.erase(cell):
				degree += _edges[cell].size()
				stack.append_array(_edges[cell].keys())
	return Vector2(
		(degree * 0.5 - _edges.size() + components) / maxi(1, _edges.size()),
		weighted / maxf(1, values.size() * total)
	)


func _signature(at: Vector3, clearance: Dictionary, entries: int) -> Vector4:
	var sum := Vector2.ZERO
	var count := 0
	for point: Vector3 in clearance:
		if point.distance_to(at) <= 12:
			sum += Vector2(minf(clearance[point] / 12, 1), float(int(point.y >= 1.4)))
			count += 1
	sum /= maxi(1, count)
	var lengths := Vector2.ZERO
	for point: Vector3 in _lengths:
		if point.distance_to(at) <= 12:
			lengths += _lengths[point]
	return Vector4(sum.x, sum.y, lengths.x / maxf(1, lengths.y), entries / 4.0)


func measure(
	layout: Layout,
	check: RefCounted,
	spots: Array[Vector3],
	entries: Array[int],
	cover: Dictionary,
	visibility: Vector2
) -> void:
	if spots.is_empty():
		return
	_traffic(check.routes, cover)
	if not check.transfer.is_empty():
		_routes.append(check.transfer)
	_geometry(layout)
	var clearance: Dictionary = {}
	var mean := 0.0
	var active := 0
	var high := 0
	for p: Vector3 in spots:
		var r := _clearance(p)
		clearance[p] = r
		mean += minf(r, 24)
		spread[0 if r <= 4 else (1 if r <= 8 else 2)] += 1
		if _active(p):
			active += 1
			if p.y >= 1.4:
				high += 1
	spread /= spots.size()
	elevated = float(high) / maxi(1, active)
	utilization = float(active) / spots.size()
	for i: int in layout.objectives.size():
		var sig := _signature(layout.objectives[i].at, clearance, entries[i])
		for other: Vector4 in signatures:
			var diff: Vector4 = (sig - other).abs()
			divergence = maxf(divergence, diff.x + diff.y + diff.z + diff.w)
		signatures.append(sig)
	var entropy := 0.0
	for v: float in [spread.x, spread.y, spread.z]:
		if v > 0:
			entropy -= v * log(v) / log(3)
	var network := _network()
	fingerprint = PackedFloat32Array(
		[
			mean / spots.size() / 24,
			entropy,
			visibility.x,
			elevated * minf(1, zones.size() / 4.0),
			minf(network.x, 1),
			network.y,
			visibility.y,
			0.5 + (_advantage.y - _advantage.x) / 4
		]
	)
	var delta := spread - Vector3(0.30, 0.45, 0.25)
	var clearance_fit := exp(-0.5 * delta.length_squared() / 0.01)
	score = (
		25 * clearance_fit
		+ 15 * pow(coherence, 4)
		+ 15 * hub_score
		+ 15 * _band(low_share)
		+ 10 * _band(elevated) * minf(1, zones.size() / 4.0)
		+ 10 * minf(1, utilization / 0.9)
		+ 10 * minf(1, divergence / 0.5)
	)
	(
		check
		. lines
		. append(
			(
				"wall connections %.1f%% (full-only %.1f%%) / floating upper %d / hubs %d / necks %.1f%%"
				% [
					100 * coherence,
					100 * strict_coherence,
					upper_floating,
					hub_count,
					100 * bridge_share
				]
			)
		)
	)
	check.lines.append(
		(
			"clearance CQB / lane / open: %.1f / %.1f / %.1f %%"
			% [100 * spread.x, 100 * spread.y, 100 * spread.z]
		)
	)
	check.lines.append(
		(
			"active cover %.1f%%, elevated active %.1f%%, utilized %.1f%%, tactical overlooks %d"
			% [100 * low_share, 100 * elevated, 100 * utilization, zones.size()]
		)
	)
	check.lines.append(
		"objective signatures %s, L1 %.3f, interest %.1f/100" % [signatures, divergence, score]
	)
	check.lines.append("fingerprint %s" % str(fingerprint))


func _band(value: float) -> float:
	return clampf(1 - absf(value - clampf(value, 0.15, 0.25)) / 0.15, 0, 1)
