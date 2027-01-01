class_name Loadout
extends RefCounted
## Who carries what. A section of eight: one machine gun, one marksman, one SMG, one launcher
## and four rifles.

const SECTION: Array[Weapon.Kind] = [
	Weapon.Kind.LMG,
	Weapon.Kind.RIFLE,
	Weapon.Kind.RIFLE,
	Weapon.Kind.SMG,
	Weapon.Kind.RIFLE,
	Weapon.Kind.DMR,
	Weapon.Kind.RIFLE,
	Weapon.Kind.LAUNCHER,
]
## Launchers are only worth a rocket between these ranges.
const LAUNCH_NEAR: float = 18.0
const LAUNCH_FAR: float = 140.0


## Hands a soldier their role's weapon, once. A carried weapon keeps its state.
static func issue(weapon: Weapon, place: int, serial: int = place) -> void:
	weapon.serial = serial
	if weapon.holstered != null:
		weapon.holstered.serial = serial
	if weapon.issued:
		return
	var spares: int = weapon.spares
	var role: Weapon.Kind = SECTION[posmod(place, SECTION.size())]
	var launcher: bool = role == Weapon.Kind.LAUNCHER
	weapon.issue(Weapon.Kind.RIFLE if launcher else role, true)
	weapon.spares = mini(spares, weapon.max_spares)
	if launcher:
		weapon.holstered = Weapon.make(Weapon.Kind.LAUNCHER, true)
		weapon.holstered.serial = serial
		weapon.holstered.spares = weapon.holstered.max_spares


## The player's starting kit: a primary with a pistol behind it.
static func arm(primary: Weapon.Kind, spares: int) -> Weapon:
	var weapon: Weapon = Weapon.make(primary)
	weapon.spares = spares if spares < 0 else mini(spares, weapon.max_spares)
	fit_sidearm(weapon)
	return weapon


static func fit_sidearm(weapon: Weapon) -> void:
	if weapon.holstered != null:
		return
	weapon.holstered = Weapon.make(Weapon.Kind.PISTOL)
	weapon.holstered.spares = -1 if weapon.spares < 0 else weapon.holstered.max_spares


## Swaps to the weapon carried behind this one. Returns the one now in hand.
static func swap(held: Weapon) -> Weapon:
	var other: Weapon = held.holstered
	if other == null:
		return held
	held.holstered = null
	held.reload_left = 0.0
	other.holstered = held
	return other
