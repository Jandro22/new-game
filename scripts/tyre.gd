class_name Tyre
extends RefCounted
## Tyre, engine and air formulas for heavy vehicles. SI units throughout.

const AIR_DENSITY: float = 1.225
const GRAVITY: float = 9.81
## A heavy tyre's rated load, and the share of grip it loses for each rated load above that.
const RATED_LOAD: float = 17000.0
const LOAD_LOSS: float = 0.15


## Pacejka's "magic formula": force over load, from slip. The peak sits near a slip of 0.15.
static func grip(slip: float, friction: float, stiffness: float = 10.0) -> float:
	var x: float = stiffness * slip
	return friction * sin(1.5 * atan(x - 0.2 * (x - atan(x))))


## Rubber grips less per newton the harder it is pressed.
static func load_factor(load: float) -> float:
	return clampf(1.0 - LOAD_LOSS * (load / RATED_LOAD - 1.0), 0.7, 1.12)


## Shares one tyre's grip between driving and cornering (the friction circle).
static func within_circle(force: Vector2, limit: float) -> Vector2:
	return force.limit_length(maxf(limit, 0.0))


## Torque of a turbo diesel: strongest at `best` turns, and none past `most`.
static func engine_torque(rpm: float, peak: float, best: float, most: float) -> float:
	if rpm > most:
		return 0.0
	var away: float = (rpm - best) / best
	return peak * clampf(1.0 - 0.55 * away * away, 0.3, 1.0)


static func drag(speed: float, drag_area: float) -> float:
	return 0.5 * AIR_DENSITY * drag_area * speed * speed
