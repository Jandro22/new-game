class_name InfantryCondition
extends RefCounted
## Wounds persist until replacement. A field dressing stops bleeding without restoring health.

var stamina: float = 1.0
var legs: float = 0.0
var arms: float = 0.0
var bleeding: float = 0.0
var dressings: int = 2
var grenades: int = 2
var smokes: int = 1
var treating: bool = false
var winded: bool = false
var last_wound: String = ""
var _treatment: float = 0.0


func wound(height_fraction: float, damage: float) -> float:
	var scaled: float = damage
	if height_fraction >= 0.84:
		last_wound = "Head"
		scaled *= 2.5
	elif height_fraction >= 0.52:
		last_wound = "Upper body"
		arms = minf(arms + damage / 85.0, 1.0)
	elif height_fraction >= 0.42:
		last_wound = "Abdomen"
	else:
		last_wound = "Legs"
		legs = minf(legs + damage / 65.0, 1.0)
		scaled *= 0.68
	bleeding = minf(bleeding + scaled * 0.025, 3.0)
	_treatment = 0.0
	return scaled


## Records which limbs a hit has spoiled, without touching bleeding or damage.
func injure(part_name: String, damage: float) -> void:
	if part_name.begins_with("Thigh") or part_name.begins_with("Shin"):
		legs = minf(legs + damage / 65.0, 1.0)
	elif part_name.to_lower().contains("arm") or part_name == "Chest":
		arms = minf(arms + damage / 85.0, 1.0)


## How much wider wounds and short breath throw a shot.
func unsteadiness() -> float:
	return 1.0 + arms * 0.6 + (1.0 - stamina) * 0.3


func step(delta: float, dressing_held: bool) -> float:
	treating = dressing_held and dressings > 0 and bleeding > 0.0
	_treatment = _treatment + delta if treating else 0.0
	if _treatment >= 2.5:
		dressings -= 1
		bleeding = 0.0
		_treatment = 0.0
		treating = false
	return bleeding * delta


func exert(delta: float, sprinting: bool, load_kg: float) -> void:
	var rate: float = -(0.095 + load_kg * 0.003) if sprinting else 0.13
	stamina = clampf(stamina + rate * delta, 0.0, 1.0)
	winded = stamina < (0.32 if winded else 0.12)


func mobility(load_kg: float) -> float:
	return clampf(1.0 - maxf(load_kg - 14.0, 0.0) * 0.012 - legs * 0.48, 0.36, 1.0)


func snapshot() -> Dictionary:
	return {
		"stamina": stamina,
		"winded": winded,
		"legs": legs,
		"arms": arms,
		"bleeding": bleeding,
		"dressings": dressings,
		"grenades": grenades,
		"smokes": smokes,
		"last_wound": last_wound,
	}


func restore(data: Dictionary) -> void:
	stamina = data.get("stamina", 1.0)
	winded = data.get("winded", false)
	legs = data.get("legs", 0.0)
	arms = data.get("arms", 0.0)
	bleeding = data.get("bleeding", 0.0)
	dressings = data.get("dressings", 2)
	grenades = data.get("grenades", 2)
	smokes = data.get("smokes", 1)
	last_wound = data.get("last_wound", "")
