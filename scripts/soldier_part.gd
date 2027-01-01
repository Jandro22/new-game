class_name SoldierPart
extends RigidBody3D
## One hit volume of a soldier, with whatever plate covers it. Frozen while the soldier lives.

enum Armor { NONE, HELMET, PLATES }

const HELMET_MM: float = 5.0
const PLATE_MM: float = 9.0
## Each hit leaves a plate with this much of its protection.
const PLATE_WEAR: float = 0.75
const BLUNT_DAMAGE: float = 10.0
const BASE_DAMAGE: float = 40.0

var size: Vector3
var damage_scale: float = 1.0
var armor: Armor = Armor.NONE
var armor_mm: float = 0.0


## What a bullet does to this part: armor first, then the body behind it.
class Wound:
	extends RefCounted
	var outcome: Penetration.Outcome = Penetration.Outcome.PENETRATED
	var velocity: Vector3
	var damage: float = 0.0
	var armored: bool = false


func setup(part_size: Vector3, scale_of_damage: float) -> void:
	size = part_size
	damage_scale = scale_of_damage


func wear(kind: Armor) -> void:
	armor = kind
	armor_mm = HELMET_MM if kind == Armor.HELMET else PLATE_MM


## `at` and `normal` are in world space; `thickness` is the metres of body along the path.
func take_bullet(velocity: Vector3, at: Vector3, normal: Vector3, thickness: float) -> Wound:
	var wound: Wound = Wound.new()
	wound.velocity = velocity
	if _covered(to_local(at), global_basis.inverse() * normal):
		wound.armored = true
		var plate: Penetration.Result = Penetration.resolve(velocity, normal, armor_mm, true)
		if plate.outcome != Penetration.Outcome.RICOCHET:
			armor_mm *= PLATE_WEAR
		wound.outcome = plate.outcome
		wound.velocity = plate.velocity
		if plate.outcome == Penetration.Outcome.RICOCHET:
			return wound
		wound.damage = BLUNT_DAMAGE
		if plate.outcome == Penetration.Outcome.STOPPED:
			return wound
	var energy: float = (wound.velocity / Penetration.REFERENCE_SPEED).length_squared()
	wound.damage = maxf(wound.damage, BASE_DAMAGE * damage_scale * energy)
	var flesh: float = thickness * 1000.0 * Penetration.MATERIALS[&"flesh"]
	var through: Penetration.Result = Penetration.resolve(wound.velocity, normal, flesh, false)
	wound.outcome = through.outcome
	wound.velocity = through.velocity
	return wound


## A splinter of `energy` joules arriving from `toward` (world). Returns the damage it does.
func take_fragment(energy: float, toward: Vector3) -> float:
	if _covered(Vector3(0.0, 0.01, 0.0), global_basis.inverse() * toward):
		# Helmets and plates stop all but the fastest splinters from close in.
		if energy < 700.0:
			armor_mm *= 0.97
			return 0.0
		energy -= 700.0
	var severity: float = clampf(energy / Ordnance.LETHAL_ENERGY, 0.1, 1.2)
	return 34.0 * severity * damage_scale


## Plates cover the front and back of the chest; a helmet covers the upper half of the head.
func _covered(point: Vector3, normal: Vector3) -> bool:
	match armor:
		Armor.PLATES:
			return absf(normal.z) > 0.7
		Armor.HELMET:
			return point.y > 0.0
		_:
			return false
