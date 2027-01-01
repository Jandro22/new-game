class_name TrackNet
extends RefCounted
## Side roads: dirt tracks that leave a main road and wind off along the easiest ground. Each one
## follows from its road alone, so it is the same every time. Safe to use from threads.

## Road points between junctions (they are RoadShape.SPACING apart).
const EVERY: int = 45
const STEP: float = 14.0
const TURNS: Array[float] = [0.0, -0.17, 0.17, -0.36, 0.36]
const STEEPEST: float = 0.16


class Track:
	extends RefCounted
	## Map x, height of its bed, map z.
	var points: PackedVector3Array = []


static func off(road: RoadShape, rivers: Rivers, pads: Array[Vector4]) -> Array[Track]:
	var found: Array[Track] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector4(road.base.x, road.base.y, road.length, 1.0))
	var i: int = rng.randi_range(8, EVERY)
	while i < road.points.size() - 8:
		var track: Track = _walk(road, i, rivers, pads, rng)
		if track.points.size() > 5:
			found.append(track)
		i += EVERY + rng.randi_range(-12, 20)
	return found


static func _walk(
	road: RoadShape, i: int, rivers: Rivers, pads: Array[Vector4], rng: RandomNumberGenerator
) -> Track:
	var track := Track.new()
	if road.kinds[i] != RoadShape.Kind.GROUND or road.buried.has(i):
		return track
	var point: Vector3 = road.points[i]
	var along: Vector3 = road.points[i + 1] - road.points[i - 1]
	var heading: float = (
		Vector2(along.x, along.z).angle()
		+ (PI * 0.5) * (1.0 if rng.randf() < 0.5 else -1.0)
		+ rng.randf_range(-0.35, 0.35)
	)
	var here: Vector2 = road.base + Vector2(point.x, point.z)
	var high: float = point.y - 0.3
	var spine := Curve2D.new()
	spine.bake_interval = 4.0
	spine.add_point(here)
	var bend: float = 0.0
	for step: int in rng.randi_range(10, 30):
		var best: float = INF
		var turn: float = 0.0
		for option: float in TURNS:
			var next: Vector2 = here + Vector2.from_angle(heading + option) * STEP
			var cost: float = absf(rivers.ground(next) - high) / STEP * 14.0
			cost += absf(option - bend) * 1.5 + rng.randf() * 0.5
			if cost < best:
				best = cost
				turn = option
		var ahead: Vector2 = here + Vector2.from_angle(heading + turn) * STEP
		var level: float = rivers.ground(ahead)
		# The first steps may drop off the road's own bank.
		if step > 3 and absf(level - high) / STEP > STEEPEST:
			break
		if rivers.edge(ahead).x < 10.0 or _on_pad(ahead, pads):
			break
		heading += turn
		bend = turn
		var handle := Vector2.from_angle(heading) * STEP * 0.35
		spine.add_point(ahead, -handle, handle)
		here = ahead
		high = level
	if spine.point_count < 3:
		return track
	var line: PackedVector2Array = []
	var length: float = spine.get_baked_length()
	var count: int = ceili(length / 5.0)
	for k: int in count + 1:
		line.append(spine.sample_baked(length * k / count))
	# The bed is the ground smoothed, starting at the road's own height.
	for k: int in line.size():
		var total: float = 0.0
		var reach: int = 0
		for j: int in range(maxi(k - 3, 0), mini(k + 4, line.size())):
			total += rivers.ground(line[j])
			reach += 1
		var bed: float = lerpf(point.y - 0.3, total / reach, smoothstep(0.0, 8.0, float(k)))
		track.points.append(Vector3(line[k].x, bed, line[k].y))
	return track


static func _on_pad(at: Vector2, pads: Array[Vector4]) -> bool:
	return pads.any(func(pad: Vector4) -> bool: return RoadNet.clear_of(at, pad) < 0.5)
