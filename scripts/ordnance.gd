class_name Ordnance
extends RefCounted
## Stage 3: Indirect fire and fragmentation physics.
## Models cylindrical shell casings with the Gurney velocity equation, exponential aerodynamic
## drag on jagged splinters, waist-band spray geometry from impact angle, posture-based exposed
## area, and acoustic warning (subsonic mortar vs supersonic howitzer).

enum Kind { MORTAR_81, HOWITZER_105 }
enum Posture { STANDING, PRONE, TRENCH }

const SPEED_OF_SOUND: float = 343.0
## Gurney constant for Comp B / TNT-filled steel casings, in m/s.
const GURNEY_CONSTANT: float = 2400.0
## Exposed cross-sectional area facing a low-angle fragment burst, in m^2.
const EXPOSED_AREA: Array[float] = [0.70, 0.15, 0.02]
## Munition masses from US Army TM 43-0001-28 (Artillery Ammunition):
## - 81mm HE (M821): complete round ~4.06 kg, Comp B filler ~0.95 kg.
## - 105mm HE (M1): complete round ~14.5-15.0 kg, Comp B filler ~2.3 kg. (M107 is 155mm.)
## NOTE: TM 43-0001-28 does not publish fixed fragment counts or drag decay constants.
## FRAG_COUNT, FRAG_MASS, and FRAG_DRAG below are engineering approximations from
## k_d = rho * Cd * A / (2 * m) with rho = 1.225 kg/m^3 and estimated Cd ~ 1.3 (jagged steel).
## Gurney equation velocity is from Gurney (1943).
const FRAG_MASS: Array[float] = [0.004, 0.012]
const FRAG_DRAG: Array[float] = [0.014, 0.009]
const CASE_MASS: Array[float] = [2.2, 10.5]
const CHARGE_MASS: Array[float] = [0.95, 2.3]
const FRAG_COUNT: Array[int] = [600, 1400]
## Aerodynamic drag factor for Ballistics.advance() on whole shells (1/m, approximation).
const SHELL_DRAG: Array[float] = [0.00045, 0.00025]
const SAMPLE_RATE: int = 22050
## Typical terminal impact speeds, in m/s (mortar subsonic, howitzer supersonic).
const TERMINAL_SPEED: Array[float] = [210.0, 480.0]
## Typical impact angle from horizontal, in radians (steep mortar, shallow howitzer).
const IMPACT_ANGLE: Array[float] = [deg_to_rad(72.0), deg_to_rad(28.0)]
## Minimum kinetic energy (J) to inflict a minor graze, disabling wound, or lethal hit.
const GRAZE_ENERGY: float = 40.0
const WOUND_ENERGY: float = 120.0
const LETHAL_ENERGY: float = 320.0
## Burst origin raised above ground crater so fragments clear micro-terrain.
const BURST_HEIGHT: float = 0.3


## Exact Gurney velocity for a cylindrical casing: v = C / sqrt(M/C_e + 0.5).
static func gurney_velocity(kind: Kind) -> float:
	var ratio: float = CASE_MASS[kind] / CHARGE_MASS[kind]
	return GURNEY_CONSTANT / sqrt(ratio + 0.5)


## Fragment speed at distance `r` metres, decaying exponentially due to high drag (Cd ~ 1.2-1.5).
static func fragment_speed(kind: Kind, distance: float) -> float:
	return gurney_velocity(kind) * exp(-FRAG_DRAG[kind] * maxf(distance, 0.0))


## Fragment kinetic energy in joules at distance `r`: E(r) = 0.5 * m_f * v0^2 * exp(-2 * k_d * r).
static func fragment_energy(kind: Kind, distance: float) -> float:
	var v: float = fragment_speed(kind, distance)
	return 0.5 * FRAG_MASS[kind] * v * v


## Acoustic warning time in seconds derived from the shell's own speed vs speed of sound.
static func warning_for_speed(shell_speed: float, distance_left: float) -> float:
	if shell_speed <= 0.0 or shell_speed >= SPEED_OF_SOUND:
		return 0.0
	return maxf((distance_left / shell_speed) - (distance_left / SPEED_OF_SOUND), 0.0)


## Backwards-compatible convenience helper using a typical terminal speed.
static func warning_seconds(kind: Kind, flight_distance: float) -> float:
	return warning_for_speed(TERMINAL_SPEED[kind], flight_distance)


## Waist-band directional weight for a fragment ejected near-perpendicular to the shell axis.
## Steep mortar (~72 deg) sprays a compact ring around the ground; shallow howitzer (~28 deg)
## throws wide lateral butterfly wings and buries nose fragments into dirt.
static func spray_factor(kind: Kind, burst_to_target: Vector3, impact_dir: Vector3) -> float:
	var dir: Vector3 = burst_to_target.normalized()
	var axis: Vector3 = impact_dir.normalized()
	var cos_theta: float = dir.dot(axis)
	# Concentrates fragments around cos_theta = 0 (perpendicular waist band).
	var band: float = exp(-4.5 * cos_theta * cos_theta)
	var elevation_factor: float = 1.0 if burst_to_target.y >= -0.15 else 0.1
	var angle_spread: float = 1.0 + 0.6 * cos(IMPACT_ANGLE[kind])
	return band * elevation_factor * angle_spread


## Expected number of fragment hits on a target at `offset` from the raised burst point.
static func expected_hits(
	kind: Kind, offset: Vector3, posture: Posture, impact_dir: Vector3 = Vector3.DOWN
) -> float:
	var distance: float = maxf(offset.length(), 0.5)
	var area: float = EXPOSED_AREA[posture]
	var shell_area: float = maxf(2.0 * PI * distance * distance, 1.0)
	var directional: float = spray_factor(kind, offset, impact_dir)
	return float(FRAG_COUNT[kind]) * (area / shell_area) * directional


## Evaluates a single burst against one target. Returns a dict with:
## { hits, energy, damage, suppression_energy, warning }
static func evaluate_hit(
	kind: Kind,
	burst_pos: Vector3,
	target_pos: Vector3,
	posture: Posture,
	has_line_of_sight: bool,
	flight_distance: float = 1500.0,
	azimuth_rad: float = 0.0,
	impact_speed: float = -1.0
) -> Dictionary:
	var origin: Vector3 = burst_pos + Vector3.UP * BURST_HEIGHT
	var offset: Vector3 = target_pos - origin
	var distance: float = maxf(offset.length(), 0.5)
	var energy: float = fragment_energy(kind, distance)
	var used_speed: float = impact_speed if impact_speed > 0.0 else TERMINAL_SPEED[kind]
	var warning: float = warning_for_speed(used_speed, flight_distance)
	if not has_line_of_sight or energy < GRAZE_ENERGY:
		return {
			"hits": 0.0,
			"energy": energy,
			"damage": 0.0,
			"suppression_energy": maxf(energy * 0.25, 0.0),
			"warning": warning,
		}
	var impact_angle: float = IMPACT_ANGLE[kind]
	var horiz: float = cos(impact_angle)
	var impact_dir: Vector3 = (
		Vector3(horiz * cos(azimuth_rad), -sin(impact_angle), horiz * sin(azimuth_rad)).normalized()
	)
	var hits: float = expected_hits(kind, offset, posture, impact_dir)
	var damage: float = 0.0
	if energy >= LETHAL_ENERGY:
		damage = 100.0
	elif energy >= WOUND_ENERGY:
		damage = lerpf(38.0, 75.0, inverse_lerp(WOUND_ENERGY, LETHAL_ENERGY, energy))
	else:
		damage = lerpf(8.0, 28.0, inverse_lerp(GRAZE_ENERGY, WOUND_ENERGY, energy))
	return {
		"hits": hits,
		"energy": energy,
		"damage": damage,
		"suppression_energy": energy,
		"warning": warning,
	}


## Solves a high-angle ballistic launch velocity from `from` to `to` for a target flight time.
static func solve_arc_velocity(
	from: Vector3, to: Vector3, flight_time: float, drag: float
) -> Vector3:
	var t: float = maxf(flight_time, 1.0)
	var diff: Vector3 = to - from
	var vx: float = diff.x / t
	var vz: float = diff.z / t
	var vy: float = (diff.y + 0.5 * Ballistics.GRAVITY * t * t) / t
	# Compensate roughly for aerodynamic drag so the full arc lands near `to`.
	var vel: Vector3 = Vector3(vx, vy, vz)
	var speed: float = vel.length()
	var drag_boost: float = 1.0 + clampf(drag * speed * t * 0.55, 0.0, 0.45)
	return Vector3(vx * drag_boost, vy * (1.0 + (drag_boost - 1.0) * 0.45), vz * drag_boost)


## Synthesizes a deep mortar tube launch thump.
static func make_launch_sound() -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * 0.35)
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	for i: int in count:
		var time: float = float(i) / SAMPLE_RATE
		var thump: float = sin(TAU * lerpf(110.0, 42.0, time / 0.35) * time) * exp(-time * 12.0)
		data.encode_s16(i * 2, int(clampf(thump, -1.0, 1.0) * 30000.0))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.data = data
	return wav


## Synthesizes a descending incoming shell whistle.
static func make_whistle_sound() -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * 1.4)
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var phase: float = 0.0
	for i: int in count:
		var time: float = float(i) / SAMPLE_RATE
		var frac: float = time / 1.4
		var freq: float = lerpf(1100.0, 380.0, frac)
		phase += TAU * freq / SAMPLE_RATE
		var env: float = sin(frac * PI)
		var hiss: float = rng.randf_range(-0.15, 0.15)
		var sample: float = (sin(phase) * 0.5 + hiss) * env
		data.encode_s16(i * 2, int(clampf(sample, -1.0, 1.0) * 24000.0))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.data = data
	return wav


## Synthesizes a sharp shell burst over low rumble.
static func make_burst_sound() -> AudioStreamWAV:
	var count: int = int(SAMPLE_RATE * 0.9)
	var data: PackedByteArray = PackedByteArray()
	data.resize(count * 2)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 13
	var smooth: float = 0.0
	for i: int in count:
		var time: float = float(i) / SAMPLE_RATE
		smooth = lerpf(smooth, rng.randf_range(-1.0, 1.0), 0.35)
		var blast: float = smooth * exp(-time * 6.5)
		var rumble: float = sin(TAU * 52.0 * time) * exp(-time * 4.5)
		var sample: float = clampf(blast * 0.8 + rumble * 0.65, -1.0, 1.0)
		data.encode_s16(i * 2, int(sample * 32000.0))
	var wav: AudioStreamWAV = AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.data = data
	return wav


## Spawns a one-shot 3D sound at `at` that frees itself when done playing.
static func play_sound_at(parent: Node, stream: AudioStreamWAV, at: Vector3, unit: float) -> void:
	var p: AudioStreamPlayer3D = AudioStreamPlayer3D.new()
	p.stream = stream
	p.unit_size = unit
	p.position = at
	parent.add_child(p)
	p.finished.connect(p.queue_free)
	p.play()


## Creates a brief glowing burst flash mesh at `at`.
static func make_flash_mesh(at: Vector3) -> MeshInstance3D:
	var flash: MeshInstance3D = MeshInstance3D.new()
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 1.6
	sphere.height = 3.2
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.55, 0.15, 0.85)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.45, 0.1)
	sphere.material = mat
	flash.mesh = sphere
	flash.position = at + Vector3.UP * 0.6
	return flash


## Creates a vertical glowing beacon mesh for an objective marker.
static func make_beacon_mesh(at: Vector3, tint: Color) -> MeshInstance3D:
	var marker: MeshInstance3D = MeshInstance3D.new()
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3(0.6, 5.5, 0.6)
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.albedo_color = tint
	mat.emission_enabled = true
	mat.emission = tint
	box.material = mat
	marker.mesh = box
	marker.position = at + Vector3.UP * 2.75
	return marker
