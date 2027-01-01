class_name Bot
extends RefCounted
## Drives one soldier: run to cover, duck, rise to shoot, and move up when nothing is in sight.
## Fire keeps it down, and enough of it with losses sends it back. It goes to wounded squadmates.

enum State { MOVE, HIDE, PEEK }
enum Detail { FULL, REDUCED }

const RUN_SPEED: float = 3.8
## A run that takes longer than this has gone wrong, so the bot gives up on it.
const MAX_RUN_TIME: float = 7.0
const TURN_SPEED: float = 9.0
const CROUCH_RATE: float = 5.0
const THINK_INTERVAL: float = 0.25
const REACTION_TIME: float = 0.45
const MEMORY_TIME: float = 8.0
const SPREAD: float = 0.022
## Full suppression spreads shots this many times wider again, and hides that much longer.
const SHAKE: float = 5.0
const COWER: float = 3.2
## Above this a soldier does not move up.
const STEADY: float = 0.3
## The range a broken soldier tries to open.
const FALL_BACK_RANGE: float = 40.0
## A soldier with less nerve than this does not go out for the wounded.
const HELPS_ABOVE: float = 0.5
const REACH_CASUALTY: float = 1.3
const TREAT_TIME: float = 6.0
const DRAG_SPEED: float = 1.2
const DRAG_TIME: float = 12.0
## A light wound shakes the aim and slows the legs.
const HURT_SPREAD: float = 1.5
const HURT_SPEED: float = 0.8
## Farther than this from the enemy, a bot moves up after a couple of looks from one spot.
const LONG_RANGE: float = 24.0
const PEEKS_PER_SPOT: int = 2
## Bots stay at least this far from one another and from the player.
const SPACING: float = 0.8
const STAND_EYE: float = 1.72
## Just under the eye, as a shouldered rifle is, so what is seen over a wall can be shot.
const MUZZLE_HEIGHT: float = 1.68
## The muzzle of a crouched soldier resting on low cover, and of one lying down.
const LOW_MUZZLE: float = 1.25
const PRONE_MUZZLE: float = 0.34
## Beyond this a soldier caught without cover goes flat.
const PRONE_BEYOND: float = 28.0
const VAULT_SPEED: float = 2.6
## Largest change of floor height in one move: slopes pass, ledges and walls do not.
const MAX_STEP: float = 0.4

var soldier: Soldier
var state: State = State.HIDE
var weapon: Weapon = Weapon.new()
var nerve: Nerve = Nerve.new()
## What the bot can see right now: a SoldierPart or the Player.
var target: Node3D
## The wounded squadmate being seen to.
var casualty: Soldier
## Set once this soldier has been counted as lost.
var counted: bool = false
var support_post: bool = false
var grenades: int = 1
var smokes: int = 1
## Able to shoot over the cover from a crouch, as judged at the last look.
var low_firing: bool = false
var prone: bool = false
## The enemy marching this soldier away, once surrendered.
var captor: Node3D
## An enemy truck being shot at.
var armour: Truck
## When this soldier may next call out, and next use the radio.
var report_after: float = 0.0
var radio_after: float = 0.0
var reserve_until: float = 0.0
var detail: Detail = Detail.FULL
var planned_tactics: Vector3 = Vector3.INF
var planned_expired: bool = false
var planned_goal: Vector3 = Vector3.INF
var planned_start: Vector3
var planned_motion: Vector3
var planned_spacing: Vector3
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _was_pinned: bool = false
var _grenade_after: float = 6.0
var _pending_path: Vector3 = Vector3.INF

var _field: CoverField
var _skirmish: Skirmish
var _path: PackedVector3Array = PackedVector3Array()
var _step: int = 0
var _timer: float = 0.0
var _think: float = 0.0
var _reaction: float = REACTION_TIME
var _burst_left: int = 4
var _pause: float = 0.0
var _last_seen: Vector3
var _age: float = INF
var _health: float = 100.0
var _crouch: float = 0.0
var _stride: float = 0.0
var _footstep_distance: float = 0.0
var _fired: bool = false
var _peeks: int = 0
var _shots_here: int = 0
var _treat_left: float = 0.0
var _drag_left: float = 0.0
var _vault: Array[Vector3] = []


func _init(body: Soldier, skirmish: Skirmish, field: CoverField) -> void:
	soldier = body
	_skirmish = skirmish
	_field = field
	rng.seed = skirmish.rng.randi()
	_think = skirmish.rng.randf() * THINK_INTERVAL
	_timer = skirmish.rng.randf_range(0.1, 0.8)
	weapon.rounds_per_minute = 500.0
	nerve.temper = Nerve.draw_temper(skirmish.rng.randf())


func step(delta: float) -> void:
	if reserve_until > 0.0:
		if _skirmish.elapsed_time < reserve_until:
			return
		reserve_until = 0.0
		if soldier.is_fit():
			run_to(_skirmish.spawn_of(soldier.team))
	soldier.carried = weapon.kind
	if not soldier.is_fit():
		casualty = null
		return
	if nerve.surrendered or soldier.surrendered:
		casualty = null
		Prisoners.step(self, _skirmish, delta)
		weapon.tick(delta, false)
		return
	if not _vault.is_empty():
		_step_vault(delta)
		return
	if _pending_path.is_finite():
		run_to(_pending_path)
	_age += delta
	nerve.tick(delta)
	if support_post and not nerve.broken and not nerve.is_pinned():
		return
	var pinned: bool = nerve.is_pinned()
	if pinned and not _was_pinned:
		_skirmish.callout(self, 1)
	_was_pinned = pinned
	_think -= delta
	if _think <= 0.0:
		_think = THINK_INTERVAL if detail == Detail.FULL else THINK_INTERVAL + 0.20
		nerve.heart = _skirmish.heart(soldier)
		nerve.low_supply = weapon.spares <= 1
		nerve.encircled = _skirmish.is_encircled(soldier)
		_look()
		_resupply()
		_consider_rescue()
		Tactics.think(self, _skirmish)
		_try_grenade()
	if nerve.breaks(rng, delta):
		_skirmish.callout(self, 2)
		low_firing = false
		casualty = null
		fall_back()
	if casualty != null:
		_tend(delta)
		return
	if soldier.health < _health:
		_health = soldier.health
		_react_to_hit()

	_timer -= delta
	var running: bool = false
	var previous: Vector3 = soldier.position
	match state:
		State.MOVE:
			running = _follow_path(delta, pace())
			if not running or _timer <= 0.0:
				_enter(State.HIDE, rng.randf_range(0.4, 1.2))
		State.HIDE, State.PEEK:
			match _tactical_action():
				1:
					_rise()
				2:
					_enter(State.HIDE, rng.randf_range(0.8, 1.6))
				3:
					_end_peek()
	planned_tactics = Vector3.INF
	_footsteps(previous)
	soldier.condition.exert(delta, running, 22.0)

	var down_low: bool = state == State.HIDE or (low_firing and state == State.PEEK)
	prone = prone and state != State.MOVE and casualty == null
	soldier.set_prone(prone)
	_crouch = move_toward(_crouch, 1.0 if down_low and not prone else 0.0, CROUCH_RATE * delta)
	_stride += delta * RUN_SPEED * 2.4 if running else 0.0
	soldier.set_motion(_crouch, _stride, 1.0 if running else 0.0)
	soldier.set_aim(_pitch_to_target() if state != State.HIDE else 0.0)
	if is_instance_valid(armour) and state != State.HIDE and not nerve.broken:
		var hull: Vector3 = armour.global_position + Vector3.UP * 1.6
		_face(hull - soldier.position, delta)
		_shoot_at(delta, hull, unsteadiness())
	elif target != null and is_instance_valid(target) and state != State.HIDE and not nerve.broken:
		_face(target.global_position - soldier.position, delta)
		var nerve_shake: float = 1.0 + (1.0 - nerve.courage()) * 0.6
		var shake: float = (
			(4.0 if running else 1.0) * nerve_shake * (1.0 + SHAKE * nerve.suppression())
		)
		_shoot(delta, shake * unsteadiness())
	elif (
		_age < (RoleTactics.SUPPRESS_FOR if weapon.kind == Weapon.Kind.LMG else MEMORY_TIME)
		and state == State.PEEK
		and not nerve.broken
		and not nerve.is_pinned()
		and weapon.spares > 1
	):
		# Suppressive fire at the enemy's last-seen cover when they duck out of sight.
		var aim_pos: Vector3 = _last_seen + Vector3.UP * 1.2
		if weapon.kind == Weapon.Kind.LMG:
			# Walked to and fro along the cover they went behind.
			var along: Vector3 = (aim_pos - soldier.position).cross(Vector3.UP).normalized()
			aim_pos += along * sin(_skirmish.elapsed_time * 1.7) * RoleTactics.SWEEP
		_face(aim_pos - soldier.position, delta)
		var shake: float = 2.2 * (1.0 + SHAKE * nerve.suppression())
		_shoot_at(delta, aim_pos, shake, true)
	else:
		_reaction = REACTION_TIME
		weapon.tick(delta, false)


func _footsteps(previous: Vector3) -> void:
	if detail != Detail.FULL or not _skirmish.projectiles.audio.is_processing():
		return
	_footstep_distance += soldier.position.distance_to(previous)
	if _footstep_distance >= 0.72:
		_footstep_distance = 0.0
		_skirmish.projectiles.play_footstep(soldier.position, true, false)


func _tactical_action() -> int:
	var suppressed: int = int(nerve.is_pinned() or nerve.broken)
	if (
		planned_tactics.is_finite()
		and int(planned_tactics.y) == state
		and int(planned_tactics.z) == suppressed
		and planned_expired == (_timer <= 0.0)
	):
		return int(planned_tactics.x)
	if state == State.HIDE:
		return int(_timer <= 0.0)
	return 2 if suppressed else (3 if _timer <= 0.0 else 0)


## Sends the bot along the best walking route to a point.
func run_to(goal: Vector3) -> void:
	low_firing = false
	if not _skirmish.world_queries.allow_path():
		_pending_path = goal
		return
	_pending_path = Vector3.INF
	_path = _skirmish.path(soldier.position, goal)
	_step = 0
	_vault = Tactics.vault(soldier, _skirmish, goal, _path)
	_enter(State.MOVE, MAX_RUN_TIME)


## Up and over, without regard to the floor in between.
func _step_vault(delta: float) -> void:
	soldier.set_motion(0.4, _stride, 1.0)
	soldier.position = soldier.position.move_toward(_vault[0], VAULT_SPEED * delta)
	if soldier.position.is_equal_approx(_vault[0]):
		_vault.pop_front()
		if _vault.is_empty():
			_path = _skirmish.path(soldier.position, _path[_path.size() - 1])
			_step = 0


## Takes something seen as the place to fire at.
func watch(point: Vector3) -> void:
	_last_seen = point
	_age = 0.0


## How far wounds and short breath spoil the aim.
func unsteadiness() -> float:
	var shaken: float = HURT_SPREAD if soldier.health < 100.0 else 1.0
	return shaken * soldier.condition.unsteadiness()


## Speed on the move, after wounds to the legs.
func pace() -> float:
	var speed: float = RUN_SPEED * soldier.condition.mobility(14.0)
	return speed * (HURT_SPEED if soldier.health < 100.0 else 1.0)


func _try_grenade() -> void:
	if (
		grenades <= 0
		or _age > 3.0
		or _skirmish.elapsed_time < _grenade_after
		or nerve.is_pinned()
		or nerve.broken
		or state != State.PEEK
	):
		return
	_grenade_after = _skirmish.elapsed_time + 4.0
	var at: Vector3 = soldier.position + Vector3.UP * 1.5
	var gap: Vector3 = _last_seen - soldier.position
	if gap.length_squared() < 64.0 or gap.length_squared() > 240.0:
		return
	var back: Vector3 = _last_seen + Vector3.UP
	if _skirmish.friend_in_the_way(soldier, at, back):
		return
	for slot: int in _skirmish._neighbours.slots_at(_last_seen, 8.0, _skirmish.bots.size()):
		var ally: Soldier = _skirmish.bots[slot].soldier
		if (
			ally.team == soldier.team
			and ally.is_fit()
			and ally.position.distance_to(_last_seen) < 8.0
		):
			return
	if (
		soldier.team == _skirmish.player_team
		and _skirmish.player.position.distance_to(_last_seen) < 8.0
	):
		return
	var direction: Vector3 = MovementModel.horizontal(gap).normalized()
	if _skirmish.projectiles.throw_grenade(at + direction * 0.55, direction):
		grenades -= 1
		_skirmish.callout(self, 3)


func _pitch_to_target() -> float:
	if target == null or not is_instance_valid(target):
		return 0.0
	var line: Vector3 = target.global_position - (soldier.position + Vector3.UP * 1.4)
	return atan2(line.y, Vector2(line.x, line.z).length())


## Gives ground: to cover farther from the threat, or straight back toward where it came from.
func fall_back() -> void:
	var key: int = soldier.soldier_id()
	var pick: int = _field.choose(
		soldier.position, _threat(), FALL_BACK_RANGE, false, key, is_protected
	)
	_field.claim(pick, key)
	run_to(_field.points[pick] if pick >= 0 else _skirmish.spawn_of(soldier.team))


## Out of spare magazines, a soldier looks for more.
func _resupply() -> void:
	if weapon.spares == 0:
		_skirmish.rearm(self)


func _consider_rescue() -> void:
	if casualty != null or target != null or nerve.broken or nerve.is_pinned():
		return
	if nerve.courage() < HELPS_ABOVE:
		return
	casualty = _skirmish.casualty_for(self)
	if casualty != null:
		_treat_left = TREAT_TIME
		_drag_left = DRAG_TIME
		run_to(Vector3(casualty.position.x, soldier.position.y, casualty.position.z))


## Goes to the casualty, stops the bleeding, then drags them out of the line of fire. The rifle is
## out of the fight all the while.
func _tend(delta: float) -> void:
	if not casualty.is_alive() or nerve.is_pinned():
		casualty = null
		_enter(State.HIDE, 1.0)
		return
	var gap: Vector3 = casualty.position - soldier.position
	gap.y = 0.0
	var running: bool = false
	var crouch: float = 1.0
	if _treat_left > 0.0:
		if gap.length() > REACH_CASUALTY:
			running = _follow_path(delta, pace())
			crouch = 0.0
			if not running:
				casualty = null
				return
		else:
			_treat_left -= delta
			if _treat_left <= 0.0:
				_take_from_casualty()
	else:
		_drag_left -= delta
		var moving: bool = _follow_path(delta, DRAG_SPEED)
		var behind: Vector3 = soldier.position - soldier.basis.z * 0.9
		casualty.position = Vector3(behind.x, soldier.position.y + Soldier.LIE_HEIGHT, behind.z)
		crouch = 0.5
		if not moving or _drag_left <= 0.0:
			casualty = null
			_enter(State.HIDE, 1.0)
	_crouch = move_toward(_crouch, crouch, CROUCH_RATE * delta)
	_stride += delta * RUN_SPEED * 2.4 if running else 0.0
	soldier.set_motion(_crouch, _stride, 1.0 if running else 0.0)
	soldier.set_aim(0.0)
	weapon.tick(delta, false)


## Bandage on, magazines off, and away to the nearest cover farther from the enemy.
func _take_from_casualty() -> void:
	casualty.stop_bleeding()
	_skirmish.rearm(self)
	var key: int = soldier.soldier_id()
	var pick: int = _field.choose(
		soldier.position, _threat(), FALL_BACK_RANGE, false, key, is_protected
	)
	_field.claim(pick, key)
	var back: Vector3 = _skirmish.spawn_of(soldier.team)
	var goal: Vector3 = _field.points[pick] if pick >= 0 else back
	if _skirmish.world_queries.allow_path():
		_path = _skirmish.path(soldier.position, goal)
		_step = 0
	else:
		_pending_path = goal


## Comes up to look, if this soldier is willing and able just now.
func _rise() -> void:
	if weapon.is_dry():
		var home: Vector3 = _skirmish.spawn_of(soldier.team)
		if soldier.position.distance_to(home) > Skirmish.STORE_RANGE * 0.5:
			run_to(home)
		else:
			_enter(State.HIDE, 1.0)
	elif nerve.broken or nerve.is_pinned() or rng.randf() >= nerve.eagerness():
		_enter(State.HIDE, rng.randf_range(0.8, 2.0))
	else:
		_enter(State.PEEK, rng.randf_range(1.6, 3.0))


## Whether a wall or crate stands between the threat's eyes and someone crouched at `point`.
func is_protected(point: Vector3) -> bool:
	if _field.is_hollow(point):
		return true
	var eye: Vector3 = _threat() + Vector3.UP * STAND_EYE
	return not _skirmish.clear_line(eye, point + Vector3.UP * 1.1)


func _look() -> void:
	target = _skirmish.visible_enemy(soldier)
	if weapon.kind == Weapon.Kind.DMR:
		var prize: SoldierPart = RoleTactics.prize(self, _skirmish)
		if prize != null:
			target = prize
	if target != null:
		# Remember where they stand and relay to the fire team after a short delay.
		_last_seen = (target.get_parent() as Node3D).global_position
		_age = 0.0
		Comms.report(_skirmish, self, _last_seen)
		_skirmish.callout(self, 0)
	else:
		var shared: Vector3 = _skirmish.orders.shared_contact(soldier.soldier_id())
		if shared != Vector3.INF:
			_last_seen = shared
			_age = minf(_age, 1.0)


func _threat() -> Vector3:
	return _last_seen if _age < MEMORY_TIME else _skirmish.spawn_of(1 - soldier.team)


func _enter(next: State, duration: float) -> void:
	state = next
	_timer = duration
	if next == State.HIDE:
		_timer *= 1.0 + COWER * nerve.suppression()
	elif next == State.PEEK:
		_fired = false


## Hit in the open, a bot runs for cover. Hit behind cover, it ducks.
func _react_to_hit() -> void:
	if state == State.MOVE:
		return
	if nerve.broken:
		_enter(State.HIDE, _timer)
	elif not is_protected(soldier.position):
		_relocate(false)
	elif state == State.PEEK:
		_enter(State.HIDE, rng.randf_range(1.2, 2.4))


## Stay put while the spot is useful. Move if it is exposed, gives no shot, or is too far back.
func _end_peek() -> void:
	_peeks += 1
	var distant: bool = soldier.position.distance_to(_threat()) > LONG_RANGE
	var push: bool = not _fired or (distant and _peeks >= PEEKS_PER_SPOT)
	# A gun that has a lane stays on it while the riflemen move.
	push = push and (weapon.kind != Weapon.Kind.LMG or not _fired)
	push = push and nerve.suppression() < STEADY
	# A sub-machine gun is no use from here.
	if weapon.kind == Weapon.Kind.SMG and nerve.suppression() < STEADY * 1.5:
		push = push or soldier.position.distance_to(_threat()) > RoleTactics.SMG_CLOSES_TO
	var spotted: bool = weapon.kind == Weapon.Kind.DMR and _shots_here >= RoleTactics.SHOTS_A_SPOT
	if push or spotted or not is_protected(soldier.position):
		_relocate(push)
	else:
		_enter(State.HIDE, rng.randf_range(0.8, 2.0))


func _relocate(push: bool) -> void:
	_peeks = 0
	_shots_here = 0
	var threat: Vector3 = _threat()
	var key: int = soldier.soldier_id()
	var ft: SquadOrders.FireTeam = _skirmish.orders.team_of(key)
	var anchor: Vector3 = soldier.position
	if ft != null:
		var goal_pt: Vector3 = _skirmish.order_goal_for(soldier)
		# With nothing to shoot at, an attacker makes for the ground it was sent to take.
		var attacking: bool = ft.role in [SquadOrders.Role.ATTACK, SquadOrders.Role.FLANK]
		attacking = attacking and _skirmish.elapsed_time >= _skirmish.assault.delay
		if attacking and _age >= MEMORY_TIME and soldier.position.distance_to(goal_pt) > 6.0:
			_field.release(key)
			run_to(goal_pt)
			return
		if ft.role == SquadOrders.Role.DEFEND:
			anchor = goal_pt
		elif push and _skirmish.orders.is_bounding(key):
			threat = goal_pt
	var pick: int = _field.choose(
		anchor,
		threat,
		RoleTactics.RANGES[weapon.kind],
		push,
		key,
		is_protected,
		RoleTactics.height_weight(weapon.kind)
	)
	var goal: Vector3 = _field.points[pick] if pick >= 0 else threat
	_field.claim(pick, key)
	# With no cover to be had, close a few metres at a time.
	if pick < 0:
		goal = soldier.position.move_toward(goal, 6.0)
	run_to(goal)


## Returns false once the end of the path is reached.
func motion_waypoint() -> Vector3:
	if state == State.MOVE and _step < _path.size() and casualty == null:
		return _path[_step]
	return Vector3.INF


func _follow_path(delta: float, speed: float) -> bool:
	while _step < _path.size():
		# Path points give the way across the ground; the floor underfoot gives the height.
		var ahead: Vector3 = _path[_step] - soldier.position
		ahead.y = 0.0
		if ahead.length() > 0.15:
			var direction: Vector3 = ahead.normalized()
			if (
				planned_goal == _path[_step]
				and planned_start == soldier.position
				and not planned_motion.is_zero_approx()
			):
				_walk(planned_motion)
				_walk(planned_spacing)
			else:
				_walk(direction * minf(speed * delta, ahead.length()))
				_walk(_skirmish.crowding(soldier, SPACING) * delta * 2.0)
			if target == null:
				_face(direction, delta)
			return true
		_step += 1
	return false


func _walk(motion: Vector3) -> void:
	if motion.is_zero_approx():
		return
	var next: Vector3 = soldier.position + motion
	for truck: Truck in Truck.all:
		if truck.occupies(next) and not truck.occupies(soldier.position):
			# Slide along its side rather than through it.
			var along: Vector3 = truck.global_basis.z
			var way: float = 1.0 if along.dot(motion) >= 0.0 else -1.0
			next = soldier.position + along * way * motion.length()
			if truck.occupies(next):
				return
	if not _skirmish._neighbours.can_occupy(soldier, next, _skirmish.bots, _skirmish.player):
		return
	var height: float = _skirmish.floor_height(next)
	if is_nan(height) or absf(height - next.y) > MAX_STEP:
		return
	next.y = height
	soldier.position = next


func _face(direction: Vector3, delta: float) -> void:
	if Vector2(direction.x, direction.z).length() < 0.01:
		return
	var wanted: float = atan2(direction.x, direction.z)
	soldier.rotation.y = lerp_angle(soldier.rotation.y, wanted, 1.0 - exp(-TURN_SPEED * delta))


## Fires short bursts once the target has been in view long enough to react to.
func _shoot(delta: float, spread_scale: float) -> void:
	_shoot_at(delta, target.global_position, spread_scale)


## Fires at a world point (either a live target or a last-seen cover position for suppression).
func _shoot_at(
	delta: float, aim_pos: Vector3, spread_scale: float, suppressive: bool = false
) -> void:
	if weapon.jammed:
		weapon.clear_jam()
	_reaction = maxf(_reaction - delta, 0.0)
	_pause = maxf(_pause - delta, 0.0)
	var ready: bool = _reaction == 0.0 and _pause == 0.0
	ready = ready and (_crouch < 0.2 or (low_firing and _crouch > 0.85))
	var height: float = lerpf(MUZZLE_HEIGHT, LOW_MUZZLE, _crouch)
	var muzzle: Vector3 = soldier.position + Vector3.UP * height + soldier.basis.z * 0.55
	if prone:
		muzzle = soldier.position + Vector3.UP * PRONE_MUZZLE + soldier.basis.z * 0.9
	ready = ready and muzzle.distance_to(aim_pos) <= weapon.reach
	var aim: Vector3 = muzzle.direction_to(aim_pos)
	# Judged across the ground, so targets well above or below can still be shot.
	ready = ready and Vector3(aim.x, 0.0, aim.z).normalized().dot(soldier.basis.z) > 0.9
	ready = ready and not _skirmish.friend_in_the_way(soldier, muzzle, aim_pos)
	if suppressive:
		ready = (
			ready
			and _skirmish.clear_line(muzzle, muzzle + aim * minf(3.0, muzzle.distance_to(aim_pos)))
		)
	if aim_pos == target.global_position if target != null and is_instance_valid(target) else false:
		ready = ready and _skirmish.clear_line(muzzle, aim_pos)
		if prone and not _skirmish.clear_line(muzzle, aim_pos):
			prone = false
	if not weapon.tick(delta, ready):
		return
	_fired = true
	_shots_here += 1
	var side: Vector3 = aim.cross(Vector3.UP).normalized()
	var up: Vector3 = side.cross(aim)
	var radius: float = minf(sqrt(-2.0 * log(maxf(rng.randf(), 0.000001))), 3.0)
	var wobble: Vector2 = Vector2.from_angle(rng.randf() * TAU) * radius / 3.0
	wobble *= SPREAD * spread_scale * weapon.bot_spread
	var direction: Vector3 = (aim + side * wobble.x + up * wobble.y).normalized()
	direction = direction.rotated(side, weapon.zero_angle())
	_skirmish.shot(
		soldier, muzzle, direction * weapon.muzzle_velocity, weapon, aim_pos, suppressive
	)
	_burst_left = mini(_burst_left, weapon.burst) - 1
	if weapon.ammo == 0:
		_skirmish.callout(self, 6 if weapon.spares == 0 else 5)
	if _burst_left <= 0:
		_burst_left = weapon.burst
		_pause = weapon.burst_pause
