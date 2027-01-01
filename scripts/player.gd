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
## How close to the spawn store a different primary can be drawn.
const ARMOURY_RANGE: float = 8.0
const PRIMARIES: Array[Weapon.Kind] = [
	Weapon.Kind.RIFLE, Weapon.Kind.LMG, Weapon.Kind.DMR, Weapon.Kind.SMG, Weapon.Kind.LAUNCHER
]
const PRONE_HEIGHT: float = RADIUS * 2.0
const DOWN_TIME: float = 4.0
const LEAN_DISTANCE: float = 0.31
const LEAN_ROLL: float = deg_to_rad(9.0)
const FREE_LOOK_LIMIT: float = deg_to_rad(85.0)
const DIVE_STAMINA: float = 0.28
const HIP_DEADZONE: float = deg_to_rad(2.0)
const RELOAD_HOLD: float = 0.45

var weapon: Weapon = Loadout.arm(Weapon.Kind.RIFLE, -1)
## The primary drawn again on coming back.
var primary: Weapon.Kind = Weapon.Kind.RIFLE
## Wear left in the plate carrier and helmet.
var plate_mm: float = SoldierPart.PLATE_MM
var helmet_mm: float = SoldierPart.HELMET_MM
## Rested on a bipod or on cover.
var braced: bool = false
var mag_check_text: String = ""
## Magazines carried on coming back, or -1 for no limit.
var spare_magazines: int = -1
var projectiles: ProjectileWorld
var yaw: float = 0.0
var pitch: float = 0.0
var crouched: bool = false
var prone: bool = false
var condition: InfantryCondition = InfantryCondition.new()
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
var _vault_waypoints: Array[Vector3] = []
var _step_distance: float = 0.0
var _step_side: float = 1.0
var _dive_left: float = 0.0
var _dive_direction: Vector3 = Vector3.ZERO
var _lean: float = 0.0
var _free_yaw: float = 0.0
## Spring components are vertical displacement, pitch and roll.
var _camera_offset: Vector3 = Vector3.ZERO
var _camera_speed: Vector3 = Vector3.ZERO
var _last_strafe: float = 0.0
var _hip_aim: Vector2 = Vector2.ZERO
var _barrel_pull: float = 0.0
var _barrel_blocked: bool = false
var _fov_punch: float = 0.0
var _base_fov: float = HIP_FOV
var _reload_hold: float = -1.0
var _reload_tap_window: float = 0.0
var _mag_check_left: float = 0.0
var _breath_time: float = 0.0
var _breath_exhale: float = 0.0
var _breath_spent: bool = false
var _steady: bool = false
var _trigger_held: bool = false
var _burst_left: int = 0
var _eye: float = STAND_HEIGHT - EYE_BELOW_TOP
var _capsule: CapsuleShape3D = CapsuleShape3D.new()
var _collider: CollisionShape3D = CollisionShape3D.new()
var _lower_capsule: CapsuleShape3D = CapsuleShape3D.new()
var _upper_capsule: CapsuleShape3D = CapsuleShape3D.new()
var _upper_collider: CollisionShape3D = CollisionShape3D.new()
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
	_lower_capsule.radius = RADIUS
	_upper_capsule.radius = RADIUS
	_upper_collider.shape = _upper_capsule
	_upper_collider.disabled = true
	add_child(_upper_collider)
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
		if Input.is_action_pressed(&"free_look"):
			_free_yaw = clampf(_free_yaw + dy, -FREE_LOOK_LIMIT, FREE_LOOK_LIMIT)
		elif not Input.is_action_pressed(&"aim"):
			var wanted: Vector2 = _hip_aim + Vector2(dy, dp)
			var limited: Vector2 = wanted.clamp(
				Vector2.ONE * -HIP_DEADZONE, Vector2.ONE * HIP_DEADZONE
			)
			yaw += wanted.x - limited.x
			pitch = clampf(pitch + wanted.y - limited.y, -1.5, 1.5)
			_hip_aim = limited
		else:
			yaw += dy
			pitch = clampf(pitch + dp, -1.5, 1.5)
		if Input.is_action_pressed(&"free_look"):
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
	_vault_waypoints.clear()
	prone = false
	crouched = false
	_set_height(STAND_HEIGHT)
	_collider.disabled = true
	_upper_collider.disabled = true
	_lean = 0.0
	_dive_left = 0.0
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


func restore_pose(is_prone: bool, is_crouched: bool) -> void:
	_vault_waypoints.clear()
	prone = is_prone
	crouched = is_crouched and not prone
	sliding = false
	_dive_left = 0.0
	_set_height(CROUCH_HEIGHT if crouched else STAND_HEIGHT)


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


func hurt_at(damage: float, point: Vector3) -> void:
	if is_alive():
		hurt(condition.wound(_height_fraction(point), damage))


## A bullet against the player's own helmet and plates, judged as a bot's are. Applies no harm.
func take_bullet(velocity: Vector3, at: Vector3, normal: Vector3) -> SoldierPart.Wound:
	var wound := SoldierPart.Wound.new()
	wound.velocity = velocity
	var fraction: float = _height_fraction(at)
	var helmet: bool = fraction >= 0.9
	var plate: bool = fraction >= 0.56 and fraction < 0.8
	plate = plate and absf(normal.dot(_flat_forward())) > 0.7
	if helmet or plate:
		var armor: float = helmet_mm if helmet else plate_mm
		var result: Penetration.Result = Penetration.resolve(velocity, normal, armor, true)
		wound.armored = true
		wound.outcome = result.outcome
		wound.velocity = result.velocity
		if result.outcome == Penetration.Outcome.RICOCHET:
			return wound
		if helmet:
			helmet_mm *= SoldierPart.PLATE_WEAR
		else:
			plate_mm *= SoldierPart.PLATE_WEAR
		wound.damage = SoldierPart.BLUNT_DAMAGE
		if result.outcome == Penetration.Outcome.STOPPED:
			return wound
	var energy: float = (wound.velocity / Penetration.REFERENCE_SPEED).length_squared()
	# InfantryCondition scales heads up and legs down again, to match the bots' part scales.
	var scale: float = 1.4 if fraction >= 0.84 else (1.0 if fraction >= 0.42 else 0.88)
	wound.damage = maxf(wound.damage, SoldierPart.BASE_DAMAGE * scale * energy)
	wound.velocity *= 0.6
	return wound


func hurt_wounded(damage: float, at: Vector3) -> void:
	if damage > 0.0:
		hurt_at(damage, at)


## A splinter of `energy` joules at a point of the body.
func take_fragment(energy: float, at: Vector3, toward: Vector3) -> void:
	var fraction: float = _height_fraction(at)
	var front: bool = absf(toward.dot(_flat_forward())) > 0.7
	if fraction >= 0.9 or (fraction >= 0.56 and fraction < 0.8 and front):
		energy -= 700.0
	if energy > 0.0:
		hurt_at(34.0 * clampf(energy / Ordnance.LETHAL_ENERGY, 0.1, 1.2), at)


## Where on the body a world point falls, from 0 at the feet to 1 at the crown.
func _height_fraction(point: Vector3) -> float:
	var height: float = _capsule.height
	var offset: float = point.y - global_position.y
	if prone:
		offset = 0.5 * height + (point - global_position).dot(_flat_forward())
	if seat != null:
		var below: float = eye_position().y - point.y
		if below < 0.12:
			return 1.0
		return 0.68 if below < 0.55 else (0.47 if below < 0.75 else 0.2)
	return offset / height


func _physics_process(delta: float) -> void:
	if not is_alive():
		if no_respawn:
			return
		_down_left -= delta
		if _down_left <= 0.0:
			_respawn()
		return
	_reload_tap_window = maxf(_reload_tap_window - delta, 0.0)
	_mag_check_left = maxf(_mag_check_left - delta, 0.0)
	if _mag_check_left == 0.0:
		mag_check_text = ""
	var blood_loss: float = condition.step(delta, Input.is_action_pressed(&"bandage"))
	if blood_loss > 0.0:
		if blood_loss >= health:
			hurt(health)
			return
		health -= blood_loss
	if seat != null:
		_follow_seat()
		var low: bool = hands_free and Input.is_action_pressed(&"crouch")
		if low != crouched:
			crouched = low
			_set_height(CROUCH_HEIGHT if low else STAND_HEIGHT)
		_update_markers()
		var looking: bool = hands_free and Input.is_action_pressed(&"binoculars")
		aiming = hands_free and not looking and Input.is_action_pressed(&"aim")
		condition.exert(delta, false, carried_kg())
		_update_breath(delta)
		if hands_free and not looking:
			_update_weapon(delta)
		elif looking:
			weapon.tick(delta, false)
		return
	var input: Vector2 = Input.get_vector(
		&"move_left", &"move_right", &"move_forward", &"move_back"
	)
	var wish: Vector3 = Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)
	var grounded: bool = is_on_floor()
	aiming = Input.is_action_pressed(&"aim") and not sliding
	_update_stance(grounded)
	_update_lean(delta)
	_update_markers()
	if Input.is_action_just_pressed(&"vault") and grounded and not prone:
		_begin_vault()
	if not _vault_waypoints.is_empty():
		_step_vault(delta)
		return
	var sprinting: bool = _wants_sprint(input) and grounded
	condition.exert(delta, sprinting, carried_kg())
	_update_breath(delta)

	_coyote = COYOTE_TIME if grounded else maxf(_coyote - delta, 0.0)
	_buffered_jump = maxf(_buffered_jump - delta, 0.0)
	if Input.is_action_just_pressed(&"jump"):
		_buffered_jump = JUMP_BUFFER

	if _dive_left > 0.0:
		var speed: float = MovementModel.DIVE_DISTANCE / MovementModel.DIVE_DURATION
		velocity.x = _dive_direction.x * speed
		velocity.z = _dive_direction.z * speed
		if not grounded:
			velocity.y -= MovementModel.GRAVITY * delta
	elif grounded:
		velocity = MovementModel.ground(velocity, wish, _speed_limit(input), delta)
	else:
		velocity = MovementModel.air(velocity, wish, delta)

	if _buffered_jump > 0.0 and _coyote > 0.0 and not prone and not _blocked_above():
		velocity.y = MovementModel.JUMP_SPEED
		_buffered_jump = 0.0
		_coyote = 0.0
		sliding = false

	var incoming: Vector3 = velocity
	move_and_slide()
	if not grounded and is_on_floor() and incoming.y < -2.0:
		var impact: float = clampf((-incoming.y - 2.0) / 8.0, 0.0, 1.0)
		_camera_offset.x -= lerpf(0.06, 0.18, impact)
		_camera_offset.y -= lerpf(0.008, 0.035, impact)
		if projectiles != null:
			projectiles.audio.landing(global_position, impact)
	if is_on_floor() and horizontal_speed() > 0.5 and _dive_left <= 0.0:
		_step_distance += MovementModel.horizontal(get_position_delta()).length()
		if _step_distance >= (0.76 if sprinting else 0.61):
			_step_distance = 0.0
			_step_side = -_step_side
			_camera_offset.z += _step_side * deg_to_rad(1.1 if sprinting else 0.4)
			if projectiles != null:
				projectiles.play_footstep(global_position, sprinting, prone or crouched)
	_push_bodies(incoming)
	var strafe: float = MovementModel.horizontal(velocity).dot(Basis(Vector3.UP, yaw).x)
	_camera_speed.z -= clampf(strafe - _last_strafe, -1.0, 1.0) * 0.035
	_last_strafe = strafe
	if _dive_left > 0.0:
		_dive_left = maxf(_dive_left - delta, 0.0)
		if _dive_left == 0.0:
			sliding = false
		weapon.tick(delta, false)
		return
	_update_weapon(delta)


func _process(delta: float) -> void:
	if not Input.is_action_pressed(&"free_look"):
		_free_yaw = move_toward(_free_yaw, 0.0, delta * 5.0)
	if aiming:
		_hip_aim = _hip_aim.move_toward(Vector2.ZERO, delta * 1.5)
	_step_camera_spring(delta)
	var target_fov: float = (weapon.optic_fov() - (5.0 if _steady else 0.0)) if aiming else HIP_FOV
	if seat == null:
		_view.visible = is_alive() and _dive_left <= 0.0
	if seat != null and hands_free:
		var looking: bool = is_alive() and Input.is_action_pressed(&"binoculars")
		_view.visible = not looking and is_alive()
		if looking:
			target_fov = 16.0
	_base_fov = lerpf(_base_fov, target_fov, 1.0 - exp(-18.0 * delta))
	_camera.fov = _base_fov + _fov_punch
	_fov_punch = move_toward(_fov_punch, 0.0, delta * 20.0)
	_recoil = lerpf(_recoil, 0.0, 1.0 - exp(-11.0 * delta))
	_recoil_yaw = lerpf(_recoil_yaw, 0.0, 1.0 - exp(-11.0 * delta))
	_suppression *= exp(-delta / 4.5)
	_breath_t += delta * (1.2 + _suppression * 2.4)
	_update_head(delta)
	var sway_scale: float = (0.0025 if crouched else 0.0055) * (1.0 + _suppression * 2.2)
	sway_scale *= (0.35 if _steady else 1.0) * (0.4 if braced else 1.0)
	sway_scale *= 1.0 + 1.2 * clampf(_breath_exhale / 2.5, 0.0, 1.0)
	var sway: Vector2 = Vector2(
		sin(_breath_t * 0.9) * sway_scale, sin(_breath_t * 1.8) * sway_scale * 0.65
	)
	_view.carry(weapon.kind)
	_view.animate(
		delta,
		aiming,
		MovementModel.horizontal(velocity).length(),
		is_on_floor(),
		weapon.reload_left > 0.0,
		sway,
		_hip_aim,
		_barrel_pull,
		_mag_check_left > 0.0
	)
	var body_turn: Basis = Basis(Vector3.UP, -_free_yaw)
	_view.position = body_turn * _view.position
	_view.basis = body_turn * _view.basis


func look_direction() -> Vector3:
	return Basis.from_euler(Vector3(pitch, yaw, 0.0)) * Vector3.FORWARD


func eye_position() -> Vector3:
	return global_position + Vector3.UP * _eye + Basis(Vector3.UP, yaw).x * _lean * LEAN_DISTANCE


func horizontal_speed() -> float:
	return MovementModel.horizontal(velocity).length()


func _update_head(delta: float) -> void:
	var height: float = (PRONE_HEIGHT if prone else _capsule.height) - EYE_BELOW_TOP
	if not is_alive():
		height = 0.35
	_eye = height if delta == 0.0 else lerpf(_eye, height, 1.0 - exp(-14.0 * delta))
	var side: Vector3 = Basis(Vector3.UP, yaw).x * _lean * LEAN_DISTANCE
	var origin: Vector3 = get_global_transform_interpolated().origin
	var view_yaw: float = yaw
	if seat != null:
		var interpolated: Transform3D = seat.get_global_transform_interpolated()
		origin = interpolated.origin - Vector3.UP * 0.35
		view_yaw += angle_difference(_seat_yaw, interpolated.basis.get_euler().y)
	_head.global_position = origin + Vector3.UP * (_eye + _camera_offset.x) + side
	_head.rotation = Vector3(
		pitch + _recoil + _camera_offset.y,
		view_yaw + _free_yaw + _recoil_yaw,
		-_lean * LEAN_ROLL + _camera_offset.z
	)


func _step_camera_spring(delta: float) -> void:
	var left: float = minf(delta, 0.1)
	while left > 0.0:
		var step: float = minf(left, 1.0 / 120.0)
		_camera_speed -= (_camera_offset * 90.0 + _camera_speed * 19.0) * step
		_camera_offset += _camera_speed * step
		left -= step


func _update_markers() -> void:
	var height: float = PRONE_HEIGHT if prone else _capsule.height
	var side: Vector3 = Basis(Vector3.UP, yaw).x * _lean * LEAN_DISTANCE
	chest_marker.position = Vector3.UP * height * 0.7 + side
	head_marker.position = Vector3.UP * (height - EYE_BELOW_TOP) + side
	if prone:
		head_marker.position += _flat_forward() * 0.48


func _update_lean(delta: float) -> void:
	if prone:
		return
	var target: float = 0.0
	if not prone and not sliding and _vault_waypoints.is_empty():
		target = Input.get_axis(&"lean_left", &"lean_right")
	var next: float = move_toward(_lean, target, delta * 6.0)
	if absf(next) < 0.001:
		_lean = 0.0
		_collider.shape = _capsule
		_collider.position.y = _capsule.height * 0.5
		_upper_collider.disabled = true
		return
	var height: float = _capsule.height
	_upper_capsule.height = maxf(height - 0.55, RADIUS * 2.0)
	var centre: Vector3 = Vector3.UP * (0.55 + _upper_capsule.height * 0.5)
	var side: Vector3 = Basis(Vector3.UP, yaw).x * next * LEAN_DISTANCE
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _upper_capsule
	query.transform = Transform3D(Basis.IDENTITY, global_position + centre + side)
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	if not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty():
		_lean = 0.0
		_collider.shape = _capsule
		_collider.position.y = height * 0.5
		_upper_collider.disabled = true
		return
	_lean = next
	_lower_capsule.height = maxf(height * 0.55, RADIUS * 2.0)
	_collider.shape = _lower_capsule
	_collider.position.y = _lower_capsule.height * 0.5
	_upper_collider.position = centre + side
	_upper_collider.disabled = false


func _update_stance(grounded: bool) -> void:
	if grounded and Input.is_action_just_pressed(&"prone") and not sliding:
		var was_prone: bool = prone
		var was_crouched: bool = crouched
		restore_pose(not was_prone, was_prone)
		if _pose_blocked():
			restore_pose(was_prone, was_crouched)
		else:
			_camera_offset.x -= 0.06
			_camera_offset.z += deg_to_rad(1.5 if not was_prone else -1.0)
	if prone:
		var previous: float = _collider.rotation.y
		_collider.rotation.y = yaw
		if _pose_blocked():
			_collider.rotation.y = previous
		return
	var held: bool = Input.is_action_pressed(&"crouch")
	if (
		Input.is_action_just_pressed(&"crouch")
		and grounded
		and Input.is_action_pressed(&"sprint")
		and horizontal_speed() >= MovementModel.DIVE_MIN_SPEED
		and condition.stamina >= DIVE_STAMINA
	):
		var direction: Vector3 = _flat_forward()
		restore_pose(true, false)
		if _pose_blocked():
			restore_pose(false, false)
		else:
			condition.stamina -= DIVE_STAMINA
			_dive_direction = direction
			_dive_left = MovementModel.DIVE_DURATION
			sliding = true
			_camera_offset.x -= 0.12
			_camera_offset.z += deg_to_rad(2.0)
			return
	var want: bool = held
	if want and not crouched:
		crouched = true
		_set_height(CROUCH_HEIGHT)
	elif crouched and not want and not _blocked_above():
		crouched = false
		_set_height(STAND_HEIGHT)


func _speed_limit(input: Vector2) -> float:
	var limit: float = MovementModel.WALK_SPEED
	if prone:
		limit = 1.1
	elif crouched:
		limit = MovementModel.CROUCH_SPEED
	elif aiming:
		limit = MovementModel.AIM_SPEED
	elif _wants_sprint(input):
		limit = MovementModel.SPRINT_SPEED
	if absf(_lean) > 0.01:
		limit = minf(limit, 1.8)
	return limit * condition.mobility(carried_kg())


func carried_kg() -> float:
	return 14.0 + maxf(weapon.spares, 0) * 0.48 + condition.grenades * 0.4


func _wants_sprint(input: Vector2) -> bool:
	return (
		not prone
		and not crouched
		and not aiming
		and not sliding
		and absf(_lean) < 0.01
		and not condition.winded
		and input.y < -0.5
		and Input.is_action_pressed(&"sprint")
	)


func _flat_forward() -> Vector3:
	return Basis(Vector3.UP, yaw) * Vector3.FORWARD


func _pose_blocked() -> bool:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _capsule
	query.transform = _collider.global_transform.translated(Vector3.UP * 0.045)
	query.collision_mask = collision_mask
	query.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()


func _begin_vault() -> void:
	if crouched or sliding or condition.stamina < 0.25:
		return
	var forward: Vector3 = _flat_forward()
	var start: Vector3 = global_position
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var lower: Vector3 = start + Vector3.UP * 0.4
	var obstacle := PhysicsRayQueryParameters3D.create(lower, lower + forward * 1.05, 1)
	if space.intersect_ray(obstacle).is_empty():
		return
	var across: Vector3 = start + forward * 1.7
	var peak: Vector3 = Vector3.UP * 1.35
	var landing := PhysicsRayQueryParameters3D.create(across + peak, across - Vector3.UP * 0.55, 1)
	var hit: Dictionary = space.intersect_ray(landing)
	if (
		hit.is_empty()
		or Vector3(hit.normal).y < 0.7
		or absf(Vector3(hit.position).y - start.y) > 0.55
	):
		return
	var lift: Transform3D = global_transform.translated(peak)
	if test_move(global_transform, peak) or test_move(lift, across - start):
		return
	condition.stamina -= 0.24
	_camera_offset.x -= 0.06
	_camera_offset.z += deg_to_rad(1.5)
	velocity = Vector3.ZERO
	_vault_waypoints = [start + peak, across + peak, Vector3(hit.position) + Vector3.UP * 0.04]


func _step_vault(delta: float) -> void:
	var travel: Vector3 = (_vault_waypoints[0] - global_position).limit_length(6.0 * delta)
	if move_and_collide(travel) != null:
		_vault_waypoints.clear()
	elif global_position.distance_squared_to(_vault_waypoints[0]) < 0.0001:
		_vault_waypoints.pop_front()


func _blocked_above() -> bool:
	return crouched and test_move(global_transform, Vector3.UP * (STAND_HEIGHT - CROUCH_HEIGHT))


func _respawn() -> void:
	health = MAX_HEALTH
	condition = InfantryCondition.new()
	prone = false
	crouched = false
	_set_height(STAND_HEIGHT)
	_vault_waypoints.clear()
	collision_layer = 1 | BotWorldQueries.DYNAMIC_LAYER
	position = spawn_point
	reset_physics_interpolation()
	weapon = Loadout.arm(primary, spare_magazines)
	plate_mm = SoldierPart.PLATE_MM
	helmet_mm = SoldierPart.HELMET_MM
	_view.visible = true


## The origin stays at the feet whatever the height.
func _set_height(height: float) -> void:
	_capsule.height = height
	_collider.shape = _capsule
	_upper_collider.disabled = true
	_lean = 0.0
	_collider.position.y = (PRONE_HEIGHT if prone else height) * 0.5 + (0.025 if prone else 0.0)
	_collider.rotation = Vector3(PI * 0.5, yaw, 0.0) if prone else Vector3.ZERO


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
	if condition.treating or Input.is_action_pressed(&"free_look") or absf(_free_yaw) > 0.01:
		weapon.tick(delta, false)
		return
	_handle_kit()
	var was_braced: bool = braced
	braced = _resting()
	if braced and not was_braced:
		_view.play_clack()
	_update_barrel(delta)
	if (
		projectiles != null
		and condition.smokes > 0
		and Input.is_action_just_pressed(&"smoke")
		and projectiles.throw_grenade(eye_position(), look_direction(), true)
	):
		condition.smokes -= 1
	if (
		projectiles != null
		and condition.grenades > 0
		and Input.is_action_just_pressed(&"grenade")
		and projectiles.throw_grenade(eye_position(), look_direction())
	):
		condition.grenades -= 1
	var held: bool = Input.is_action_pressed(&"fire")
	if not held:
		_swallow_fire = false
	_handle_reload(delta)
	if held and not _trigger_held and not _swallow_fire:
		_burst_left = 3 if weapon.fire_mode == Weapon.FireMode.BURST else 1
	if not held and weapon.fire_mode == Weapon.FireMode.SEMI:
		_burst_left = 0
	_trigger_held = held
	var trigger: bool = held if weapon.fire_mode == Weapon.FireMode.AUTO else _burst_left > 0
	trigger = trigger and not _swallow_fire and not _barrel_blocked and _mag_check_left == 0.0
	var fired: bool = weapon.tick(delta, trigger)
	if not fired or projectiles == null:
		return
	if weapon.fire_mode != Weapon.FireMode.AUTO:
		_burst_left = maxi(_burst_left - 1, 0)
	var moving: float = clampf(horizontal_speed() / MovementModel.SPRINT_SPEED, 0.0, 1.0)
	var spread: float = weapon.spread(aiming, moving, is_on_floor()) * (1.0 + _suppression * 1.8)
	spread *= condition.unsteadiness() * (weapon.brace_bonus if braced else 1.0)
	var held_off: Vector2 = _view.aim_offset
	var aim: Basis = (
		Basis.from_euler(
			Vector3(
				pitch + _recoil + _camera_offset.y,
				yaw + _recoil_yaw,
				-_lean * LEAN_ROLL + _camera_offset.z
			)
		)
		* Basis.from_euler(Vector3(held_off.y, held_off.x, 0.0))
	)
	var offset: Vector2 = Vector2.from_angle(randf() * TAU) * sqrt(randf()) * spread
	var direction: Vector3 = (
		aim
		* Basis.from_euler(Vector3(offset.y + weapon.zero_angle(), offset.x, 0.0))
		* Vector3.FORWARD
	)
	projectiles.fire(eye_position(), direction * weapon.muzzle_velocity, weapon, get_rid())
	var stance_scale: float = (0.55 if crouched else 1.0) * (0.55 if aiming else 1.0)
	stance_scale *= 0.4 if braced else 1.0
	var kick: float = weapon.recoil_kick * stance_scale
	pitch = clampf(pitch + kick * 0.65, -1.5, 1.5)
	var drift: float = -0.12 if weapon.kind == Weapon.Kind.SMG else 0.12
	yaw += kick * (drift + randf_range(-0.16, 0.16))
	_camera_offset.y += kick * 0.35
	_camera_offset.z += deg_to_rad(randf_range(-1.0, 1.0)) * stance_scale
	_fov_punch = 0.8
	_view.shoot()


func _update_breath(delta: float) -> void:
	_breath_exhale = maxf(_breath_exhale - delta, 0.0)
	var held: bool = aiming and Input.is_action_pressed(&"sprint")
	if not held:
		if _breath_time >= 1.0:
			_breath_exhale = maxf(_breath_exhale, minf(_breath_time, 2.5))
		_breath_time = 0.0
		_breath_spent = false
	_steady = held and not _breath_spent and condition.stamina > 0.04
	if _steady:
		_breath_time += delta
		condition.stamina = maxf(condition.stamina - 0.30 * delta, 0.0)
		if _breath_time >= 4.0 or condition.stamina <= 0.04:
			_breath_spent = true
			_steady = false
			_breath_time = 0.0
			_breath_exhale = 2.5


func _update_barrel(delta: float) -> void:
	var origin: Vector3 = eye_position()
	var direction: Vector3 = (
		Basis.from_euler(Vector3(pitch, yaw, -_lean * LEAN_ROLL))
		* Basis.from_euler(Vector3(_view.aim_offset.y, _view.aim_offset.x, 0.0))
		* Vector3.FORWARD
	)
	var excluded: Array[RID] = [get_rid()]
	if seat != null and seat.get_parent() is CollisionObject3D:
		excluded.append((seat.get_parent() as CollisionObject3D).get_rid())
	var query := PhysicsRayQueryParameters3D.create(
		origin, origin + direction * weapon.barrel_length(), 1 | Soldier.LIVE_LAYER, excluded
	)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	_barrel_blocked = not hit.is_empty()
	var target: float = 0.0
	if _barrel_blocked:
		target = clampf(1.0 - origin.distance_to(hit.position) / weapon.barrel_length(), 0.15, 1.0)
	_barrel_pull = lerpf(_barrel_pull, target, 1.0 - exp(-14.0 * delta))


func _handle_reload(delta: float) -> void:
	if Input.is_action_just_pressed(&"reload"):
		if _reload_tap_window > 0.0 and weapon.reload_left > 0.0:
			var dropped: int = weapon.emergency_reload()
			if dropped > 0:
				_drop_magazine(dropped)
			_reload_hold = -1.0
			_reload_tap_window = 0.0
		else:
			_reload_hold = 0.0
	if _reload_hold < 0.0:
		return
	if Input.is_action_pressed(&"reload"):
		_reload_hold += delta
		if _reload_hold >= RELOAD_HOLD and weapon.reload_left == 0.0:
			var fraction: float = float(weapon.ammo) / weapon.magazine_size
			mag_check_text = (
				"Nearly full"
				if fraction >= 0.75
				else ("About half" if fraction >= 0.35 else "Light")
			)
			_mag_check_left = 1.7
			_reload_hold = -1.0
			_view.play_clack()
	elif Input.is_action_just_released(&"reload"):
		weapon.start_reload()
		if weapon.reload_left > 0.0:
			_view.play_reload()
			_reload_tap_window = 0.32
		_reload_hold = -1.0


func _drop_magazine(rounds: int) -> void:
	var body := RigidBody3D.new()
	body.mass = 0.35
	body.collision_layer = 0
	body.collision_mask = 1
	body.set_meta(&"rounds", rounds)
	body.set_meta(&"weapon_kind", weapon.kind)
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.04, 0.16, 0.08)
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	var mesh := BoxMesh.new()
	mesh.size = shape.size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.12, 0.13, 0.12)
	material.metallic = 0.5
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	body.add_child(visual)
	get_tree().current_scene.add_child(body)
	body.global_position = eye_position() + Basis(Vector3.UP, yaw).x * 0.25 - Vector3.UP * 0.4
	body.linear_velocity = velocity + Vector3.DOWN


## Sidearm, sights and drawing a different primary.
func _handle_kit() -> void:
	if Input.is_action_just_pressed(&"fire_selector"):
		weapon.cycle_fire_mode()
		_burst_left = 0
		_view.play_clack()
	if Input.is_action_just_pressed(&"sidearm"):
		weapon = Loadout.swap(weapon)
		_reload_tap_window = 0.0
		_mag_check_left = 0.0
		mag_check_text = ""
		_burst_left = 0
	if Input.is_action_just_pressed(&"optic"):
		weapon.cycle_optic()
	if Input.is_action_just_pressed(&"zero_up"):
		weapon.adjust_zero(1)
	if Input.is_action_just_pressed(&"zero_down"):
		weapon.adjust_zero(-1)
	if (
		Input.is_action_just_pressed(&"armoury")
		and global_position.distance_to(spawn_point) < ARMOURY_RANGE
	):
		primary = PRIMARIES[(PRIMARIES.find(primary) + 1) % PRIMARIES.size()]
		weapon = Loadout.arm(primary, spare_magazines)


## Lying down, or with the fore-end over a ledge that the eye can see past.
func _resting() -> bool:
	if prone:
		return true
	if seat != null or horizontal_speed() > 0.3:
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var ahead: Vector3 = _flat_forward() * 0.8
	var low: Vector3 = eye_position() + Vector3.DOWN * 0.35
	var ledge := PhysicsRayQueryParameters3D.create(low, low + ahead, 1, [get_rid()])
	var over := PhysicsRayQueryParameters3D.create(
		eye_position(), eye_position() + ahead * 1.5, 1, [get_rid()]
	)
	return not space.intersect_ray(ledge).is_empty() and space.intersect_ray(over).is_empty()
