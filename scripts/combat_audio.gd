class_name CombatAudio
extends Node3D
## Reports and cracks use independent arrival times. Limit simultaneous voices in large fights.

const CALLOUTS: Array[AudioStream] = [
	preload("res://audio/callouts/contact.wav"),
	preload("res://audio/callouts/pinned.wav"),
	preload("res://audio/callouts/fallback.wav"),
	preload("res://audio/callouts/grenade.wav"),
]
const MAX_VOICES: int = 24
const MAX_PENDING: int = 96

var listener: Player
var _report: AudioStreamWAV
var _crack: AudioStreamWAV
var _step: AudioStreamWAV
var _arrival: Array[Dictionary] = []
var _voices: int = 0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_report = WeaponView.make_shot()
	_crack = _noise(0.07, 76)
	_step = _noise(0.13, 24)


func report(at: Vector3) -> void:
	schedule(_report, at, 175.0, -5.0)


func crack(at: Vector3) -> void:
	schedule(_crack, at, 25.0, -6.0)


func footstep(at: Vector3, sprinting: bool, low: bool) -> void:
	schedule(_step, at, 17.0, -14.0 if sprinting else (-24.0 if low else -19.0))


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
		_voices += 1
		voice.finished.connect(_release.bind(voice))
		voice.play()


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
