class_name Surfaces
extends RefCounted
## Shared photographed (PBR) materials, laid on by world or object position so boxes need no UVs.

const MAPS: String = "res://assets/textures/pbr/%s_%s.webp"

static var _made: Dictionary[String, ORMMaterial3D] = {}
static var _built: Dictionary[String, ShaderMaterial] = {}


## `metres` is the size one picture covers. Moving things pass `local` so it travels with them.
static func make(
	picture: String, metres: float, tint: Color = Color.WHITE, local: bool = false
) -> ORMMaterial3D:
	# No surface gives back more light than its photograph.
	tint = tint.clamp()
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


## The weathered material of anything built, for meshes made by ChamferBox.
static func structure(
	picture: String, metres: float, tint: Color = Color.WHITE, weathered: bool = true
) -> ShaderMaterial:
	tint = tint.clamp()
	var key: String = "%s %s %s %s" % [picture, metres, tint, weathered]
	if not _built.has(key):
		var material := ShaderMaterial.new()
		material.shader = load("res://assets/shaders/structure.gdshader")
		material.set_shader_parameter("col", load(MAPS % [picture, "col"]))
		material.set_shader_parameter("arm", load(MAPS % [picture, "arm"]))
		material.set_shader_parameter("nor", load(MAPS % [picture, "nor"]))
		material.set_shader_parameter("soil_col", load(MAPS % ["brown_mud_leaves_01", "col"]))
		material.set_shader_parameter("tint", tint)
		material.set_shader_parameter("metres", metres)
		material.set_shader_parameter("weathered", weathered)
		material.set_shader_parameter("albedo_range", _albedo_range(picture))
		_built[key] = material
	return _built[key]


## Approximate linear reflectance ranges by surface, before lighting or exposure.
static func _albedo_range(picture: String) -> Vector2:
	match picture:
		"green_rough_planks", "brown_mud_leaves_01":
			return Vector2(0.08, 0.18)
		"grey_plaster", "stone_wall", "rock_face_03":
			return Vector2(0.22, 0.48)
		"painted_plaster_wall":
			return Vector2(0.35, 0.65)
		"made_tin", "made_paint":
			return Vector2(0.04, 0.48)
	return Vector2(0.04, 0.65)


## For a block of the layout kit: what bullets take it for, and how tall it stands.
static func block(material: StringName, height: float) -> ShaderMaterial:
	match material:
		&"wood":
			return structure("green_rough_planks", 1.4, Color(1.0, 0.82, 0.62))
		&"steel":
			return structure("made_tin", 2.0, Color(0.55, 0.62, 0.66))
	if height < 1.6:
		return structure("stone_wall", 2.2, Color(0.95, 0.93, 0.88))
	return structure("painted_plaster_wall", 2.6)
