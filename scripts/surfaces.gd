class_name Surfaces
extends RefCounted
## Shared photographed (PBR) materials, laid on by world or object position so boxes need no UVs.

const MAPS: String = "res://assets/textures/pbr/%s_%s.webp"

static var _made: Dictionary[String, ORMMaterial3D] = {}


## `metres` is the size one picture covers. Moving things pass `local` so it travels with them.
static func make(
	picture: String, metres: float, tint: Color = Color.WHITE, local: bool = false
) -> ORMMaterial3D:
	var key: String = "%s %s %s %s" % [picture, metres, tint, local]
	if not _made.has(key):
		var material := ORMMaterial3D.new()
		material.albedo_texture = load(MAPS % [picture, "col"])
		material.albedo_color = tint
		material.orm_texture = load(MAPS % [picture, "arm"])
		material.normal_enabled = true
		material.normal_texture = load(MAPS % [picture, "nor"])
		material.uv1_triplanar = true
		material.uv1_world_triplanar = not local
		material.uv1_scale = Vector3.ONE / metres
		_made[key] = material
	return _made[key]


## For a block of the layout kit: what bullets take it for, and how tall it stands.
static func block(material: StringName, height: float) -> ORMMaterial3D:
	match material:
		&"wood":
			return make("green_rough_planks", 1.4, Color(1.5, 1.35, 1.1))
		&"steel":
			return make("made_tin", 2.0, Color(0.55, 0.62, 0.66))
	if height < 1.6:
		return make("stone_wall", 2.2, Color(0.95, 0.93, 0.88))
	return make("painted_plaster_wall", 2.6, Color(0.88, 0.84, 0.74))
