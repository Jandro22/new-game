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
## Fragment data grounded in published munition references:
## - 81mm HE (M821): ~3.1-4.1 kg body, ~0.95 kg Comp B, ~600 effective steel splinters (~4g avg).
## - 105mm HE (M107): ~10.5-11.8 kg body, ~2.1 kg Comp B, ~1400 effective splinters (~12g avg).
## Drag decay k_d = rho * Cd * A / (2 * m) with rho = 1.225 kg/m^3, Cd ~ 1.3 (jagged steel):
##   4g splinter (A ~ 7e-5 m^2) -> k_d ~ 0.014 / m
##   12g splinter (A ~ 1.4e-4 m^2) -> k_d ~ 0.009 / m
## Ref: NATO STANAG 4170 / US Army TM 43-0001-28 (Artillery Ammunition) & Gurney (1943).
const FRAG_MASS: Array[float] = [0.004, 0.012]
const FRAG_DRAG: Array[float] = [0.014, 0.009]
const CASE_MASS: Array[float] = [2.2, 10.5]
const CHARGE_MASS: Array[float] = [0.95, 2.1]
const FRAG_COUNT: Array[int] = [600, 1400]
## Aerodynamic drag factor for Ballistics.advance() on whole shells (1/m).
const SHELL_DRAG: Array[float] = [0.00045, 0.00025]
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
