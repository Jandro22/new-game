class_name Soldier
extends Node3D
## A body made of hit volumes. It flinches when shot and goes limp when it dies.
## Faces +Z; the origin is at the feet.

signal died
## Badly enough hit to be out of the fight, but not dead.
signal downed

## A soldier who can go down does so below this health, and then bleeds.
const DOWN_BELOW: float = 65.0
## Health lost a second for each point of health already gone, until someone stops it.
const BLEED: float = 0.008
const LIE_HEIGHT: float = 0.13
const LIVE_LAYER: int = 2
const RAGDOLL_LAYER: int = 4
const WAIST: Vector3 = Vector3(0.0, 1.125, 0.0)
const FLINCH_STIFFNESS: float = 140.0
const FLINCH_DAMPING: float = 14.0
## Bullets carry little momentum; this exaggerates it enough to read on a falling body.
const DEATH_IMPULSE_SCALE: float = 8.0
## How far the hips sink and the torso leans when fully crouched.
const CROUCH_DROP: float = 0.37
const CROUCH_LEAN: float = deg_to_rad(25.0)
const CROUCH_THIGH: float = deg_to_rad(-80.0)
const STRIDE_SWING: float = deg_to_rad(32.0)
const MAX_AIM_PITCH: float = deg_to_rad(40.0)

## name, size, centre, mass, damage scale, moves with the torso, colour index
const PARTS: Array[Array] = [
	["Head", Vector3(0.22, 0.24, 0.24), Vector3(0, 1.73, 0), 5.0, 3.5, true, 1],
	["Chest", Vector3(0.42, 0.46, 0.24), Vector3(0, 1.36, 0), 24.0, 1.0, true, 0],
	["Hips", Vector3(0.36, 0.18, 0.22), Vector3(0, 1.03, 0), 14.0, 0.9, false, 2],
	["UpperArmL", Vector3(0.11, 0.32, 0.11), Vector3(-0.285, 1.40, 0), 2.5, 0.6, true, 0],
	["UpperArmR", Vector3(0.11, 0.32, 0.11), Vector3(0.285, 1.40, 0), 2.5, 0.6, true, 0],
	["ForearmL", Vector3(0.10, 0.32, 0.10), Vector3(-0.285, 1.07, 0), 1.8, 0.5, true, 1],
	["ForearmR", Vector3(0.10, 0.32, 0.10), Vector3(0.285, 1.07, 0), 1.8, 0.5, true, 1],
	["ThighL", Vector3(0.17, 0.44, 0.17), Vector3(-0.11, 0.71, 0), 9.0, 0.7, false, 2],
	["ThighR", Vector3(0.17, 0.44, 0.17), Vector3(0.11, 0.71, 0), 9.0, 0.7, false, 2],
	["ShinL", Vector3(0.14, 0.48, 0.14), Vector3(-0.11, 0.24, 0), 5.0, 0.5, false, 2],
	["ShinR", Vector3(0.14, 0.48, 0.14), Vector3(0.11, 0.24, 0), 5.0, 0.5, false, 2],
]
## parent, child, joint position, swing limit in degrees (ball joints)
const BALL_JOINTS: Array[Array] = [
	["Chest", "Head", Vector3(0, 1.60, 0), 35.0],
	["Hips", "Chest", Vector3(0, 1.125, 0), 30.0],
	["Chest", "UpperArmL", Vector3(-0.25, 1.55, 0), 85.0],
	["Chest", "UpperArmR", Vector3(0.25, 1.55, 0), 85.0],
	["Hips", "ThighL", Vector3(-0.11, 0.935, 0), 95.0],
	["Hips", "ThighR", Vector3(0.11, 0.935, 0), 95.0],
]
## parent, child, joint position, which way the lower limb folds (+1 forward, -1 back)
const HINGE_JOINTS: Array[Array] = [
	["UpperArmL", "ForearmL", Vector3(-0.285, 1.235, 0), 1.0],
	["UpperArmR", "ForearmR", Vector3(0.285, 1.235, 0), 1.0],
	["ThighL", "ShinL", Vector3(-0.11, 0.485, 0), -1.0],
	["ThighR", "ShinR", Vector3(0.11, 0.485, 0), -1.0],
]

var record: Ledger.Entry
var health: float = 100.0:
	get:
		return record.health if record != null else health
	set(value):
		health = value
		if record != null:
			record.health = value
			if value <= 0.0:
				record.health_state = Ledger.HealthState.DEAD
			elif not down:
				record.health_state = (
					Ledger.HealthState.WOUNDED if value < 99.0 else Ledger.HealthState.FIT
				)
## Which limbs are spoiled, and how much breath is left.
var condition: InfantryCondition = InfantryCondition.new():
	get:
		return record.condition if record != null else condition
## Flat on the belly, as opposed to down on the back with a wound.
var prone: bool = false
## Riding on a bench, with the legs bent and the feet on the truck bed.
var seated: bool = false
## Hands up and weapon gone.
var surrendered: bool = false
var armored: bool = false
## What is in the hands, for those drawing the soldier.
var carried: Weapon.Kind = Weapon.Kind.RIFLE
var tint: Color = Color(0.25, 0.35, 0.3)
var team: int = 0
## The movement being made, shared by the hit boxes and the model drawn over them.
var clip: String = ""
var clip_speed: float = 1.0
## Holds a rifle up, and carries it in the hands.
var armed: bool = false
## Drawn in place of the boxes; none where nobody is watching.
var model: SoldierModel
var can_go_down: bool = false
var down: bool = false:
	get:
		return record.health_state == Ledger.HealthState.DOWN if record != null else down
	set(value):
		down = value
		if record != null and record.is_alive():
			record.health_state = Ledger.HealthState.DOWN if value else Ledger.HealthState.WOUNDED
var bleeding: float = 0.0:
	get:
		return record.bleeding if record != null else bleeding
	set(value):
		bleeding = value
		if record != null:
			record.bleeding = value

var _parts: Dictionary[String, SoldierPart] = {}
var _lean: Vector2 = Vector2.ZERO
var _lean_speed: Vector2 = Vector2.ZERO
var _crouch: float = 0.0
var _stride: float = 0.0
var _gait: float = 0.0
var _aim: float = 0.0
var _posed: bool = false
var _clock: float = 0.0
var _frame: int = -1
var _from_clip: String = ""
var _from_frame: int = 0
var _blend: float = 1.0
var _ragdoll_permitted: Callable
var _native_contact: bool = false
var _native_arms: Dictionary[SoldierPart, Transform3D] = {}


func soldier_id() -> int:
	return record.id if record != null else get_instance_id()


func _ready() -> void:
	set_process(false)
	var colors: Array[Color] = [tint, Color(0.72, 0.55, 0.42), tint.darkened(0.35)]
	for row: Array in PARTS:
		_add_part(row, colors[row[6]])
	if armored:
		_parts["Head"].wear(SoldierPart.Armor.HELMET)
		_add_plate("Head", Vector3(0.25, 0.12, 0.27), Vector3(0, 0.08, 0))
		_parts["Chest"].wear(SoldierPart.Armor.PLATES)
		_add_plate("Chest", Vector3(0.34, 0.34, 0.27), Vector3.ZERO)
	if armed:
		_add_mesh(
			_parts["Chest"], Vector3(0.06, 0.09, 0.7), Vector3(0.12, -0.04, 0.38), Color.BLACK
		)
	_posed = not armed
	if DisplayServer.get_name() != "headless":
		_show_model()


## The boxes stay as what rounds hit; only their looks are swapped.
func _show_model() -> void:
	for body: SoldierPart in _parts.values():
		for child: Node in body.get_children():
			if child is MeshInstance3D:
				(child as MeshInstance3D).hide()
	model = SoldierModel.new(self)
	add_child(model)


func crouching() -> float:
	return _crouch


func gait() -> float:
	return _gait


func is_alive() -> bool:
	return health > 0.0


## Alive and able to fight.
func is_fit() -> bool:
	return is_alive() and not down


func stop_bleeding() -> void:
	bleeding = 0.0


func part(part_name: String) -> SoldierPart:
	return _parts[part_name]


## Applies a wound's damage and the shove of the round that caused it.
func hurt(hit_part: SoldierPart, damage: float, momentum: Vector3, at: Vector3) -> void:
	if not is_alive():
		_death_impulse(hit_part, momentum, at)
		return
	health = maxf(health - damage, 0.0)
	condition.injure(hit_part.name, damage)
	if not is_alive():
		_go_limp()
		_death_impulse(hit_part, momentum, at)
		died.emit()
		return
	_posed = false
	var local: Vector3 = global_basis.inverse() * momentum.normalized()
	_lean_speed += Vector2(local.x, local.z) * clampf(damage / 40.0, 0.2, 1.5) * 3.0
	if can_go_down and health < DOWN_BELOW:
		bleeding = (100.0 - health) * BLEED
		if not down:
			_lie_down()


func _death_impulse(hit_part: SoldierPart, momentum: Vector3, at: Vector3) -> void:
	if PhysicsServer3D.body_get_space(hit_part.get_rid()).is_valid():
		hit_part.apply_impulse(momentum * DEATH_IMPULSE_SCALE, at - hit_part.global_position)


## `crouch` runs from 0 (standing) to 1. `gait` is 0 when still, 1 at a run.
func set_motion(crouch: float, stride: float, gait: float) -> void:
	if is_equal_approx(crouch, _crouch) and is_equal_approx(gait, _gait) and gait == 0.0:
		return
	_crouch = crouch
	_stride = stride
	_gait = gait
	_posed = false


func set_prone(flat: bool) -> void:
	if flat == prone:
		return
	prone = flat
	_posed = false


func set_seated(value: bool) -> void:
	seated = value
	set_motion(1.0 if value else 0.0, 0.0, 0.0)
	_posed = false


## Tips the torso and rifle up (positive) or down toward a target.
func set_aim(pitch: float) -> void:
	var wanted: float = clampf(pitch, -MAX_AIM_PITCH, MAX_AIM_PITCH)
	if absf(wanted - _aim) < 0.01:
		return
	_aim = wanted
	_posed = false


## The torso is thrown back by a hit and springs upright again.
func _physics_process(delta: float) -> void:
	if down and bleeding > 0.0:
		health = maxf(health - bleeding * delta, 0.0)
		if not is_alive():
			_go_limp()
			died.emit()
			return
	if _lean != Vector2.ZERO or _lean_speed != Vector2.ZERO:
		_lean_speed -= (_lean * FLINCH_STIFFNESS + _lean_speed * FLINCH_DAMPING) * delta
		_lean += _lean_speed * delta
		if _lean.length() < 0.001 and _lean_speed.length() < 0.01:
			_lean = Vector2.ZERO
			_lean_speed = Vector2.ZERO
		_posed = false
	if armed:
		_advance_clip(delta)
	if not _posed:
		_pose()
		_posed = true


## The clip that suits what the soldier is doing.
func wanted_clip() -> String:
	var moving: bool = _gait > 0.5
	var wanted: String = "stand_aim" if armed else "stand"
	if not is_alive():
		return "die_back"
	if down:
		return "hurt"
	if surrendered:
		return "surrender"
	if seated:
		return "crouch_aim"
	if prone:
		return "stand_aim"
	if _crouch > 0.5:
		wanted = "crouch_walk" if moving else "crouch_aim"
	elif moving:
		wanted = "jog"
	if carried == Weapon.Kind.LAUNCHER and not moving and armed:
		wanted = "tube_crouch" if wanted == "crouch_aim" else "tube_stand"
	return wanted


## How the torso is turned at the waist, by a hit and by aiming, in the model's space.
func waist_bend() -> Basis:
	var toward: Vector3 = Vector3(_lean.x, 0.0, _lean.y)
	var flinch: Basis = Basis.IDENTITY
	if not toward.is_zero_approx():
		flinch = Basis(Vector3.UP.cross(toward).normalized(), toward.length())
	var turn := Basis(Vector3.UP, PI)
	var aimed: float = 0.0 if surrendered or prone or down else _aim
	return turn * flinch * turn * Basis(Vector3.RIGHT, aimed)


func _advance_clip(delta: float) -> void:
	var wanted: String = wanted_clip()
	clip_speed = 1.8 if wanted == "crouch_walk" else (1.3 if wanted == "jog" else 1.0)
	if wanted != clip:
		_from_clip = clip
		_from_frame = maxi(_frame, 0)
		clip = wanted
		_clock = 0.0
		_frame = -1
		_blend = 1.0 if _from_clip == "" else 0.0
	_clock += delta * clip_speed
	if _blend < 1.0:
		_blend = minf(_blend + delta / 0.2, 1.0)
		_posed = false
	var now: int = PoseBook.frame(clip, _clock)
	if now != _frame:
		_frame = now
		_posed = false


## Where the model stands in the soldier's own space.
func _model_frame() -> Transform3D:
	var turn := Basis(Vector3.UP, PI)
	if prone and not down:
		return Transform3D(turn * Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0.0, 0.2, -1.36))
	var upright := Transform3D(turn, Vector3.ZERO)
	if down or not is_alive():
		# The soldier is tipped onto its back; the model is not, its clip lies down by itself.
		var tipped := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3.ZERO)
		return tipped * upright.translated(Vector3.DOWN * LIE_HEIGHT)
	return upright


## Places every part where the model's skeleton has it.
func _pose_skeleton() -> void:
	var now: Dictionary = PoseBook.parts(clip, maxi(_frame, 0))
	var before: Dictionary = now
	if _blend < 1.0:
		before = PoseBook.parts(_from_clip, _from_frame)
	var bend: Basis = waist_bend()
	var waist: Vector3 = now["waist"]
	var about := Transform3D(bend, waist - bend * waist)
	var stands: Transform3D = _model_frame()
	for row: Array in PARTS:
		var part_name: String = row[0]
		var place: Transform3D = (before[part_name] as Transform3D).interpolate_with(
			now[part_name], _blend
		)
		if PoseBook.UPPER.has(part_name):
			place = about * place
		_parts[part_name].transform = stands * place
	if seated and is_alive() and not down:
		_pose_seated_legs()


## Keep the hit volumes with the bent legs drawn by SoldierModel.
func _pose_seated_legs() -> void:
	var hip: Vector3 = _parts["Hips"].position
	for side: int in 2:
		var suffix: String = "L" if side == 0 else "R"
		var joint: Vector3 = hip + Vector3(-0.11 if side == 0 else 0.11, -0.06, 0.0)
		var knee: Vector3 = joint + Vector3(0.0, -0.06, 0.42)
		_parts["Thigh" + suffix].transform = Transform3D(
			Basis(Vector3.RIGHT, PI * 0.5), (joint + knee) * 0.5
		)
		_parts["Shin" + suffix].transform = Transform3D(Basis.IDENTITY, knee + Vector3.DOWN * 0.22)


## Places every part. Armed soldiers take the skeleton's pose; bare targets are posed here from
## crouch, stride and flinch.
func _pose() -> void:
	if armed:
		if clip == "":
			_advance_clip(0.0)
		_pose_skeleton()
		return
	var toward: Vector3 = Vector3(_lean.x, 0.0, _lean.y)
	var flinch: Basis = Basis.IDENTITY
	if not toward.is_zero_approx():
		flinch = Basis(Vector3.UP.cross(toward).normalized(), toward.length())
	var drop: Vector3 = Vector3.DOWN * CROUCH_DROP * _crouch
	var torso: Basis = flinch * Basis(Vector3.RIGHT, CROUCH_LEAN * _crouch - _aim)
	var waist: Transform3D = Transform3D(torso, WAIST + drop) * Transform3D(Basis(), -WAIST)
	for row: Array in PARTS:
		if row[5]:
			_parts[row[0]].transform = waist * Transform3D(Basis(), row[2])
	_parts["Hips"].transform = Transform3D(Basis(), Vector3(0.0, 1.03, 0.0) + drop)
	for side: int in 2:
		var suffix: String = "L" if side == 0 else "R"
		var swing: float = sin(_stride + side * PI) * STRIDE_SWING * _gait
		var knee_bend: float = maxf(cos(_stride + side * PI), 0.0) * STRIDE_SWING * _gait
		var hip_angle: float = lerpf(-swing, CROUCH_THIGH, _crouch)
		var knee_angle: float = lerpf(-swing + knee_bend, 0.0, _crouch)
		var hip: Transform3D = _pivot("Thigh" + suffix, 0.935, hip_angle, drop)
		_parts["Thigh" + suffix].transform = hip
		var knee: Vector3 = hip * Vector3(0.0, 0.485 - 0.71, 0.0)
		var shin: Basis = Basis(Vector3.RIGHT, knee_angle)
		_parts["Shin" + suffix].transform = Transform3D(shin, knee + shin * Vector3(0, -0.245, 0))
		if armed:
			_pose_arm(suffix, waist)
	_pose_stance(waist)


## Hands up, or the whole figure laid on its front.
func _pose_stance(waist: Transform3D) -> void:
	if surrendered:
		for side: float in [-1.0, 1.0]:
			var suffix: String = "L" if side < 0.0 else "R"
			var raised := Transform3D(Basis(), waist * Vector3(side * 0.3, 1.68, 0.0))
			_parts["UpperArm" + suffix].transform = raised
			_parts["Forearm" + suffix].transform = raised.translated(Vector3.UP * 0.32)
	if prone:
		# Laid forward about the chest, so the body stays over the spot it held.
		var lay := Transform3D(Basis(Vector3.RIGHT, PI * 0.5), Vector3(0.0, 0.22, -1.36))
		for body: SoldierPart in _parts.values():
			body.transform = lay * body.transform


## Both arms reach forward to the rifle.
func _pose_arm(suffix: String, waist: Transform3D) -> void:
	var upper: Transform3D = (
		waist * _pivot("UpperArm" + suffix, 1.55, deg_to_rad(-40.0), Vector3.ZERO)
	)
	_parts["UpperArm" + suffix].transform = upper
	var elbow: Vector3 = upper * Vector3(0.0, 1.235 - 1.40, 0.0)
	var fore: Basis = waist.basis * Basis(Vector3.RIGHT, deg_to_rad(-90.0))
	_parts["Forearm" + suffix].transform = Transform3D(fore, elbow + fore * Vector3(0, -0.165, 0))


## A limb turned forward or back about a joint at `height`, level with its own side.
func _pivot(part_name: String, height: float, angle: float, shift: Vector3) -> Transform3D:
	var rest: Vector3 = _rest(part_name)
	var joint: Vector3 = Vector3(rest.x, height, rest.z)
	var turn: Basis = Basis(Vector3.RIGHT, angle)
	return Transform3D(turn, joint + shift + turn * (rest - joint))


static func _rest(part_name: String) -> Vector3:
	for row: Array in PARTS:
		if row[0] == part_name:
			return row[2]
	return Vector3.ZERO


func restore_down_pose() -> void:
	rotation.x = -PI * 0.5
	_posed = false
	for body: SoldierPart in _parts.values():
		body.collision_layer = RAGDOLL_LAYER


## Flat on the back, out of everyone's way but still there to be hit.
func _lie_down() -> void:
	down = true
	_crouch = 0.0
	_gait = 0.0
	_aim = 0.0
	rotation.x = -PI * 0.5
	position.y += LIE_HEIGHT
	_posed = false
	for body: SoldierPart in _parts.values():
		body.collision_layer = RAGDOLL_LAYER
	downed.emit()


func detach_hit_parts(permit_ragdoll: Callable) -> void:
	_ragdoll_permitted = permit_ragdoll
	for part: SoldierPart in _parts.values():
		PhysicsServer3D.body_set_space(part.get_rid(), RID())


func set_native_contact(enabled: bool) -> void:
	if not _ragdoll_permitted.is_valid() or not is_fit() or _native_contact == enabled:
		return
	_native_contact = enabled
	for part_name: String in ["Chest", "Hips"]:
		var space: RID = get_world_3d().space if enabled else RID()
		PhysicsServer3D.body_set_space(_parts[part_name].get_rid(), space)


func _process(_delta: float) -> void:
	for linked: SoldierPart in _native_arms:
		linked.global_transform = _parts["Chest"].global_transform * _native_arms[linked]


func _go_limp() -> void:
	set_physics_process(false)
	if _ragdoll_permitted.is_valid():
		if not _ragdoll_permitted.call():
			_crouch = 0.0
			_gait = 0.0
			rotation.x = -PI * 0.5
			position.y += LIE_HEIGHT
			if armed:
				# Straight to the end of the fall.
				_advance_clip(0.0)
				_frame = PoseBook.frame(clip, 60.0)
				_blend = 1.0
			_pose()
			return
		for part: SoldierPart in _parts.values():
			if _is_articulated(part.name):
				PhysicsServer3D.body_set_space(part.get_rid(), get_world_3d().space)
			else:
				_native_arms[part] = (
					_parts["Chest"].global_transform.affine_inverse() * part.global_transform
				)
		set_process(true)
	# Joints measure their limits from the pose they are made in, so make them in the rest pose.
	var pose: Dictionary[SoldierPart, Transform3D] = {}
	for row: Array in PARTS:
		var body: SoldierPart = _parts[row[0]]
		pose[body] = body.transform
		body.transform = Transform3D(Basis(), row[2])
		body.force_update_transform()
	_add_joints()
	for body: SoldierPart in _parts.values():
		body.transform = pose[body]
		body.force_update_transform()
		body.collision_layer = RAGDOLL_LAYER
		body.collision_mask = 1 | RAGDOLL_LAYER
		body.freeze = not _is_articulated(body.name)


func _is_articulated(part_name: StringName) -> bool:
	return (
		not _ragdoll_permitted.is_valid()
		or (not part_name.begins_with("UpperArm") and not part_name.begins_with("Forearm"))
	)


func _add_joints() -> void:
	for row: Array in BALL_JOINTS:
		if not _is_articulated(row[1]):
			continue
		var joint: ConeTwistJoint3D = ConeTwistJoint3D.new()
		joint.swing_span = deg_to_rad(row[3])
		joint.twist_span = deg_to_rad(25.0)
		# The joint's X axis is its twist axis; point it along the limb.
		_connect_joint(joint, row, Basis(Vector3.BACK, PI * 0.5))
	for row: Array in HINGE_JOINTS:
		if not _is_articulated(row[1]):
			continue
		var joint: HingeJoint3D = HingeJoint3D.new()
		joint.set_flag(HingeJoint3D.FLAG_USE_LIMIT, true)
		# Jolt measures this hinge opposite to the turn about +X, so a forward fold is positive.
		var folds: float = row[3]
		joint.set_param(HingeJoint3D.PARAM_LIMIT_LOWER, deg_to_rad(0.0 if folds > 0.0 else -130.0))
		joint.set_param(HingeJoint3D.PARAM_LIMIT_UPPER, deg_to_rad(130.0 if folds > 0.0 else 0.0))
		# A hinge turns about its Z axis; lay that across the body.
		_connect_joint(joint, row, Basis(Vector3.UP, PI * 0.5))


func _connect_joint(joint: Joint3D, row: Array, basis_of_joint: Basis) -> void:
	joint.name = "Joint%s" % row[1]
	joint.transform = Transform3D(basis_of_joint, row[2])
	add_child(joint)
	joint.node_a = joint.get_path_to(_parts[row[0]])
	joint.node_b = joint.get_path_to(_parts[row[1]])


func _add_part(row: Array, color: Color) -> void:
	var body: SoldierPart = SoldierPart.new()
	body.name = row[0]
	body.setup(row[1], row[4])
	body.mass = row[3]
	body.position = row[2]
	body.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	body.freeze = true
	body.collision_layer = LIVE_LAYER
	body.collision_mask = 0
	_add_mesh(body, row[1], Vector3.ZERO, color)
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = row[1]
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.name = "Shape"
	collider.shape = shape
	body.add_child(collider)
	add_child(body)
	_parts[row[0]] = body


## Armor is only for show; the part decides what it covers.
func _add_plate(part_name: String, size: Vector3, at: Vector3) -> void:
	_add_mesh(_parts[part_name], size, at, Color(0.12, 0.13, 0.15))


static func _add_mesh(body: Node3D, size: Vector3, at: Vector3, color: Color) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	mesh.material = material
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = at
	body.add_child(visual)
