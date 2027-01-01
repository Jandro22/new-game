class_name Ballistics
extends RefCounted
## Point-mass flight under gravity and air drag (drag grows with the square of speed).

const GRAVITY: float = 9.81
const MAX_STEP: float = 1.0 / 240.0
const SPEED_OF_SOUND: float = 343.0
## How drag changes with speed, after the G7 curve, as a share of its value at Mach 2.3.
const MACH: Array[float] = [0.8, 0.95, 1.05, 1.2, 1.5, 2.0, 2.5, 3.5]
const FACTOR: Array[float] = [0.5, 0.9, 1.4, 1.38, 1.22, 1.07, 0.97, 0.85]


## What to multiply a round's drag by at a speed through the air.
static func wave_drag(speed: float) -> float:
	var mach: float = speed / SPEED_OF_SOUND
	if mach <= MACH[0]:
		return FACTOR[0]
	for i: int in range(1, MACH.size()):
		if mach <= MACH[i]:
			return lerpf(FACTOR[i - 1], FACTOR[i], inverse_lerp(MACH[i - 1], MACH[i], mach))
	return FACTOR[-1]


## Advances one projectile and returns [position, velocity].
static func advance(
	position: Vector3, velocity: Vector3, drag: float, delta: float, wind: Vector3 = Vector3.ZERO
) -> Array[Vector3]:
	var steps: int = maxi(ceili(delta / MAX_STEP), 1)
	var step: float = delta / steps
	# Speed barely changes within a tick, so the curve is read once.
	var felt: float = drag * wave_drag((velocity - wind).length())
	for i: int in steps:
		var air: Vector3 = velocity - wind
		var accel: Vector3 = Vector3.DOWN * GRAVITY - air * air.length() * felt
		position += velocity * step + accel * (0.5 * step * step)
		velocity += accel * step
	return [position, velocity]


## Height relative to the bore line after flying `distance` metres forward. Negative is drop.
static func height_at(speed: float, drag: float, angle: float, distance: float) -> float:
	var position: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3(0.0, sin(angle), -cos(angle)) * speed
	while -position.z < distance and velocity.z < -1.0:
		var before: Vector3 = position
		var next: Array[Vector3] = advance(position, velocity, drag, MAX_STEP)
		position = next[0]
		velocity = next[1]
		if -position.z >= distance:
			return lerpf(before.y, position.y, inverse_lerp(-before.z, -position.z, distance))
	return position.y


## Launch angle above the sight line that puts the bullet on it at `distance`.
static func zero_angle(speed: float, drag: float, distance: float) -> float:
	var angle: float = 0.0
	for i: int in 4:
		angle -= atan(height_at(speed, drag, angle, distance) / distance)
	return angle
