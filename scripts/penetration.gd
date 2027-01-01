class_name Penetration
extends RefCounted
## What a bullet does to what it meets. Protection is measured in millimetres of steel:
## a layer stops the bullet if it is worth more steel than the bullet can still defeat.

enum Outcome { STOPPED, PENETRATED, RICOCHET }

const REFERENCE_SPEED: float = 850.0
## Millimetres of steel a rifle bullet defeats head-on at the reference speed.
const REFERENCE_DEPTH: float = 9.0
const SPEED_EXPONENT: float = 1.5
## Angle from head-on beyond which hard surfaces deflect the bullet.
const RICOCHET_ANGLE: float = deg_to_rad(72.0)
const RICOCHET_KEEP: float = 0.55
const MIN_SPEED: float = 60.0

## Steel equivalence per millimetre of material. Anything unlisted stops bullets dead.
const MATERIALS: Dictionary[StringName, float] = {
	&"steel": 1.0,
	&"concrete": 0.12,
	&"wood": 0.04,
	&"flesh": 0.008,
}
## Rock is unlisted above: a bullet never gets through, but a grazing one glances off.
const HARD: Array[StringName] = [&"steel", &"concrete", &"rock"]


class Result:
	extends RefCounted
	var outcome: Outcome = Outcome.STOPPED
	## Velocity after the layer. Zero when stopped.
	var velocity: Vector3 = Vector3.ZERO


static func depth_at(speed: float) -> float:
	return REFERENCE_DEPTH * pow(speed / REFERENCE_SPEED, SPEED_EXPONENT)


## Resolves one layer. `normal` points out of the surface, `protection` is steel millimetres
## measured head-on; a slanted hit has more of it in the way.
static func resolve(velocity: Vector3, normal: Vector3, protection: float, hard: bool) -> Result:
	var result: Result = Result.new()
	var speed: float = velocity.length()
	var cosine: float = clampf(-velocity.dot(normal) / maxf(speed, 0.001), 0.0, 1.0)
	if hard and acos(cosine) > RICOCHET_ANGLE:
		result.outcome = Outcome.RICOCHET
		result.velocity = velocity.bounce(normal) * RICOCHET_KEEP
	else:
		var depth: float = depth_at(speed)
		var needed: float = protection / maxf(cosine, 0.1)
		if needed < depth:
			result.outcome = Outcome.PENETRATED
			result.velocity = velocity * sqrt(1.0 - needed / depth)
	if result.velocity.length() < MIN_SPEED:
		result.outcome = Outcome.STOPPED
		result.velocity = Vector3.ZERO
	return result


## Distance to leave a box, from a point on or inside it, along a unit direction (box space).
static func box_exit(point: Vector3, direction: Vector3, size: Vector3) -> float:
	var out: float = INF
	for axis: int in 3:
		if absf(direction[axis]) < 0.000001:
			continue
		var face: float = signf(direction[axis]) * size[axis] * 0.5
		out = minf(out, (face - point[axis]) / direction[axis])
	return maxf(out, 0.0) if is_finite(out) else 0.0
