class_name WeaponView
extends Node3D
## The rifle and hands held in view: sway, kick, muzzle flash and a synthesized shot.

const HIP: Vector3 = Vector3(0.13, -0.14, -0.56)
const AIMED: Vector3 = Vector3(0.0, -0.075, -0.56)
const SAMPLE_RATE: int = 22050
## Where the M16A2's grip sits relative to this node; other guns are moved to put their own rear
## sight on the same line.
const GRIP: Vector3 = Vector3(0.0, 0.075 - 0.1755, 0.28)
## Where the shoulders sit as the eye sees them from the hip: low and back, out of the way.
const SHOULDERS: Dictionary[String, Vector3] = {
	"l": Vector3(-0.22, -0.44, -0.10), "r": Vector3(0.27, -0.40, 0.08)
}

## How far the sights are off the centre of view while aiming, as (yaw, pitch). Rounds go where
## the sights point.
var aim_offset: Vector2 = Vector2.ZERO

var _kick: float = 0.0
var _kick_velocity: float = 0.0
var _kick_pitch: float = 0.0
var _kick_roll: float = 0.0
var _look_sway: Vector2 = Vector2.ZERO
var _bob: float = 0.0
var _flash_left: float = 0.0
var _reload_blend: float = 0.0
var _flash: OmniLight3D = OmniLight3D.new()
var _hip: Vector3 = HIP
var _turn: Vector3 = Vector3.ZERO
var _kind: Weapon.Kind = Weapon.Kind.RIFLE
var _rig: Node3D
var _arms: Array[MeshInstance3D] = []
var _shot: AudioStreamPlayer = AudioStreamPlayer.new()
var _reload_sound: AudioStreamPlayer = AudioStreamPlayer.new()


func _ready() -> void:
	position = HIP
	if DisplayServer.get_name() == "headless":
		_box("Receiver", Vector3(0.05, 0.08, 0.34), Vector3.ZERO)
	else:
		_hold_rifle()
	_flash.name = "Flash"
	_flash.light_color = Color(1.0, 0.7, 0.35)
	_flash.omni_range = 6.0
	_flash.position = Vector3(0.0, 0.01, -0.46)
	_flash.visible = false
	add_child(_flash)
	_shot.name = "Shot"
	_shot.stream = make_shot()
	_shot.volume_db = -8.0
	_shot.max_polyphony = 6
	add_child(_shot)
	_reload_sound.name = "ReloadClick"
	_reload_sound.stream = make_reload_click()
	_reload_sound.volume_db = -10.0
	add_child(_reload_sound)


func animate(
	delta: float,
	aiming: bool,
	speed: float,
	grounded: bool,
	reloading: bool = false,
	sway_offset: Vector2 = Vector2.ZERO,
	free_aim: Vector2 = Vector2.ZERO,
	obstruction: float = 0.0,
	checking: bool = false
) -> void:
	# A launcher's firing hand sits over its sight, so the arms drop out of view to aim it.
	for arm: MeshInstance3D in _arms:
		if is_instance_valid(arm):
			arm.visible = not (aiming and _kind == Weapon.Kind.LAUNCHER)
	var stride: float = speed if grounded else 0.0
	_bob += delta * stride * 1.7
	var sprinting: bool = not aiming and speed > MovementModel.WALK_SPEED + 0.5 and grounded
	var sway: float = (
		clampf(stride / MovementModel.SPRINT_SPEED, 0.0, 1.0) * (0.0018 if aiming else 0.011)
	)
	var base: Vector3 = AIMED if aiming else HIP
	if sprinting:
		base += Vector3(-0.04, -0.055, 0.04)
	_reload_blend = lerpf(_reload_blend, 1.0 if reloading else 0.0, 1.0 - exp(-10.0 * delta))
	var reload_pos: Vector3 = Vector3(-0.06, -0.14, 0.05) * _reload_blend
	_look_sway = _look_sway.lerp(Vector2.ZERO, 1.0 - exp(-10.0 * delta))
	# Down the sights the whole gun turns about the eye, so sights and rounds stay together.
	var wanted: Vector2 = Vector2.ZERO
	if aiming and not reloading:
		var step: float = clampf(stride / MovementModel.SPRINT_SPEED, 0.0, 1.0)
		wanted = sway_offset * 0.35 + _look_sway * 0.1
		wanted += Vector2(sin(_bob), absf(cos(_bob)) - 0.5) * step * 0.006
	elif not aiming:
		wanted = free_aim + sway_offset * 0.35
	aim_offset = aim_offset.lerp(wanted, 1.0 - exp(-14.0 * delta))
	var loose: float = 0.0 if aiming else 1.0
	var target: Vector3 = (
		base
		+ reload_pos
		+ Vector3(0.03, -0.06, 0.28) * obstruction
		+ Vector3(-0.025, -0.06, 0.03) * float(checking)
		+ Vector3(
			(sin(_bob) * sway + sway_offset.x + _look_sway.x) * loose,
			(absf(cos(_bob)) * sway + sway_offset.y + _look_sway.y) * loose,
			_kick * (1.0 if not aiming else 0.6)
		)
	)
	_hip = _hip.lerp(target, 1.0 - exp(-22.0 * delta))
	var target_rot: Vector3 = Vector3(
		_kick_pitch - (0.35 if sprinting else 0.0) - _reload_blend * 0.65 + _look_sway.y * 1.4,
		(0.32 if sprinting else 0.0) - _look_sway.x * 1.8,
		_kick_roll + _reload_blend * 0.55 - (0.22 if sprinting else 0.0) + _look_sway.x * 1.2
	)
	if aiming and not reloading:
		# Only a roll about the line of sight, which leaves the sights where they are.
		target_rot = Vector3(0.0, 0.0, _kick_roll)
	target_rot += Vector3(-0.35, 0.1, -0.45) * obstruction
	if checking:
		target_rot += Vector3(-0.1, 0.0, -0.3)
	_turn = _turn.lerp(target_rot, 1.0 - exp(-18.0 * delta))
	var swing := Basis.from_euler(Vector3(aim_offset.y, aim_offset.x, 0.0))
	position = swing * _hip
	basis = swing * Basis.from_euler(_turn)
	var rate: float = 18.0
	var spring: float = _kick_velocity + rate * _kick
	var decay: float = exp(-rate * delta)
	_kick = (_kick + spring * delta) * decay
	_kick_velocity = (_kick_velocity - rate * spring * delta) * decay
	_kick_pitch = lerpf(_kick_pitch, 0.0, 1.0 - exp(-14.0 * delta))
	_kick_roll = lerpf(_kick_roll, 0.0, 1.0 - exp(-14.0 * delta))
	_flash_left -= delta
	_flash.visible = _flash_left > 0.0


## Takes another gun in hand.
func carry(kind: Weapon.Kind) -> void:
	if kind == _kind or _rig == null:
		_kind = kind
		return
	_kind = kind
	_rig.queue_free()
	_hold_rifle()


func shoot() -> void:
	_kick = 0.065
	_kick_velocity = 0.0
	_kick_pitch = randf_range(0.055, 0.08)
	_kick_roll = randf_range(-0.03, 0.03)
	_flash_left = 0.045
	_flash.light_energy = randf_range(2.2, 3.6)
	_shot.pitch_scale = randf_range(0.93, 1.07)
	_shot.play()


## The soldiers' own arms and rifle, held as their skeleton holds them and hung so the sights
## lie where this node expects them.
func _hold_rifle() -> void:
	var rig: Node3D = SoldierModel.make_rig()
	_rig = rig
	add_child(rig)
	var gun: String = GunArt.model(_kind, 0)
	var player: AnimationPlayer = rig.find_children("*", "AnimationPlayer", true, false)[0]
	var bones: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0]
	player.play("hold_" + gun)
	player.seek(0.0, true)
	var weapon: int = bones.find_bone("weapon")
	var rest: Transform3D = bones.get_bone_global_rest(weapon)
	var held: Transform3D = bones.get_bone_global_pose(weapon) * rest.affine_inverse()
	var meshes: Array[MeshInstance3D] = [
		SoldierModel.put(bones, "fp_us", SoldierModel.cloth(0)),
		SoldierModel.put(bones, "hands", SoldierModel.skin(0)),
	]
	var shaped: bool = GunShapes.PARTS.has(_kind)
	if not shaped or GunShapes.builds_on_rifle(_kind):
		for part: String in GunArt.meshes(gun, false):
			meshes.append(SoldierModel.put(bones, part, SoldierModel.steel()))
	GunShapes.make(bones, _kind, SoldierModel.steel())
	for mesh: MeshInstance3D in meshes:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.lod_bias = 128.0
		mesh.extra_cull_margin = 2.0
	_arms = [meshes[0], meshes[1]]
	var from_grip := Transform3D(Basis.IDENTITY, -rest.origin)
	var sight: Vector3 = GunShapes.SIGHTS.get(_kind, GunArt.SIGHTS[gun]) - GunArt.SIGHTS["M16A2"]
	var grip: Vector3 = GRIP - sight
	rig.transform = Transform3D(Basis.IDENTITY, grip) * from_grip * held.affine_inverse()
	var to_view: Transform3D = global_transform.affine_inverse() * bones.global_transform
	for side: String in SHOULDERS:
		var shoulder: Vector3 = to_view.affine_inverse() * (SHOULDERS[side] - HIP)
		_bring_arm(bones, side, shoulder, to_view.basis.inverse() * Vector3(0, -1, 0))


## Moves a shoulder and bends the elbow `down` so that the hand stays on the rifle.
func _bring_arm(bones: Skeleton3D, side: String, shoulder: Vector3, down: Vector3) -> void:
	var upper: int = bones.find_bone("upperarm_" + side)
	var lower: int = bones.find_bone("lowerarm_" + side)
	var hand: int = bones.find_bone("hand_" + side)
	var arm: Transform3D = bones.get_bone_global_pose(upper)
	var forearm: Transform3D = bones.get_bone_global_pose(lower)
	var wrist: Transform3D = bones.get_bone_global_pose(hand)
	var long: float = arm.origin.distance_to(forearm.origin)
	var short: float = forearm.origin.distance_to(wrist.origin)
	var to_hand: Vector3 = wrist.origin - shoulder
	var reach: float = clampf(to_hand.length(), absf(long - short) + 0.01, long + short - 0.005)
	var along: Vector3 = to_hand.normalized()
	# A hand out of reach draws the shoulder after it.
	shoulder = wrist.origin - along * reach
	var near: float = (long * long - short * short + reach * reach) / (2.0 * reach)
	var out: Vector3 = (down - along * down.dot(along)).normalized()
	var elbow: Vector3 = shoulder + along * near + out * sqrt(maxf(long * long - near * near, 0.0))
	var swing := Basis(
		Quaternion((forearm.origin - arm.origin).normalized(), (elbow - shoulder) / long)
	)
	bones.set_bone_global_pose(upper, Transform3D(swing * arm.basis, shoulder))
	var bend := Basis(
		Quaternion(
			(wrist.origin - forearm.origin).normalized(), (wrist.origin - elbow).normalized()
		)
	)
	bones.set_bone_global_pose(lower, Transform3D(bend * forearm.basis, elbow))
	bones.set_bone_global_pose(hand, wrist)


func _box(part: String, size: Vector3, at: Vector3) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.13, 0.14, 0.15)
	material.roughness = 0.55
	material.metallic = 0.4
	mesh.material = material
	var node: MeshInstance3D = MeshInstance3D.new()
	node.name = part
	node.mesh = mesh
	node.position = at
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)


func add_look_sway(delta_yaw: float, delta_pitch: float) -> void:
	_look_sway.x = clampf(_look_sway.x - delta_yaw * 0.04, -0.008, 0.008)
	_look_sway.y = clampf(_look_sway.y + delta_pitch * 0.04, -0.008, 0.008)


func play_reload() -> void:
	_reload_sound.pitch_scale = 1.0
	_reload_sound.play()


func play_clack() -> void:
	_reload_sound.pitch_scale = randf_range(1.1, 1.3)
	_reload_sound.play()


## A crisp mechanical bolt/magazine click for reloads.
static func make_reload_click() -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * 0.12)
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 29
	for i: int in count:
		var time: float = float(i) / SAMPLE_RATE
		var click: float = rng.randf_range(-1.0, 1.0) * exp(-time * 65.0)
		var ping: float = sin(TAU * 620.0 * time) * exp(-time * 42.0)
		data.encode_s16(i * 2, int(clampf(click * 0.6 + ping * 0.4, -1.0, 1.0) * 28000.0))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.data = data
	return wav


## A noise crack over a low thump, both fading fast.
static func make_shot() -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * 0.3)
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1
	var smooth: float = 0.0
	for i: int in count:
		var time: float = float(i) / SAMPLE_RATE
		smooth = lerpf(smooth, rng.randf_range(-1.0, 1.0), 0.5)
		var crack: float = smooth * exp(-time * 28.0)
		var thump: float = sin(TAU * 85.0 * time) * exp(-time * 16.0)
		data.encode_s16(i * 2, int(clampf(crack + thump * 0.6, -1.0, 1.0) * 32000.0))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.data = data
	return wav
