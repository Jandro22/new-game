class_name MovementModel
extends RefCounted
## Infantry velocity rules. Pure functions, so they can be tested without a scene.
## `wish` is the wanted direction on the ground plane, length 0 to 1. Units are metres and seconds.

const GRAVITY: float = 19.0
const WALK_SPEED: float = 4.5
const SPRINT_SPEED: float = 7.0
const CROUCH_SPEED: float = 2.4
const AIM_SPEED: float = 2.8
const GROUND_ACCEL: float = 20.0
const GROUND_DECEL: float = 16.0
const REVERSE_DECEL: float = 12.0
## Rate at which speed above the limit bleeds off, so momentum survives a landing briefly.
const OVERSPEED_DECEL: float = 10.0
const AIR_ACCEL: float = 8.0
const JUMP_SPEED: float = 4.14
const DIVE_MIN_SPEED: float = 5.0
const DIVE_DURATION: float = 0.55
const DIVE_DISTANCE: float = 1.5


static func ground(velocity: Vector3, wish: Vector3, speed: float, delta: float) -> Vector3:
	var flat: Vector3 = horizontal(velocity)
	var target: Vector3 = wish * speed
	var rate: float = GROUND_DECEL if wish.is_zero_approx() else GROUND_ACCEL
	if wish.dot(flat) < 0.0:
		rate = REVERSE_DECEL
	if flat.length() > speed + 0.1 and wish.dot(flat) > 0.0:
		rate = OVERSPEED_DECEL
	return _with_horizontal(velocity, flat.move_toward(target, rate * delta))


## Steering in the air never adds speed beyond what you already carry (or a walk).
static func air(velocity: Vector3, wish: Vector3, delta: float) -> Vector3:
	var flat: Vector3 = horizontal(velocity)
	var limit: float = maxf(flat.length(), WALK_SPEED)
	var out: Vector3 = _with_horizontal(
		velocity, (flat + wish * AIR_ACCEL * delta).limit_length(limit)
	)
	out.y -= GRAVITY * delta
	return out


static func horizontal(velocity: Vector3) -> Vector3:
	return Vector3(velocity.x, 0.0, velocity.z)


static func _with_horizontal(velocity: Vector3, flat: Vector3) -> Vector3:
	return Vector3(flat.x, velocity.y, flat.z)
