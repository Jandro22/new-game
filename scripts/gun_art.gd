class_name GunArt
extends RefCounted
## Which of Clarma's weapon models stands for each kind, per side, and where its sights lie.

## Blue's and Red's model for a machine gun and a launcher; other kinds share the rifle for now.
const MACHINE_GUNS: Array[String] = ["M249", "M84"]
const LAUNCHERS: Array[String] = ["AT4", "Zolja_open"]
const RIFLES: Array[String] = ["M16A2", "M70"]
## Rear sight from the pistol grip (right, up, back), as measured in Clarma.
const SIGHTS: Dictionary[String, Vector3] = {
	"M16A2": Vector3(0.0, 0.1755, -0.004),
	"M70": Vector3(0.0, 0.129, -0.2475),
	"M249": Vector3(0.0, 0.168, -0.014),
	"M84": Vector3(0.0, 0.151, -0.112),
	"AT4": Vector3(-0.062, 0.13, 0.13),
	"Zolja_open": Vector3(0.0, 0.165, 0.16),
}


static func model(kind: Weapon.Kind, faction: int) -> String:
	# Black carries what Red does.
	var side: int = mini(faction, 1)
	match kind:
		Weapon.Kind.LMG:
			return MACHINE_GUNS[side]
		Weapon.Kind.LAUNCHER:
			return LAUNCHERS[side]
		_:
			return RIFLES[side]


## The meshes that make up a model. A machine gun's legs are folded unless it is set down.
static func meshes(name: String, deployed: bool) -> Array[String]:
	var parts: Array[String] = ["w_" + name]
	if name in MACHINE_GUNS:
		parts.append("w_%s_%s" % [name, "legs" if deployed else "fold"])
	return parts
