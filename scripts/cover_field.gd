class_name CoverField
extends RefCounted
## Places to take cover, and which one suits a soldier. Holds no scene nodes.

## How far from a wall's face a soldier stands to use it.
const STAND_OFF: float = 0.7
const POINT_SPACING: float = 1.2
## Farthest a soldier will run to a single piece of cover.
const REACH: float = 20.0
## Score for each metre a point stands above the threat, up to a storey.
const HEIGHT_VALUE: float = 4.0

var points: Array[Vector3] = []
# Normal points from protection toward the soldier. Favour a firing edge and
# threats across the wall, then verify the actual protection with physics.
var _normals: Dictionary[Vector3,Vector3] = {}
var _firing: Dictionary[Vector3,bool] = {}
var _buckets: Dictionary[Vector2i,Array] = {}
var _claims: Dictionary[int, int] = {}
## Points whose cover has since been destroyed.
var _gone: Dictionary[Vector3, bool] = {}
var _hollows: Array[Vector3] = []


## Sample the faces in world space, with inset end positions for peeking.
func add_wall(centre: Vector3, size: Vector3, yaw: float = 0.0, segment: bool = false) -> void:
	var x_long := segment or size.x >= size.z
	var axis := Vector3.RIGHT if x_long else Vector3.BACK
	var half := axis.rotated(Vector3.UP, yaw) * (size.x if x_long else size.z) * 0.5
	var base := centre - Vector3.UP * size.y * 0.5
	add_segment(base - half, base + half, size.z if x_long else size.x, size.y)


func add_segment(a: Vector3, b: Vector3, depth: float, height: float) -> void:
	var length := a.distance_to(b)
	if length < 0.001:
		return
	var tangent := (b - a) / length
	var normal := Vector3(-tangent.z, 0, tangent.x)
	var count := maxi(floori(length / POINT_SPACING + 0.0001), 1)
	var inset := minf(0.67, length * 0.5)
	for i: int in count:
		var t := float(i) / (count - 1) if count > 1 else 0.5
		var centre := a + tangent * lerpf(inset, length - inset, t)
		for side: float in [-1.0, 1.0]:
			var outward := normal * side
			var point := centre + outward * (depth * 0.5 + STAND_OFF)
			points.append(point)
			_normals[point] = outward
			if height < 2 or length < 2 or (length > 4.01 and i in [0, count - 1]):
				_firing[point] = true


## A hole in the ground is somewhere to get down in.
func add_hollow(at: Vector3) -> void:
	if is_hollow(at):
		return
	# Before the first prune there are no buckets, and it will file this one with the rest.
	if not _buckets.is_empty():
		var key := _bucket(at)
		if not _buckets.has(key):
			_buckets[key] = []
		_buckets[key].append(points.size())
	points.append(at)
	_hollows.append(at)


func is_hollow(at: Vector3) -> bool:
	for hollow: Vector3 in _hollows:
		if hollow.distance_squared_to(at) < 1.5 * 1.5:
			return true
	return false


## Drops points nobody can stand on. Call before any point is claimed.
func prune(is_reachable: Callable) -> void:
	var kept: Array[Vector3] = []
	for point: Vector3 in points:
		if is_reachable.call(point):
			kept.append(point)
	points = kept
	_buckets.clear()
	for i: int in points.size():
		var key := _bucket(points[i])
		if not _buckets.has(key):
			_buckets[key] = []
		_buckets[key].append(i)
	_claims.clear()


func _bucket(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / REACH), floori(p.z / REACH))


func firing_points() -> Array[Vector3]:
	return points.filter(
		func(point: Vector3) -> bool: return _firing.has(point) and not _gone.has(point)
	)


## Forgets the cover about a place whose wall is down, and whoever had claimed it.
func spoil(at: Vector3, radius: float) -> void:
	for i: int in points.size():
		var flat := Vector2(points[i].x - at.x, points[i].z - at.z)
		if flat.length() < radius:
			_gone[points[i]] = true
			_claims.erase(i)


func _nearby(point: Vector3) -> Array:
	if _buckets.is_empty():
		return range(points.size())
	var result: Array = []
	var centre := _bucket(point)
	for x: int in [-1, 0, 1]:
		for z: int in [-1, 0, 1]:
			result.append_array(_buckets.get(centre + Vector2i(x, z), []))
	return result


## The best free, protected point, or -1. `is_protected` takes a point and returns a bool.
## With `push` set, only points clearly closer to the threat than `from` will do.
func choose(
	from: Vector3,
	threat: Vector3,
	wanted_range: float,
	push: bool,
	owner: int,
	is_protected: Callable,
	height_weight: float = HEIGHT_VALUE
) -> int:
	var best: int = -1
	var best_score: float = -INF
	var now: float = from.distance_to(threat)
	for i: int in _nearby(from):
		if _claims.get(i, owner) != owner or _gone.has(points[i]):
			continue
		var travel: float = from.distance_to(points[i])
		var gap: float = points[i].distance_to(threat)
		if travel > REACH or travel < 1.0 or (push and gap > now - 3.0):
			continue
		var score: float = -absf(gap - wanted_range) - travel * 0.4
		score += clampf(points[i].y - threat.y, 0.0, 3.0) * height_weight
		var normal: Vector3 = _normals.get(points[i], Vector3.ZERO)
		score += 3.0 * normal.dot(threat.direction_to(points[i]))
		if _firing.has(points[i]):
			score += 4.0
		# The protection test casts rays, so only run it for a point that could win.
		if score > best_score and (_hollows.has(points[i]) or is_protected.call(points[i])):
			best = i
			best_score = score
	return best


## Reserves a point so two soldiers do not share it. Each owner holds one at a time.
func claim(index: int, owner: int) -> void:
	release(owner)
	if index >= 0:
		_claims[index] = owner


func release(owner: int) -> void:
	for index: int in _claims.keys():
		if _claims[index] == owner:
			_claims.erase(index)
