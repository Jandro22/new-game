class_name Player
extends CharacterBody3D

signal incapacitated
## First-person soldier. Movement rules live in MovementModel; this applies them.

const RADIUS: float = 0.35
const STAND_HEIGHT: float = 1.8
const CROUCH_HEIGHT: float = 1.15
const EYE_BELOW_TOP: float = 0.15
const COYOTE_TIME: float = 0.1
const JUMP_BUFFER: float = 0.12
const MOUSE_SENSITIVITY: float = 0.0022
const HIP_FOV: float = 80.0
const AIM_FOV: float = 45.0
const MASS: float = 90.0
const MAX_HEALTH: float = 100.0
## Damage from a rifle round at muzzle speed.
const BULLET_DAMAGE: float = 28.0
const REGEN_DELAY: float = 5.0
const REGEN_RATE: float = 25.0
const DOWN_TIME: float = 4.0

var weapon: Weapon = Weapon.new()
## Magazines carried on coming back, or -1 for no limit.
var spare_magazines: int = -1
var projectiles: ProjectileWorld
var yaw: float = 0.0
var pitch: float = 0.0
var crouched: bool = false
var sliding: bool = false
var aiming: bool = false
var health: float = MAX_HEALTH
var spawn_point: Vector3 = Vector3.ZERO
## Points bots look and aim at.
var chest_marker: Node3D = Node3D.new()
var head_marker: Node3D = Node3D.new()

## The seat being ridden in, if any, and whether its rider has hands free to shoot.
var seat: Node3D = null
var hands_free: bool = true
## In campaign battles, the player does not auto-respawn mid-fight.
var no_respawn: bool = false

var _seat_yaw: float = 0.0
var _coyote: float = 0.0
var _buffered_jump: float = 0.0
var _swallow_fire: bool = false
var _recoil: float = 0.0
var _recoil_yaw: float = 0.0
var _suppression: float = 0.0
var _breath_t: float = 0.0
var _down_left: float = 0.0
var _unhurt_for: float = 0.0
var _eye: float = STAND_HEIGHT - EYE_BELOW_TOP
var _capsule: CapsuleShape3D = CapsuleShape3D.new()
var _collider: CollisionShape3D = CollisionShape3D.new()
var _head: Node3D = Node3D.new()
var _camera: Camera3D = Camera3D.new()
var _view: WeaponView = WeaponView.new()


func _ready() -> void:
	collision_layer |= BotWorldQueries.DYNAMIC_LAYER
	InputActions.register()
	_capsule.radius = RADIUS
	_collider.name = "Collider"
	_collider.shape = _capsule
	add_child(_collider)
	_set_height(STAND_HEIGHT)
	# Living soldiers block the way; fallen ones do not.
	collision_mask = 1 | Soldier.LIVE_LAYER
	floor_snap_length = 0.35
	# The head follows the body's interpolated position, but turns with the mouse at once.
	_head.name = "Head"
	_head.top_level = true
	_head.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(_head)
	_camera.name = "Camera"
	_camera.fov = HIP_FOV
	_camera.near = 0.03
	_camera.far = 2000.0
	_head.add_child(_camera)
	_view.name = "WeaponView"
	_camera.add_child(_view)
	_camera.make_current()
	add_child(chest_marker)
	add_child(head_marker)
	_update_head(0.0)


func _unhandled_input(event: InputEvent) -> void:
	var captured: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and captured:
		var motion: Vector2 = (event as InputEventMouseMotion).screen_relative
		var scale_by_zoom: float = _camera.fov / HIP_FOV
		var dy: float = -motion.x * MOUSE_SENSITIVITY * scale_by_zoom
		var dp: float = -motion.y * MOUSE_SENSITIVITY * scale_by_zoom
		yaw += dy
		pitch = clampf(pitch + dp, -1.5, 1.5)
		_view.add_look_sway(dy, dp)
	elif event is InputEventMouseButton and event.is_pressed() and not captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_swallow_fire = true
	elif event.is_action_pressed(&"ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## Sits down in a vehicle. The soldier then goes wherever the seat goes.
func sit(where: Node3D, can_shoot: bool) -> void:
	if seat == null:
		yaw = where.global_rotation.y
	seat = where
	hands_free = can_shoot
	_seat_yaw = where.global_rotation.y
	_collider.disabled = true
	sliding = false
	aiming = false
	_view.visible = can_shoot
	_follow_seat()
	reset_physics_interpolation()


func stand_up(at: Vector3) -> void:
	seat = null
	hands_free = true
	_collider.disabled = false
	_view.visible = true
	global_position = at
	velocity = Vector3.ZERO
	reset_physics_interpolation()


func _follow_seat() -> void:
	global_position = seat.global_position - Vector3.UP * 0.35
	yaw += angle_difference(_seat_yaw, seat.global_rotation.y)
	_seat_yaw = seat.global_rotation.y


func is_alive() -> bool:
	return health > 0.0


## Back on your feet at the spawn with a full load, wherever you were.
func revive() -> void:
	_respawn()


func hurt(damage: float) -> void:
	if not is_alive():
		return
	health = maxf(health - damage, 0.0)
	_unhurt_for = 0.0
	_recoil += clampf(damage * 0.0012, 0.015, 0.07)
	_recoil_yaw += randf_range(-0.025, 0.025)
	suppress(clampf(damage * 0.012, 0.15, 0.5))
	if is_alive():
		return
	_down_left = DOWN_TIME
	collision_layer = 0
	velocity = Vector3.ZERO
	sliding = false
	aiming = false
	_view.visible = false
	incapacitated.emit()


## Adds incoming-fire stress to the player: subtle flinch, heavier breathing sway, wider spread.
func suppress(amount: float) -> void:
	_suppression = clampf(_suppression + (1.0 - _suppression) * clampf(amount, 0.0, 0.6), 0.0, 1.0)
	_recoil += amount * 0.018
	_recoil_yaw += randf_range(-1.0, 1.0) * amount * 0.012


func _physics_process(delta: float) -> void:
	_unhurt_for += delta
	if not is_alive():
		if no_respawn:
			return
		_down_left -= delta
		if _down_left <= 0.0:
			_respawn()
		return
	if _unhurt_for > REGEN_DELAY:
		health = minf(health + REGEN_RATE * delta, MAX_HEALTH)
	chest_marker.position.y = _capsule.height * 0.7
	head_marker.position.y = _capsule.height - EYE_BELOW_TOP
	if seat != null:
		_follow_seat()
		aiming = hands_free and Input.is_action_pressed(&"aim")
		if hands_free:
			_update_weapon(delta)
		return
	var input: Vector2 = Input.get_vector(
		&"move_left", &"move_right", &"move_forward", &"move_back"
	)
	var wish: Vector3 = Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)
	var grounded: bool = is_on_floor()
	aiming = Input.is_action_pressed(&"aim") and not sliding
	_update_stance(grounded)

	_coyote = COYOTE_TIME if grounded else maxf(_coyote - delta, 0.0)
	_buffered_jump = maxf(_buffered_jump - delta, 0.0)
	if Input.is_action_just_pressed(&"jump"):
		_buffered_jump = JUMP_BUFFER

	if sliding:
		velocity = MovementModel.slide(velocity, wish, get_floor_normal(), delta)
	elif grounded:
		velocity = MovementModel.ground(velocity, wish, _speed_limit(input), delta)
	else:
		velocity = MovementModel.air(velocity, wish, delta)

	if _buffered_jump > 0.0 and _coyote > 0.0 and not _blocked_above():
		velocity.y = MovementModel.JUMP_SPEED
		_buffered_jump = 0.0
		_coyote = 0.0
		sliding = false

	var incoming: Vector3 = velocity
	move_and_slide()
	_push_bodies(incoming)
	_update_weapon(delta)


func _process(delta: float) -> void:
	var target_fov: float = AIM_FOV if aiming else HIP_FOV
	_camera.fov = lerpf(_camera.fov, target_fov, 1.0 - exp(-18.0 * delta))
	_recoil = lerpf(_recoil, 0.0, 1.0 - exp(-11.0 * delta))
	_recoil_yaw = lerpf(_recoil_yaw, 0.0, 1.0 - exp(-11.0 * delta))
	_suppression *= exp(-delta / 4.5)
	_breath_t += delta * (1.2 + _suppression * 2.4)
	_update_head(delta)
	var sway_scale: float = (0.0025 if crouched else 0.0055) * (1.0 + _suppression * 2.2)
	var sway: Vector2 = Vector2(
		sin(_breath_t * 0.9) * sway_scale, sin(_breath_t * 1.8) * sway_scale * 0.65
	)
	_view.animate(
		delta,
		aiming,
		MovementModel.horizontal(velocity).length(),
		is_on_floor(),
		weapon.reload_left > 0.0,
		sway
	)


func look_direction() -> Vector3:
	return Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD


func eye_position() -> Vector3:
	return global_position + Vector3.UP * _eye


func horizontal_speed() -> float:
	return MovementModel.horizontal(velocity).length()


func _update_head(delta: float) -> void:
	var height: float = _capsule.height - EYE_BELOW_TOP if is_alive() else 0.35
	_eye = height if delta == 0.0 else lerpf(_eye, height, 1.0 - exp(-14.0 * delta))
	_head.global_position = get_global_transform_interpolated().origin + Vector3.UP * _eye
	_head.rotation = Vector3(pitch + _recoil, yaw + _recoil_yaw, 0.0)


func _update_stance(grounded: bool) -> void:
	var held: bool = Input.is_action_pressed(&"crouch")
	if (
		Input.is_action_just_pressed(&"crouch")
		and grounded
		and MovementModel.can_start_slide(velocity)
	):
		sliding = true
		velocity = MovementModel.start_slide(velocity)
	if sliding and (not held or horizontal_speed() < MovementModel.SLIDE_END_SPEED):
		sliding = false
	var want: bool = held or sliding
	if want and not crouched:
		crouched = true
		_set_height(CROUCH_HEIGHT)
	elif crouched and not want and not _blocked_above():
		crouched = false
		_set_height(STAND_HEIGHT)


func _speed_limit(input: Vector2) -> float:
	if crouched:
		return MovementModel.CROUCH_SPEED
	if aiming:
		return MovementModel.AIM_SPEED
	if Input.is_action_pressed(&"sprint") and input.y < -0.5:
		return MovementModel.SPRINT_SPEED
	return MovementModel.WALK_SPEED


func _blocked_above() -> bool:
	return crouched and test_move(global_transform, Vector3.UP * (STAND_HEIGHT - CROUCH_HEIGHT))


func _respawn() -> void:
	health = MAX_HEALTH
	collision_layer = 1 | BotWorldQueries.DYNAMIC_LAYER
	position = spawn_point
	reset_physics_interpolation()
	weapon = Weapon.new()
	weapon.spares = spare_magazines
	_view.visible = true


## The origin stays at the feet whatever the height.
func _set_height(height: float) -> void:
	_capsule.height = height
	_collider.position.y = height * 0.5


func _push_bodies(incoming: Vector3) -> void:
	for i: int in get_slide_collision_count():
		var hit: KinematicCollision3D = get_slide_collision(i)
		var body: RigidBody3D = hit.get_collider() as RigidBody3D
		if body == null:
			continue
		var into: float = -hit.get_normal().dot(incoming - body.linear_velocity)
		if into <= 0.0 or hit.get_normal().y > 0.7:
			continue
		var strength: float = into * minf(MASS, body.mass) * 0.5
		body.apply_impulse(-hit.get_normal() * strength, hit.get_position() - body.global_position)


func _update_weapon(delta: float) -> void:
	var held: bool = Input.is_action_pressed(&"fire")
	if not held:
		_swallow_fire = false
	if Input.is_action_just_pressed(&"reload") and weapon.reload_left == 0.0:
		weapon.start_reload()
		if weapon.reload_left > 0.0:
			_view.play_reload()
	if not weapon.tick(delta, held and not _swallow_fire) or projectiles == null:
		return
	var moving: float = clampf(horizontal_speed() / MovementModel.SPRINT_SPEED, 0.0, 1.0)
	var spread: float = weapon.spread(aiming, moving, is_on_floor()) * (1.0 + _suppression * 1.8)
	var aim: Basis = Basis.from_euler(Vector3(pitch + _recoil, yaw + _recoil_yaw, 0.0))
	var offset: Vector2 = Vector2.from_angle(randf() * TAU) * sqrt(randf()) * spread
	var direction: Vector3 = (
		aim
		* Basis.from_euler(Vector3(offset.y + weapon.zero_angle(), offset.x, 0.0))
		* Vector3.FORWARD
	)
	projectiles.fire(eye_position(), direction * weapon.muzzle_velocity, weapon, get_rid())
	var stance_scale: float = (0.55 if crouched else 1.0) * (0.72 if aiming else 1.0)
	_recoil += weapon.recoil_kick * stance_scale * 1.15
	_recoil_yaw += randf_range(-0.45, 0.45) * weapon.recoil_kick * stance_scale
	pitch += weapon.recoil_kick * 0.28 * stance_scale
	yaw += randf_range(-0.35, 0.35) * weapon.recoil_kick * stance_scale
	_view.shoot()
