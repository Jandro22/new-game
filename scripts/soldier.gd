class_name Soldier
extends Node3D
## A body made of hit volumes. It flinches when shot and goes limp when it dies.
## Faces +Z; the origin is at the feet.

signal died

const LIVE_LAYER: int = 2
const RAGDOLL_LAYER: int = 4
const WAIST: Vector3 = Vector3(0.0, 1.125, 0.0)
const FLINCH_STIFFNESS: float = 140.0
const FLINCH_DAMPING: float = 14.0
## Bullets carry little momentum; this exaggerates it enough to read on a falling body.
const DEATH_IMPULSE_SCALE: float = 8.0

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
	["Hips", "ThighL", Vector3(-0.11, 0.935, 0), 55.0],
	["Hips", "ThighR", Vector3(0.11, 0.935, 0), 55.0],
]
## parent, child, joint position, which way the lower limb folds (+1 forward, -1 back)
const HINGE_JOINTS: Array[Array] = [
	["UpperArmL", "ForearmL", Vector3(-0.285, 1.235, 0), 1.0],
	["UpperArmR", "ForearmR", Vector3(0.285, 1.235, 0), 1.0],
	["ThighL", "ShinL", Vector3(-0.11, 0.485, 0), -1.0],
	["ThighR", "ShinR", Vector3(0.11, 0.485, 0), -1.0],
]

var health: float = 100.0
var armored: bool = false
var tint: Color = Color(0.25, 0.35, 0.3)

var _parts: Dictionary[String, SoldierPart] = {}
var _lean: Vector2 = Vector2.ZERO
var _lean_speed: Vector2 = Vector2.ZERO


func _ready() -> void:
	var colors: Array[Color] = [tint, Color(0.72, 0.55, 0.42), tint.darkened(0.35)]
	for row: Array in PARTS:
		_add_part(row, colors[row[6]])
	if armored:
		_parts["Head"].wear(SoldierPart.Armor.HELMET)
		_add_plate("Head", Vector3(0.25, 0.12, 0.27), Vector3(0, 0.08, 0))
		_parts["Chest"].wear(SoldierPart.Armor.PLATES)
		_add_plate("Chest", Vector3(0.34, 0.34, 0.27), Vector3.ZERO)
	set_physics_process(false)


func is_alive() -> bool:
	return health > 0.0


func part(part_name: String) -> SoldierPart:
	return _parts[part_name]


## Applies a wound's damage and the shove of the round that caused it.
func hurt(hit_part: SoldierPart, damage: float, momentum: Vector3, at: Vector3) -> void:
	if not is_alive():
		hit_part.apply_impulse(momentum * DEATH_IMPULSE_SCALE, at - hit_part.global_position)
		return
	health = maxf(health - damage, 0.0)
	if not is_alive():
		_go_limp()
		hit_part.apply_impulse(momentum * DEATH_IMPULSE_SCALE, at - hit_part.global_position)
		died.emit()
		return
	var local: Vector3 = global_basis.inverse() * momentum.normalized()
	_lean_speed += Vector2(local.x, local.z) * clampf(damage / 40.0, 0.2, 1.5) * 3.0
	set_physics_process(true)


## The torso is thrown back by a hit and springs upright again.
func _physics_process(delta: float) -> void:
	_lean_speed -= (_lean * FLINCH_STIFFNESS + _lean_speed * FLINCH_DAMPING) * delta
	_lean += _lean_speed * delta
	if _lean.length() < 0.001 and _lean_speed.length() < 0.01:
		_lean = Vector2.ZERO
		set_physics_process(false)
	_pose_torso()


func _pose_torso() -> void:
	var toward: Vector3 = Vector3(_lean.x, 0.0, _lean.y)
	var turn: Basis = Basis.IDENTITY
	if not toward.is_zero_approx():
		turn = Basis(Vector3.UP.cross(toward).normalized(), toward.length())
	for row: Array in PARTS:
		if row[5]:
			var rest: Vector3 = row[2]
			_parts[row[0]].transform = Transform3D(turn, WAIST + turn * (rest - WAIST))


func _go_limp() -> void:
	set_physics_process(false)
	for body: SoldierPart in _parts.values():
		body.collision_layer = RAGDOLL_LAYER
		body.collision_mask = 1 | RAGDOLL_LAYER
		body.freeze = false
	for row: Array in BALL_JOINTS:
		var joint: ConeTwistJoint3D = ConeTwistJoint3D.new()
		joint.swing_span = deg_to_rad(row[3])
		joint.twist_span = deg_to_rad(25.0)
		# The joint's X axis is its twist axis; point it along the limb.
		_connect_joint(joint, row, Basis(Vector3.BACK, PI * 0.5))
	for row: Array in HINGE_JOINTS:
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
