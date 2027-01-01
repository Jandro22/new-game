class_name MovementModel
extends RefCounted
## Infantry velocity rules. Pure functions, so they can be tested without a scene.
## `wish` is the wanted direction on the ground plane, length 0 to 1. Units are metres and seconds.

const GRAVITY: float = 14.0
const WALK_SPEED: float = 4.5
const SPRINT_SPEED: float = 7.0
const CROUCH_SPEED: float = 2.4
const AIM_SPEED: float = 2.8
const GROUND_ACCEL: float = 38.0
const GROUND_DECEL: float = 30.0
## Rate at which speed above the limit bleeds off, so momentum survives a landing briefly.
const OVERSPEED_DECEL: float = 10.0
const AIR_ACCEL: float = 8.0
const JUMP_SPEED: float = 5.4
const SLIDE_MIN_SPEED: float = 5.5
const SLIDE_END_SPEED: float = 3.2
const SLIDE_BOOST: float = 2.0
const SLIDE_MAX_SPEED: float = 13.0
const SLIDE_FRICTION: float = 5.0
const SLIDE_STEER: float = 4.0


static func ground(velocity: Vector3, wish: Vector3, speed: float, delta: float) -> Vector3:
	var flat: Vector3 = horizontal(velocity)
	var target: Vector3 = wish * speed
	var rate: float = GROUND_DECEL if wish.is_zero_approx() else GROUND_ACCEL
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


static func can_start_slide(velocity: Vector3) -> bool:
	return horizontal(velocity).length() >= SLIDE_MIN_SPEED


static func start_slide(velocity: Vector3) -> Vector3:
	var flat: Vector3 = horizontal(velocity)
	var speed: float = minf(flat.length() + SLIDE_BOOST, SLIDE_MAX_SPEED)
	return _with_horizontal(velocity, flat.normalized() * speed)


## Friction slows a slide while gravity along the slope speeds it up.
static func slide(velocity: Vector3, wish: Vector3, floor_normal: Vector3, delta: float) -> Vector3:
	var flat: Vector3 = horizontal(velocity)
	var speed: float = maxf(flat.length() - SLIDE_FRICTION * delta, 0.0)
	flat = flat.normalized() * speed
	flat += horizontal(Vector3.DOWN.slide(floor_normal)) * GRAVITY * delta
	var turned: float = flat.length()
	flat = (flat + wish * SLIDE_STEER * delta).limit_length(minf(turned, SLIDE_MAX_SPEED))
	return _with_horizontal(velocity, flat)


static func horizontal(velocity: Vector3) -> Vector3:
	return Vector3(velocity.x, 0.0, velocity.z)


static func _with_horizontal(velocity: Vector3, flat: Vector3) -> Vector3:
	return Vector3(flat.x, velocity.y, flat.z)
