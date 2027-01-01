class_name Bot
extends RefCounted
## Drives one soldier: run to cover, duck, rise to shoot, and move up when nothing is in sight.

enum State { MOVE, HIDE, PEEK }

const RUN_SPEED: float = 3.8
## A run that takes longer than this has gone wrong, so the bot gives up on it.
const MAX_RUN_TIME: float = 7.0
const TURN_SPEED: float = 9.0
const CROUCH_RATE: float = 5.0
const THINK_INTERVAL: float = 0.25
const REACTION_TIME: float = 0.45
const MEMORY_TIME: float = 8.0
const SPREAD: float = 0.022
const BURST: int = 4
const BURST_PAUSE: float = 0.6
const WANTED_RANGE: float = 16.0
## Farther than this from the enemy, a bot moves up after a couple of looks from one spot.
const LONG_RANGE: float = 24.0
const PEEKS_PER_SPOT: int = 2
## Bots stay at least this far from one another and from the player.
const SPACING: float = 0.8
const STAND_EYE: float = 1.72

var soldier: Soldier
var state: State = State.HIDE
var weapon: Weapon = Weapon.new()
## What the bot can see right now: a SoldierPart or the Player.
var target: Node3D

var _field: CoverField
var _skirmish: Skirmish
var _path: PackedVector3Array = PackedVector3Array()
var _step: int = 0
var _timer: float = 0.0
var _think: float = 0.0
var _reaction: float = REACTION_TIME
var _burst_left: int = BURST
var _pause: float = 0.0
var _last_seen: Vector3
var _age: float = INF
var _health: float = 100.0
var _crouch: float = 0.0
var _stride: float = 0.0
var _saw_something: bool = false
var _peeks: int = 0


func _init(body: Soldier, skirmish: Skirmish, field: CoverField) -> void:
	soldier = body
	_skirmish = skirmish
	_field = field
	_think = skirmish.rng.randf() * THINK_INTERVAL
	_timer = skirmish.rng.randf_range(0.1, 0.8)
	weapon.rounds_per_minute = 500.0


func step(delta: float) -> void:
	if not soldier.is_alive():
		return
	_age += delta
	_think -= delta
	if _think <= 0.0:
		_think = THINK_INTERVAL
		_look()
	if soldier.health < _health:
		_health = soldier.health
		_react_to_hit()

	_timer -= delta
	var running: bool = false
	match state:
		State.MOVE:
			running = _follow_path(delta)
			if not running or _timer <= 0.0:
				_enter(State.HIDE, _skirmish.rng.randf_range(0.4, 1.2))
		State.HIDE:
			if _timer <= 0.0:
				_enter(State.PEEK, _skirmish.rng.randf_range(1.6, 3.0))
		State.PEEK:
			if _timer <= 0.0:
				_end_peek()

	_crouch = move_toward(_crouch, 1.0 if state == State.HIDE else 0.0, CROUCH_RATE * delta)
	_stride += delta * RUN_SPEED * 2.4 if running else 0.0
	soldier.set_motion(_crouch, _stride, 1.0 if running else 0.0)
	if target != null and is_instance_valid(target) and state != State.HIDE:
		_face(target.global_position - soldier.position, delta)
		_shoot(delta, 3.0 if running else 1.0)
	else:
		_reaction = REACTION_TIME
		weapon.tick(delta, false)


## Whether a wall or crate stands between the threat's eyes and someone crouched at `point`.
func is_protected(point: Vector3) -> bool:
	var eye: Vector3 = _threat() + Vector3.UP * STAND_EYE
	return not _skirmish.clear_line(eye, point + Vector3.UP * 1.1)


func _look() -> void:
	target = _skirmish.visible_enemy(soldier)
	if target != null:
		_last_seen = Vector3(target.global_position.x, 0.0, target.global_position.z)
		_age = 0.0
		_saw_something = true


func _threat() -> Vector3:
	return _last_seen if _age < MEMORY_TIME else _skirmish.spawn_of(1 - soldier.team)


func _enter(next: State, duration: float) -> void:
	state = next
	_timer = duration
	if next == State.PEEK:
		_saw_something = target != null


## Hit in the open, a bot runs for cover. Hit behind cover, it ducks.
func _react_to_hit() -> void:
	if state == State.MOVE:
		return
	if not is_protected(soldier.position):
		_relocate(false)
	elif state == State.PEEK:
		_enter(State.HIDE, _skirmish.rng.randf_range(1.2, 2.4))


## Stay put while the spot is useful. Move if it is exposed, shows nothing, or is too far back.
func _end_peek() -> void:
	_peeks += 1
	var distant: bool = soldier.position.distance_to(_threat()) > LONG_RANGE
	var push: bool = not _saw_something or (distant and _peeks >= PEEKS_PER_SPOT)
	if push or not is_protected(soldier.position):
		_relocate(push)
	else:
		_enter(State.HIDE, _skirmish.rng.randf_range(0.8, 2.0))


func _relocate(push: bool) -> void:
	_peeks = 0
	var threat: Vector3 = _threat()
	var key: int = soldier.get_instance_id()
	var pick: int = _field.choose(soldier.position, threat, WANTED_RANGE, push, key, is_protected)
	var goal: Vector3 = _field.points[pick] if pick >= 0 else threat
	_field.claim(pick, key)
	# With no cover to be had, close a few metres at a time.
	if pick < 0:
		goal = soldier.position.move_toward(goal, 6.0)
	_path = _skirmish.path(soldier.position, goal)
	_step = 0
	_enter(State.MOVE, MAX_RUN_TIME)


## Returns false once the end of the path is reached.
func _follow_path(delta: float) -> bool:
	while _step < _path.size():
		var goal: Vector3 = Vector3(_path[_step].x, 0.0, _path[_step].z)
		if soldier.position.distance_to(goal) > 0.15:
			var direction: Vector3 = soldier.position.direction_to(goal)
			soldier.position = soldier.position.move_toward(goal, RUN_SPEED * delta)
			soldier.position += _skirmish.crowding(soldier, SPACING) * delta * 2.0
			if target == null:
				_face(direction, delta)
			return true
		_step += 1
	return false


func _face(direction: Vector3, delta: float) -> void:
	if Vector2(direction.x, direction.z).length() < 0.01:
		return
	var wanted: float = atan2(direction.x, direction.z)
	soldier.rotation.y = lerp_angle(soldier.rotation.y, wanted, 1.0 - exp(-TURN_SPEED * delta))


## Fires short bursts once the target has been in view long enough to react to.
func _shoot(delta: float, spread_scale: float) -> void:
	_reaction = maxf(_reaction - delta, 0.0)
	_pause = maxf(_pause - delta, 0.0)
	var ready: bool = _reaction == 0.0 and _pause == 0.0 and _crouch < 0.2
	var muzzle: Vector3 = soldier.position + Vector3.UP * 1.6 + soldier.basis.z * 0.55
	var aim: Vector3 = muzzle.direction_to(target.global_position)
	ready = ready and aim.dot(soldier.basis.z) > 0.9
	ready = ready and not _skirmish.friend_in_the_way(soldier, muzzle, target.global_position)
	if not weapon.tick(delta, ready):
		return
	var rng: RandomNumberGenerator = _skirmish.rng
	var side: Vector3 = aim.cross(Vector3.UP).normalized()
	var up: Vector3 = side.cross(aim)
	var wobble: Vector2 = Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf())
	wobble *= SPREAD * spread_scale
	var direction: Vector3 = (aim + side * wobble.x + up * wobble.y).normalized()
	direction = direction.rotated(side, weapon.zero_angle())
	_skirmish.shot(soldier, muzzle, direction * weapon.muzzle_velocity, weapon)
	_burst_left -= 1
	if _burst_left <= 0:
		_burst_left = BURST
		_pause = BURST_PAUSE
