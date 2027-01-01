class_name RoadNet
extends RefCounted
## Every road on the continent, shaped only when someone comes near. Safe to use from threads.

const ROAD: float = 4.0
## Flat ground to each side of the middle, and how steeply cuttings and banks rise from it
## (34 degrees, the angle loose earth settles at).
const BED: float = 8.0
const REPOSE: float = 0.67
## How far a road changes the ground around it.
const REACH: float = 45.0
## Roads beside a river keep this far from its edge.
const SETBACK: float = 75.0
const BUCKET: float = 80.0
const BORE_HALF: float = 5.0
const BORE_HEIGHT: float = 6.0

## How far out from a pad the land eases back to its own shape.
const PAD_EASE: float = 60.0
var land: Terrain
var rivers: Rivers
## Level ground under settlements: globe x, z, height and half width. Roads come down to meet it.
var pads: Array[Vector4] = []
## By grid point: [other point, trade], busiest first.
var _joined: Dictionary[int, Array] = {}
var _shapes: Dictionary[Vector2i, RoadShape] = {}
var _spurs: Dictionary[RoadShape, Array] = {}
var _lock: Mutex = Mutex.new()


static func on(continent: Continent) -> RoadNet:
	var made: RoadNet = RoadNet.new()
	made.land = continent.land
	made.rivers = Rivers.on(continent.land)
	for link: Array in continent.transport.links():
		if link[2] == Transport.Mode.ROAD:
			made._joined.get_or_add(link[0], []).append([link[1], link[3]])
			made._joined.get_or_add(link[1], []).append([link[0], link[3]])
	for point: int in made._joined:
		made._joined[point].sort_custom(
			func(a: Array, b: Array) -> bool: return a[1] > b[1] or (a[1] == b[1] and a[0] < b[0])
		)
	return made


func set_pads(level: Array[Vector4]) -> void:
	if level == pads:
		return
	_lock.lock()
	pads = level
	_shapes.clear()
	_spurs.clear()
	_lock.unlock()


## 0 on a pad, 1 clear of it.
static func clear_of(at: Vector2, pad: Vector4) -> float:
	var offset: Vector2 = (at - Vector2(pad.x, pad.y)).abs()
	return smoothstep(pad.w, pad.w + PAD_EASE, maxf(offset.x, offset.y))


## Where roads meet near a grid point: on the left bank if a river runs through it.
func place(point: int) -> Vector2:
	return land.point_of(point) + _setback(point)


func _setback(point: int) -> Vector2:
	if not rivers.has_river(point):
		return Vector2.ZERO
	var flow: Vector2 = land.point_of(land.receivers[point]) - land.point_of(point)
	return flow.normalized().orthogonal() * (land.river_width(point) * 0.5 + SETBACK)


## The road between two neighbouring grid points, from the lower-numbered one.
func shape(a: int, b: int) -> RoadShape:
	var key: Vector2i = Vector2i(mini(a, b), maxi(a, b))
	_lock.lock()
	if not _shapes.has(key):
		_shapes[key] = _build(key)
	var found: RoadShape = _shapes[key]
	_lock.unlock()
	return found


func _build(key: Vector2i) -> RoadShape:
	var base: Vector2 = land.point_of(key.x)
	var from: Vector2 = _setback(key.x)
	var to: Vector2 = land.point_of(key.y) - base + _setback(key.y)
	var road: RoadShape = RoadShape.build(
		rivers, base, from, to, _heading(key.x, key.y), -_heading(key.y, key.x)
	)
	_settle(road)
	return road


## Lays a road flat across settlements. Their own streets take over well inside them.
func _settle(road: RoadShape) -> void:
	for pad: Vector4 in pads:
		for i: int in road.points.size():
			var point: Vector3 = road.points[i]
			var at: Vector2 = road.base + Vector2(point.x, point.z)
			var mix: float = clear_of(at, pad)
			if mix >= 1.0:
				continue
			road.points[i] = Vector3(point.x, lerpf(pad.z + 0.02, point.y, mix), point.z)
			if i < road.kinds.size():
				road.kinds[i] = RoadShape.Kind.GROUND
			# The truck stops 138 m out, so the surface reaches just past that.
			var offset: Vector2 = (at - Vector2(pad.x, pad.y)).abs()
			if maxf(offset.x, offset.y) < pad.w - 16.0:
				road.buried[i] = true


## Which way a road leaves a point. The two busiest run straight through; the rest join them.
func _heading(point: int, toward: int) -> Vector2:
	var ways: Array = _joined[point]
	var own: Vector2 = (place(toward) - place(point)).normalized()
	if ways.size() < 2 or (toward != ways[0][0] and toward != ways[1][0]):
		return own
	var other: int = ways[1][0] if toward == ways[0][0] else ways[0][0]
	var through: Vector2 = own - (place(other) - place(point)).normalized()
	return through.normalized() if through.length() > 0.4 else own


## Every road that could touch an area.
func shapes_in(area: Rect2) -> Array[RoadShape]:
	var found: Array[RoadShape] = []
	var wide: Rect2 = area.grow(RoadShape.ROOM)
	var half: int = (land.side - 1) >> 1
	var first: Vector2i = Vector2i((wide.position / land.spacing).floor()) + Vector2i.ONE * half
	var last: Vector2i = Vector2i((wide.end / land.spacing).ceil()) + Vector2i.ONE * half
	var seen: Dictionary[Vector2i, bool] = {}
	for x: int in range(first.x, last.x + 1):
		for y: int in range(first.y, last.y + 1):
			var point: int = x + y * land.side
			for way: Array in _joined.get(point, []):
				var key: Vector2i = Vector2i(mini(point, way[0]), maxi(point, way[0]))
				if not seen.has(key):
					seen[key] = true
					found.append(shape(key.x, key.y))
	return found


## The side tracks that leave a road.
func tracks_off(road: RoadShape) -> Array:
	_lock.lock()
	if not _spurs.has(road):
		_spurs[road] = TrackNet.off(road, rivers, pads)
	var found: Array = _spurs[road]
	_lock.unlock()
	return found


## The line driven along a chain of grid points, measured from `origin`.
func line(chain: PackedInt32Array, origin: Vector2) -> PackedVector3Array:
	var found: PackedVector3Array = PackedVector3Array()
	for i: int in chain.size() - 1:
		var road: RoadShape = shape(chain[i], chain[i + 1])
		var part: PackedVector3Array = road.points.duplicate()
		if chain[i] > chain[i + 1]:
			part.reverse()
		var shift: Vector2 = road.base - origin
		for j: int in range(0 if i == 0 else 1, part.size()):
			found.append(part[j] + Vector3(shift.x, 0.0, shift.y))
	return found


## The roads near one patch of ground, indexed so each point checks only a few stretches.
class Patch:
	extends RefCounted
	var net: RoadNet
	## By bucket: [start, end, kind], measured from `origin`.
	var stretches: Dictionary[Vector2i, Array] = {}
	var origin: Vector2
	var pads: Array[Vector4] = []
	## By bucket: [start, end, distance along the track], y being the bed's height.
	var tracks: Dictionary[Vector2i, Array] = {}
	var segments: Array[Array] = []

	func height(at: Vector2) -> float:
		var high: float = net.rivers.ground(origin + at)
		for pad: Vector4 in pads:
			var mix: float = RoadNet.clear_of(origin + at, pad)
			if mix == 0.0:
				return pad.z - 0.02
			high = lerpf(pad.z - 0.02, high, mix)
		for stretch: Array in stretches.get(Vector2i((at / BUCKET).floor()), []):
			if stretch[2] != RoadShape.Kind.GROUND:
				continue
			var near: Vector2 = _near(at, stretch)
			if near.x < REACH:
				var slope: float = maxf(near.x - BED, 0.0) * REPOSE
				high = clampf(high, near.y - 0.3 - slope, near.y - 0.3 + slope)
		return high

	## The ground with its small shape: what is drawn and stood on.
	func detailed(at: Vector2) -> float:
		var globe: Vector2 = origin + at
		var high: float = height(at)
		var clear: float = 1.0
		for pad: Vector4 in pads:
			clear = minf(clear, RoadNet.clear_of(globe, pad))
		if clear == 0.0 or high < 1.0:
			return high
		var road: float = road_distance(at)
		var track: Vector2 = track_near(at)
		var rough: float = clear * smoothstep(7.5, 16.0, road) * smoothstep(1.5, 5.0, track.x)
		rough *= smoothstep(0.0, 12.0, net.rivers.edge(globe).x)
		if rough > 0.0:
			var hard: float = net.land.field_at(net.land.hardness, globe)
			rough *= GroundDetail.relief(globe, net.land.slope(globe), hard)
		if track.x < 6.0 and road > RoadNet.BED:
			high = lerpf(track.y - 0.1, high, smoothstep(2.0, 6.0, track.x))
		return high + rough - GroundDetail.ditch(road) * clear

	## Distance to the middle of the nearest road lying on the ground.
	func road_distance(at: Vector2) -> float:
		var best: float = INF
		for stretch: Array in stretches.get(Vector2i((at / BUCKET).floor()), []):
			if stretch[2] == RoadShape.Kind.GROUND:
				best = minf(best, _near(at, stretch).x)
		return best

	## Distance to the nearest side track, and the height of its bed there.
	func track_near(at: Vector2) -> Vector2:
		var best := Vector2(INF, 0.0)
		for segment: Array in tracks.get(Vector2i((at / BUCKET).floor()), []):
			var near: Vector2 = _near(at, segment)
			if near.x < best.x:
				best = near
		return best

	## Whether ground here, between two heights, would fill a tunnel.
	func in_bore(at: Vector2, low: float, high: float) -> bool:
		for stretch: Array in stretches.get(Vector2i((at / BUCKET).floor()), []):
			if stretch[2] != RoadShape.Kind.TUNNEL:
				continue
			var near: Vector2 = _near(at, stretch)
			if (
				near.x < BORE_HALF + 2.0
				and low < near.y + BORE_HEIGHT + 0.5
				and high > near.y - 0.2
			):
				return true
		return false

	## Distance to a stretch, and the road's height there.
	func _near(at: Vector2, stretch: Array) -> Vector2:
		var from: Vector3 = stretch[0]
		var to: Vector3 = stretch[1]
		var a: Vector2 = Vector2(from.x, from.z)
		var along: Vector2 = Vector2(to.x, to.z) - a
		var t: float = clampf((at - a).dot(along) / along.length_squared(), 0.0, 1.0)
		return Vector2(at.distance_to(a + along * t), lerpf(from.y, to.y, t))


func patch(area: Rect2, origin: Vector2) -> Patch:
	var made: Patch = Patch.new()
	made.net = self
	made.origin = origin
	for pad: Vector4 in pads:
		if area.grow(pad.w + PAD_EASE).has_point(Vector2(pad.x, pad.y)):
			made.pads.append(pad)
	var wide: Rect2 = Rect2(area.position - origin, area.size).grow(REACH + BUCKET)
	for road: RoadShape in shapes_in(area):
		for track: TrackNet.Track in tracks_off(road):
			_index_track(made, track, wide)
		var shift: Vector2 = road.base - origin
		var offset: Vector3 = Vector3(shift.x, 0.0, shift.y)
		for i: int in road.points.size() - 1:
			var a: Vector3 = road.points[i] + offset
			if not wide.has_point(Vector2(a.x, a.z)):
				continue
			var stretch: Array = [a, road.points[i + 1] + offset, road.kinds[i]]
			var around: Rect2 = Rect2(a.x, a.z, 0.0, 0.0).grow(REACH + RoadShape.SPACING)
			var first: Vector2i = Vector2i((around.position / BUCKET).floor())
			var last: Vector2i = Vector2i((around.end / BUCKET).floor())
			for x: int in range(first.x, last.x + 1):
				for y: int in range(first.y, last.y + 1):
					made.stretches.get_or_add(Vector2i(x, y), []).append(stretch)
	return made


func _index_track(made: Patch, track: TrackNet.Track, wide: Rect2) -> void:
	var offset := Vector3(made.origin.x, 0.0, made.origin.y)
	for i: int in track.points.size() - 1:
		var a: Vector3 = track.points[i] - offset
		if not wide.has_point(Vector2(a.x, a.z)):
			continue
		var segment: Array = [a, track.points[i + 1] - offset, i]
		made.segments.append(segment)
		var around: Rect2 = Rect2(a.x, a.z, 0.0, 0.0).grow(12.0)
		var first: Vector2i = Vector2i((around.position / BUCKET).floor())
		var last: Vector2i = Vector2i((around.end / BUCKET).floor())
		for x: int in range(first.x, last.x + 1):
			for y: int in range(first.y, last.y + 1):
				made.tracks.get_or_add(Vector2i(x, y), []).append(segment)
