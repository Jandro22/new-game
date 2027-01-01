class_name CombatAudio
extends Node3D
## Reports and cracks use independent arrival times. Limit simultaneous voices in large fights.

const SHOUT: String = "res://audio/callouts/%d_%s.wav"
## Callout cues, by number. Cue 0 is a contact report and takes a compass bearing.
const CUES: Array[String] = [
	"contact", "pinned", "fallback", "grenade", "man_down", "reloading", "no_ammo"
]
const INDOOR: StringName = &"Indoor"
## Battles farther off than this are only a murmur, laid this far out toward them.
const BED_DISTANCE: float = 140.0
const MAX_VOICES: int = 24
const MAX_PENDING: int = 96

var listener: Player
## Offsets in metres to the fighting going on elsewhere.
var distant_fights: PackedVector3Array = []
var _report: AudioStreamWAV
var _crack: AudioStreamWAV
var _step: AudioStreamWAV
var _gear: AudioStreamWAV
var _arrival: Array[Dictionary] = []
var _bed_wait: float = 4.0
var _voices: int = 0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_report = WeaponView.make_shot()
	_crack = _noise(0.07, 76)
	_step = _noise(0.13, 24)
	_gear = _noise(0.16, 42)
	_add_indoor_bus()


static func shout(cue: int, side: int, from: Vector3, toward: Vector3) -> AudioStream:
	var name: String = CUES[cue]
	if cue == 0:
		name = "contact_%d" % bearing(from, toward)
	return load(SHOUT % [clampi(side, 0, 1), name]) as AudioStream


## 0 for north (-Z), counting clockwise in eighths.
static func bearing(from: Vector3, toward: Vector3) -> int:
	var angle: float = atan2(toward.x - from.x, from.z - toward.z)
	return posmod(roundi(angle / (PI / 4.0)), 8)


func report(at: Vector3) -> void:
	schedule(_report, at, 175.0, -5.0)


func crack(at: Vector3) -> void:
	schedule(_crack, at, 25.0, -6.0)


func footstep(at: Vector3, sprinting: bool, low: bool) -> void:
	schedule(_step, at, 17.0, -14.0 if sprinting else (-24.0 if low else -19.0))


func landing(at: Vector3, impact: float) -> void:
	schedule(_step, at, 17.0, lerpf(-20.0, -11.0, impact))
	schedule(_gear, at + Vector3.UP, 12.0, lerpf(-25.0, -17.0, impact))


func burst(at: Vector3) -> void:
	if not is_instance_valid(listener):
		return
	var far: bool = listener.eye_position().distance_to(at) > 70.0
	schedule(Ordnance.make_burst_sound(far), at, 600.0, 6.0 if far else 0.0)


func schedule(stream: AudioStream, at: Vector3, radius: float, volume: float) -> void:
	if stream == null or not is_instance_valid(listener) or _arrival.size() >= MAX_PENDING:
		return
	var distance: float = listener.eye_position().distance_to(at)
	if distance <= radius:
		(
			_arrival
			. append(
				{
					"sound": stream,
					"at": at,
					"radius": radius,
					"volume": volume,
					"left": distance / Ordnance.SPEED_OF_SOUND,
				}
			)
		)


func _process(delta: float) -> void:
	_rumble(delta)
	for index: int in range(_arrival.size() - 1, -1, -1):
		var item: Dictionary = _arrival[index]
		item.left -= delta
		if item.left > 0.0:
			continue
		_arrival.remove_at(index)
		if _voices >= MAX_VOICES:
			continue
		var voice := AudioStreamPlayer3D.new()
		voice.stream = item.sound
		voice.max_distance = item.radius
		voice.unit_size = 6.0
		voice.volume_db = item.volume
		add_child(voice)
		voice.global_position = item.at
		_shape(voice, item.at)
		_voices += 1
		voice.finished.connect(_release.bind(voice))
		voice.play()


## Walls between muffle a sound; a roof over the listener makes it ring.
func _shape(voice: AudioStreamPlayer3D, at: Vector3) -> void:
	if not is_instance_valid(listener) or not listener.is_inside_tree():
		return
	var space: PhysicsDirectSpaceState3D = listener.get_world_3d().direct_space_state
	var ear: Vector3 = listener.eye_position()
	var skip: Array[RID] = [listener.get_rid()]
	var roof := PhysicsRayQueryParameters3D.create(ear, ear + Vector3.UP * 12.0, 1, skip)
	if not space.intersect_ray(roof).is_empty():
		voice.bus = INDOOR
	var line := PhysicsRayQueryParameters3D.create(ear, at + Vector3.UP * 0.3, 1, skip)
	if not space.intersect_ray(line).is_empty():
		voice.volume_db -= 9.0
		voice.attenuation_filter_cutoff_hz = 900.0
		voice.attenuation_filter_db = -30.0


## Now and then a low thud or a burst carries over from a fight far away.
func _rumble(delta: float) -> void:
	_bed_wait -= delta
	if _bed_wait > 0.0 or distant_fights.is_empty() or not is_instance_valid(listener):
		return
	var offset: Vector3 = distant_fights[randi() % distant_fights.size()]
	var range_to: float = maxf(offset.length(), BED_DISTANCE)
	_bed_wait = randf_range(0.4, 3.0) * clampf(range_to / 3000.0, 1.0, 5.0)
	var voice := AudioStreamPlayer3D.new()
	var heavy: bool = randf() < 0.25
	voice.stream = Ordnance.make_burst_sound(true) if heavy else _report
	voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED
	voice.attenuation_filter_cutoff_hz = 600.0
	voice.attenuation_filter_db = -40.0
	voice.volume_db = -14.0 - clampf(range_to / 1500.0, 0.0, 14.0)
	voice.pitch_scale = randf_range(0.75, 0.95)
	add_child(voice)
	voice.global_position = listener.eye_position() + offset.normalized() * 40.0
	voice.finished.connect(voice.queue_free)
	voice.play()


static func _add_indoor_bus() -> void:
	if AudioServer.get_bus_index(INDOOR) >= 0:
		return
	AudioServer.add_bus()
	var bus: int = AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus, INDOOR)
	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.65
	reverb.damping = 0.35
	reverb.wet = 0.28
	reverb.dry = 0.85
	AudioServer.add_bus_effect(bus, reverb)


func _release(voice: AudioStreamPlayer3D) -> void:
	_voices -= 1
	voice.queue_free()


static func _noise(duration: float, decay: float) -> AudioStreamWAV:
	const RATE: int = 22050
	var rng := RandomNumberGenerator.new()
	rng.seed = 539
	var frames := PackedByteArray()
	frames.resize(int(duration * RATE) * 2)
	var filtered: float = 0.0
	for frame: int in frames.size() / 2:
		var time: float = float(frame) / RATE
		filtered = lerpf(filtered, rng.randf_range(-1.0, 1.0), 0.75 if decay > 50 else 0.22)
		frames.encode_s16(frame * 2, int(filtered * exp(-decay * time) * 29000.0))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = RATE
	sound.data = frames
	return sound
