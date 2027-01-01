class_name SoldierModel
extends Node3D
## The skinned soldier seen in place of the hit boxes. It only watches its Soldier.

const PEOPLE: String = "res://assets/soldiers/people.glb"
const ART: String = "res://assets/soldiers/"
const SHADERS: String = "res://assets/shaders/%s.gdshader"
const LOOPS: Array[String] = [
	"stand",
	"stand_aim",
	"jog",
	"crouch_aim",
	"crouch_walk",
	"hurt",
	"surrender",
	"tube_stand",
	"tube_crouch"
]
## Cloth, shirt, webbing, straps, helmet, steel, packs, white, red, boots, soles, torch.
## An alpha of zero means no camouflage print.
const PALETTES: Array[String] = [
	(
		"ffffffff 5c4a3400 4a523800 282a2400 ffffffff 2d2d2d00 464e3600 cdc8be00 961c1800"
		+ " 1e1d1c00 14141400 464e3600"
	),
	(
		"62614800 786e5a00 5c5a3e00 462c1c00 484c3800 37373700 56543a00 cdc8be00 961c1800"
		+ " 221f1d00 16161600 464a3200"
	),
	# Black: near-black fatigues and gear.
	(
		"24262a00 1a1c1f00 14151700 0e0f1000 1c1d2000 20202000 18191b00 cdc8be00 961c1800"
		+ " 0c0c0c00 08080800 16171900"
	),
]
const FACES: Array[int] = [0, 1, 2, 3, 4, 5, 6, 7]
const SKINS: Array[String] = [
	"young_a", "young_b", "middle", "young_a", "tan", "dark_a", "dark_b", "middle"
]
const BROWS: Array[int] = [1, 2, 2, 2, 2, 1, 1, 1]
## Out to this distance (as seen at a normal field of view) the pose moves every frame.
const SMOOTH_TO: float = 90.0

static var _scene: PackedScene
static var _meshes: Dictionary[String, Array] = {}
static var _paint: Dictionary[String, Material] = {}

var _who: Soldier
var _player: AnimationPlayer
var _bones: Skeleton3D
var _clip: String = ""
var _waited: float = 0.0
var _gun: Array[Node3D] = []
## The model and stance the held meshes were made for.
var _held: String = ""


func _init(who: Soldier) -> void:
	_who = who
	name = "Model"
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _ready() -> void:
	var rig: Node3D = make_rig()
	add_child(rig)
	_player = rig.find_children("*", "AnimationPlayer", true, false)[0]
	_bones = rig.find_children("*", "Skeleton3D", true, false)[0]
	_dress()
	_follow()
	_choose()
	_player.advance(0.0)


## An undressed skeleton with its movements, advanced by hand.
static func make_rig() -> Node3D:
	_stock()
	var rig: Node3D = _scene.instantiate()
	var player: AnimationPlayer = rig.find_children("*", "AnimationPlayer", true, false)[0]
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	return rig


static func _stock() -> void:
	if _scene != null:
		return
	var root: Node = (load(PEOPLE) as PackedScene).instantiate()
	for found: Node in root.find_children("*", "MeshInstance3D", true, false):
		var part := found as MeshInstance3D
		_meshes[String(part.name)] = [part.mesh, part.skin]
		part.get_parent().remove_child(part)
		part.free()
	var player: AnimationPlayer = root.find_children("*", "AnimationPlayer", true, false)[0]
	for clip: String in LOOPS:
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	root.scene_file_path = ""
	_scene = PackedScene.new()
	_scene.pack(root)
	root.free()


## Hangs one named mesh on a skeleton made by make_rig().
static func put(bones: Skeleton3D, mesh_name: String, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = mesh_name
	part.mesh = _meshes[mesh_name][0]
	part.skin = _meshes[mesh_name][1]
	bones.add_child(part)
	part.skeleton = NodePath("..")
	if material != null:
		part.material_override = material
	return part


static func _shader(key: String, file: String, values: Dictionary) -> Material:
	if not _paint.has(key):
		var material := ShaderMaterial.new()
		material.shader = load(SHADERS % file)
		for parameter: String in values:
			material.set_shader_parameter(parameter, values[parameter])
		_paint[key] = material
	return _paint[key]


static func cloth(side: int) -> Material:
	var colours := PackedColorArray()
	for code: String in PALETTES[side].split(" "):
		colours.append(Color(code))
	return _shader(
		"cloth%d" % side,
		"uniform",
		{
			"fabric": load(ART + "fabric.png"),
			"folds": load(ART + "folds.png"),
			"grime": load(ART + "grime.webp"),
			"print_map": load(ART + "woodland.webp"),
			"palette": colours
		}
	)


static func skin(face: int) -> Material:
	return _shader(
		"skin " + SKINS[face],
		"skin",
		{
			"skin": load(ART + "skin_%s.webp" % SKINS[face]),
			"detail": load(ART + "skin_detail.webp"),
			"grime": load(ART + "grime.webp"),
			"print_map": load(ART + "woodland.webp")
		}
	)


static func steel() -> Material:
	return _shader(
		"weapon",
		"weapon",
		{"skin": load(ART + "gun_skin.png"), "relief": load(ART + "gun_skin_n.png")}
	)


static func _plain(key: String, texture: String, color: Color) -> StandardMaterial3D:
	if not _paint.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_texture = load(ART + texture)
		material.albedo_color = color
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
		material.roughness = 0.7
		_paint[key] = material
	return _paint[key]


## Puts the right gun in the hands, again whenever it changes.
func _arm_with() -> void:
	if not _who.armed:
		return
	var wanted: String = GunArt.model(_who.carried, _side())
	var key: String = "%s %d %s" % [wanted, _who.carried, _who.prone]
	if key == _held:
		return
	_held = key
	for old: Node3D in _gun:
		old.queue_free()
	_gun.clear()
	var kind: Weapon.Kind = _who.carried
	if not GunShapes.PARTS.has(kind) or GunShapes.builds_on_rifle(kind):
		for part: String in GunArt.meshes(wanted, _who.prone):
			_gun.append(put(_bones, part, steel()))
	var shape: BoneAttachment3D = GunShapes.make(_bones, kind, steel())
	if shape != null:
		_gun.append(shape)


## Blue wears the woodland print, Red olive drab, Black near-black.
func _side() -> int:
	if _who.tint.v < 0.15:
		return 2
	return 0 if _who.tint.b > _who.tint.r else 1


func _dress() -> void:
	var side: int = _side()
	var face: int = FACES[absi(_who.soldier_id()) % FACES.size()]
	var worn: Array[String] = ["us_suit" if side == 0 else "jna_suit"]
	# Black fights in the American helmet over the other suit, so its outline differs from Red's.
	worn.append("jna_helmet" if side == 1 else "us_helmet")
	for item: String in worn:
		put(_bones, item, cloth(side))
	put(_bones, "head_%d" % face, skin(face))
	put(_bones, "hands", skin(face))
	var eyes: MeshInstance3D = put(_bones, "eyes_%d" % face, null)
	eyes.set_surface_override_material(0, _plain("eyes", "eyes.webp", Color(0.8, 0.8, 0.8)))
	eyes.set_surface_override_material(
		1, _plain("brow%d" % BROWS[face], "brow_%d.png" % BROWS[face], Color(0.27, 0.21, 0.17))
	)
	eyes.visibility_range_end = 30.0
	_arm_with()


func _follow() -> void:
	var frame: Transform3D = _who.get_global_transform_interpolated()
	var foot: Vector3 = frame.origin
	if _who.down:
		foot.y -= Soldier.LIE_HEIGHT
	# The models face -Z and soldiers +Z.
	var yaw: float = frame.basis.get_euler().y
	var facing := Basis(Vector3.UP, yaw + PI)
	if _who.seated:
		facing = frame.basis.orthonormalized() * Basis(Vector3.UP, PI)
	if _who.prone:
		foot += Vector3.UP * 0.2 - Basis(Vector3.UP, yaw).z * 1.36
		facing *= Basis(Vector3.RIGHT, -PI * 0.5)
	global_transform = Transform3D(facing, foot)


## Plays whatever movement the soldier is making. Returns its speed.
func _choose() -> float:
	var wanted: String = _who.clip if _who.clip != "" else _who.wanted_clip()
	if not _who.is_alive():
		wanted = "die_back"
	if wanted != _clip:
		_clip = wanted
		_player.play(wanted, 0.2)
	return _who.clip_speed


## Twists the drawn torso as the hit boxes are twisted.
func _bend() -> void:
	var waist: int = _bones.find_bone(PoseBook.WAIST_BONE)
	var held: Transform3D = _bones.get_bone_global_pose(waist)
	var above: Basis = _bones.get_bone_global_pose(_bones.get_bone_parent(waist)).basis
	var turned: Basis = above.inverse() * _who.waist_bend() * held.basis
	_bones.set_bone_pose_rotation(waist, turned.get_rotation_quaternion())


func _process(delta: float) -> void:
	_arm_with()
	for part: Node3D in _gun:
		part.visible = not _who.surrendered
	_follow()
	_waited += delta
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera != null and _waited < _interval(camera):
		return
	var speed: float = _choose()
	_player.advance(_waited * speed)
	if _who.is_alive():
		_bend()
		if _who.seated and not _who.down:
			_seat_legs()
	_waited = 0.0


## Rotate the thighs forward and the shins down while keeping the animated torso and hands.
func _seat_legs() -> void:
	for suffix: String in ["l", "r"]:
		_point_bone("thigh_" + suffix, "calf_" + suffix, Vector3(0.0, -0.06, -0.42))
		_point_bone("calf_" + suffix, "foot_" + suffix, Vector3.DOWN)


func _point_bone(name: String, child_name: String, direction: Vector3) -> void:
	var bone: int = _bones.find_bone(name)
	var child: int = _bones.find_bone(child_name)
	if bone < 0 or child < 0:
		return
	var pose: Transform3D = _bones.get_bone_global_pose(bone)
	var current: Vector3 = _bones.get_bone_global_pose(child).origin - pose.origin
	if current.length_squared() < 0.00001:
		return
	var turn := Basis(Quaternion(current.normalized(), direction.normalized()))
	var parent: int = _bones.get_bone_parent(bone)
	var parent_basis: Basis = (
		_bones.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
	)
	var local: Basis = parent_basis.inverse() * turn * pose.basis
	_bones.set_bone_pose_rotation(bone, local.get_rotation_quaternion())


## Seconds between pose updates. Goes by how big the soldier looks, so a scope counts as closer.
func _interval(camera: Camera3D) -> float:
	var apparent: float = (
		camera.global_position.distance_to(global_position)
		* tan(deg_to_rad(camera.fov) * 0.5)
		/ tan(deg_to_rad(75.0) * 0.5)
	)
	if apparent < SMOOTH_TO:
		return 0.0
	return 1.0 / 30.0 if apparent < SMOOTH_TO * 2.0 else 1.0 / 15.0
