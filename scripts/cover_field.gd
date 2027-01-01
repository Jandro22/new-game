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
var _claims: Dictionary[int, int] = {}


## Adds points at the foot of both long sides of a wall aligned to X or Z.
func add_wall(centre: Vector3, size: Vector3) -> void:
	var along: Vector3 = Vector3.RIGHT if size.x >= size.z else Vector3.BACK
	var across: Vector3 = Vector3.BACK if size.x >= size.z else Vector3.RIGHT
	var length: float = maxf(size.x, size.z)
	var depth: float = minf(size.x, size.z)
	var count: int = maxi(floori(length / POINT_SPACING), 1)
	for i: int in count:
		var offset: float = ((i + 0.5) / count - 0.5) * length
		for side: float in [-1.0, 1.0]:
			var point: Vector3 = centre + along * offset + across * side * (depth * 0.5 + STAND_OFF)
			points.append(Vector3(point.x, centre.y - size.y * 0.5, point.z))


## Drops points nobody can stand on. Call before any point is claimed.
func prune(is_reachable: Callable) -> void:
	var kept: Array[Vector3] = []
	for point: Vector3 in points:
		if is_reachable.call(point):
			kept.append(point)
	points = kept
	_claims.clear()


## The best free, protected point, or -1. `is_protected` takes a point and returns a bool.
## With `push` set, only points clearly closer to the threat than `from` will do.
func choose(
	from: Vector3,
	threat: Vector3,
	wanted_range: float,
	push: bool,
	owner: int,
	is_protected: Callable
) -> int:
	var best: int = -1
	var best_score: float = -INF
	var now: float = from.distance_to(threat)
	for i: int in points.size():
		if _claims.get(i, owner) != owner:
			continue
		var travel: float = from.distance_to(points[i])
		var gap: float = points[i].distance_to(threat)
		if travel > REACH or travel < 1.0 or (push and gap > now - 3.0):
			continue
		var score: float = -absf(gap - wanted_range) - travel * 0.4
		score += clampf(points[i].y - threat.y, 0.0, 3.0) * HEIGHT_VALUE
		# The protection test casts rays, so only run it for a point that could win.
		if score > best_score and is_protected.call(points[i]):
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
