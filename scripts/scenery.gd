class_name Scenery
extends RefCounted
## Buildings standing round a site, outside its fighting ground.

const PATH: String = "res://assets/buildings/%s.glb"
## Which building stands where, from the site's centre.
const PLACES: Array[Array] = [
	["hangar", Vector3(-62, 0, -60), 0.0],
	["barracks", Vector3(62, 0, -60), 0.0],
	["barn", Vector3(-64, 0, 58), 90.0],
	["farmhouse", Vector3(64, 0, 58), -90.0],
	["shed", Vector3(-66, 0, 2), 90.0],
	["shed", Vector3(66, 0, -4), -90.0],
]
## Nothing is built within this angle of the way the truck comes in.
const ROAD_CLEAR: float = deg_to_rad(28.0)
## By the model's material name: picture, metres across and tint.
const LOOKS: Dictionary[String, Array] = {
	"wall_out": ["painted_plaster_wall", 2.4, Color(1.15, 1.05, 0.9)],
	"wall_in": ["grey_plaster", 2.5, Color.WHITE],
	"concrete": ["grey_plaster", 2.5, Color.WHITE],
	"stone": ["stone_wall", 2.2, Color.WHITE],
	"roof": ["clay_roof_tiles_02", 3.5, Color.WHITE],
	"clay": ["clay_roof_tiles_02", 3.5, Color.WHITE],
	"tin": ["made_tin", 2.0, Color(0.6, 0.65, 0.68)],
	"wood": ["door_boards", 1.5, Color.WHITE],
	"boards": ["door_boards", 1.5, Color.WHITE],
	"shutter": ["door_boards", 1.5, Color.WHITE],
	"iron": ["made_paint", 1.2, Color(0.16, 0.18, 0.18)],
	"locker": ["made_paint", 1.2, Color(0.16, 0.18, 0.18)],
	"dark": ["made_paint", 1.2, Color(0.16, 0.18, 0.18)],
	"canvas": ["made_canvas", 0.5, Color(0.55, 0.52, 0.36)],
	"blanket": ["made_canvas", 0.5, Color(0.55, 0.52, 0.36)],
	"dirt": ["brown_mud_leaves_01", 2.0, Color.WHITE],
}


static func place(parent: Node3D, centre: Vector3, road: Vector2) -> void:
	for spot: Array in PLACES:
		var offset: Vector3 = spot[1]
		if not road.is_zero_approx():
			if absf(road.angle_to(Vector2(offset.x, offset.z))) < ROAD_CLEAR:
				continue
		var building: Node3D = (load(PATH % spot[0]) as PackedScene).instantiate()
		building.position = centre + offset
		building.rotation_degrees.y = spot[2]
		parent.add_child(building)
		for found: Node in building.find_children("*", "MeshInstance3D", true, false):
			_finish(found as MeshInstance3D)


static func _finish(part: MeshInstance3D) -> void:
	for surface: int in part.mesh.get_surface_count():
		var source: Material = part.mesh.surface_get_material(surface)
		var material: Material = _material(source.resource_name if source != null else "")
		if material != null:
			part.set_surface_override_material(surface, material)
	# The walls stop rounds and people; furniture is for looking at.
	if part.name == "shell":
		part.create_trimesh_collision()
		var body: StaticBody3D = part.get_child(part.get_child_count() - 1) as StaticBody3D
		body.set_meta(&"material", &"concrete")


static func _material(named: String) -> Material:
	if not LOOKS.has(named):
		return null
	var look: Array = LOOKS[named]
	return Surfaces.make(look[0], look[1], look[2])
