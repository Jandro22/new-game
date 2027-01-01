class_name Craters
extends RefCounted
## The shape a burst leaves in the ground. Craters are (x, z, radius); safe to use from threads.

## Crater radius by Ordnance.Kind; a grenade only scorches.
const RADII: Array[float] = [1.8, 3.2, 0.0, 1.2]
const DEPTH: float = 0.28
const DEEPEST: float = 0.9
const RIM: float = 0.28
## Raised earth ends this many radii out.
const SPREAD: float = 1.5
## How many the campaign remembers; the oldest fill in.
const MOST: int = 600


## Height to add at a place. Overlapping bursts do not dig without limit: the deepest wins.
static func offset(craters: PackedVector3Array, at: Vector2) -> float:
	var hollow: float = 0.0
	var heap: float = 0.0
	for crater: Vector3 in craters:
		var radius: float = crater.z
		var away: float = at.distance_to(Vector2(crater.x, crater.y))
		if away >= radius * SPREAD:
			continue
		var depth: float = minf(radius * DEPTH, DEEPEST)
		var rim: float = depth * RIM
		if away < radius:
			hollow = minf(hollow, -depth + (depth + rim) * pow(away / radius, 2.0))
		else:
			heap = maxf(heap, rim * (1.0 - (away - radius) / (radius * (SPREAD - 1.0))))
	return hollow if hollow < 0.0 else heap
