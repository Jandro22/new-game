class_name PoseBook
extends RefCounted
## Where the hit boxes belong in each of the soldier's movements, read from the same clips the
## model plays. Plain arithmetic on the animation tracks, so it is repeatable and needs no picture.
## Transforms are in the model's space, which faces -Z.

## Poses kept for each second of a clip.
const RATE: float = 12.0
## The joint the torso bends about when flinching or aiming up and down.
const WAIST_BONE: String = "spine_01"
## For each Soldier part in order: the bones it runs from and to. "…L" parts sit on the soldier's
## -X, which is the model's right.
const SEGMENTS: Dictionary[String, Array] = {
	"UpperArmL": ["upperarm_r", "lowerarm_r"],
	"UpperArmR": ["upperarm_l", "lowerarm_l"],
	"ForearmL": ["lowerarm_r", "hand_r"],
	"ForearmR": ["lowerarm_l", "hand_l"],
	"ThighL": ["thigh_r", "calf_r"],
	"ThighR": ["thigh_l", "calf_l"],
	"ShinL": ["calf_r", "foot_r"],
	"ShinR": ["calf_l", "foot_l"],
}
const UPPER: Array[String] = ["Head", "Chest", "UpperArmL", "UpperArmR", "ForearmL", "ForearmR"]

static var _names: PackedStringArray
static var _parents: PackedInt32Array
static var _rests: Array[Transform3D] = []
static var _clips: Dictionary[String, Animation] = {}
## clip name -> per frame, a dictionary of part name -> Transform3D, plus "waist".
static var _frames: Dictionary[String, Array] = {}


## Which kept pose stands for a moment of a clip.
static func frame(clip: String, time: float) -> int:
	var frames: Array = _of(clip)
	var index: int = int(time * RATE)
	if _clips[clip].loop_mode == Animation.LOOP_NONE:
		return mini(index, frames.size() - 1)
	return index % frames.size()


static func parts(clip: String, index: int) -> Dictionary:
	return _of(clip)[index]


static func _of(clip: String) -> Array:
	if not _frames.has(clip):
		if _rests.is_empty():
			_read_rig()
		var motion: Animation = _clips[clip]
		var frames: Array = []
		for i: int in maxi(ceili(motion.length * RATE), 1):
			frames.append(_boxes(motion, i / RATE))
		_frames[clip] = frames
	return _frames[clip]


static func _read_rig() -> void:
	var rig: Node3D = SoldierModel.make_rig()
	var bones: Skeleton3D = rig.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = rig.find_children("*", "AnimationPlayer", true, false)[0]
	for i: int in bones.get_bone_count():
		_names.append(bones.get_bone_name(i))
		_parents.append(bones.get_bone_parent(i))
		_rests.append(bones.get_bone_rest(i))
	for clip: String in player.get_animation_list():
		_clips[clip] = player.get_animation(clip)
	rig.free()


## Every bone's place in the skeleton at a moment of a clip.
static func _skeleton(motion: Animation, time: float) -> Dictionary:
	var places: Array[Vector3] = []
	var turns: Array[Quaternion] = []
	for rest: Transform3D in _rests:
		places.append(rest.origin)
		turns.append(rest.basis.get_rotation_quaternion())
	for track: int in motion.get_track_count():
		var bone: int = _names.find(motion.track_get_path(track).get_concatenated_subnames())
		if bone < 0:
			continue
		match motion.track_get_type(track):
			Animation.TYPE_POSITION_3D:
				places[bone] = motion.position_track_interpolate(track, time)
			Animation.TYPE_ROTATION_3D:
				turns[bone] = motion.rotation_track_interpolate(track, time)
	var out: Dictionary = {}
	var globals: Dictionary = {}
	for i: int in _names.size():
		out[_names[i]] = _global(i, places, turns, globals).origin
	return out


static func _global(
	bone: int, places: Array[Vector3], turns: Array[Quaternion], done: Dictionary
) -> Transform3D:
	if not done.has(bone):
		var local := Transform3D(Basis(turns[bone]), places[bone])
		var parent: int = _parents[bone]
		done[bone] = local if parent < 0 else _global(parent, places, turns, done) * local
	return done[bone]


static func _boxes(motion: Animation, time: float) -> Dictionary:
	var at: Dictionary = _skeleton(motion, time)
	var across: Vector3 = at["upperarm_r"] - at["upperarm_l"]
	var out: Dictionary = {"waist": at[WAIST_BONE]}
	for part: String in SEGMENTS:
		var from: Vector3 = at[SEGMENTS[part][0]]
		var to: Vector3 = at[SEGMENTS[part][1]]
		out[part] = _along((from + to) * 0.5, from - to, across)
	var neck: Vector3 = at["neck_01"]
	var head: Vector3 = at["head"]
	out["Head"] = _along(head + (head - neck).normalized() * 0.11, head - neck, across)
	out["Chest"] = _along(
		((at["spine_02"] as Vector3) + neck) * 0.5, neck - (at["spine_01"] as Vector3), across
	)
	var pelvis: Vector3 = at["pelvis"]
	var spine: Vector3 = (at["spine_01"] as Vector3) - pelvis
	out["Hips"] = _along(pelvis + spine.normalized() * 0.07, spine, at["thigh_r"] - at["thigh_l"])
	return out


## A box centred at `middle`, long way `up`, width as near `across` as it can be.
static func _along(middle: Vector3, up: Vector3, across: Vector3) -> Transform3D:
	var y: Vector3 = up.normalized()
	var x: Vector3 = (across - y * across.dot(y)).normalized()
	return Transform3D(Basis(x, y, x.cross(y)), middle)
