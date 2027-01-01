class_name SiteSkin
extends RefCounted
## Looks for the parts of a settlement. Shapes seen stay within the boxes that are hit.

## By module: picture, metres across and tint.
const LOOKS: Dictionary[String, Array] = {
	"rampart": ["grey_plaster", 3.0, Color(0.97, 0.99, 1.0)],
	"rampart_block": ["grey_plaster", 3.0, Color(0.97, 0.99, 1.0)],
	"watchtower": ["grey_plaster", 3.0, Color(0.93, 0.95, 1.0)],
	"spire": ["grey_plaster", 3.0, Color.WHITE],
	"roof": ["made_tin", 2.0, Color(0.42, 0.46, 0.5)],
	"mast": ["made_paint", 1.2, Color(0.55, 0.18, 0.12)],
	"rock": ["rock_face_03", 5.0, Color(1.0, 0.95, 0.9)],
	"crag": ["rock_face_03", 5.0, Color(0.92, 0.88, 0.85)],
	"boulder": ["rock_face_03", 2.5, Color.WHITE],
}
const ROCKS: Array[String] = ["rock", "crag", "boulder"]
const ROAD_WIDTH: float = 7.0
static var _road_material: ShaderMaterial
static var _road_core_material: ShaderMaterial
static var _paint_material: ShaderMaterial


static func apply(module: String, body: StaticBody3D, size: Vector3) -> void:
	if not LOOKS.has(module):
		return
	var look: Array = LOOKS[module]
	var material: Material = Surfaces.structure(look[0], look[1], look[2], module not in ROCKS)
	var visual: MeshInstance3D = body.get_child(0) as MeshInstance3D
	if module in ROCKS:
		visual.mesh = _crag(size, hash(body.name))
	visual.material_override = material
	if module in ["watchtower", "spire"]:
		_trim(body, Vector3(size.x + 1.0, 0.8, size.z + 1.0), size.y * 0.5 - 0.4, material)
	elif module == "rampart":
		_trim(body, Vector3(size.x, 0.5, size.z + 0.7), size.y * 0.5 - 0.25, material)


static func _trim(body: Node3D, size: Vector3, height: float, material: Material) -> void:
	var visual := MeshInstance3D.new()
	visual.mesh = ChamferBox.mesh(size)
	visual.material_override = material
	visual.position.y = height
	body.add_child(visual)


## A lumpy rock filling a box: rings of points drawn in at random toward the top.
static func _crag(size: Vector3, seed_value: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var half: Vector3 = size * 0.5
	var rings: Array[PackedVector3Array] = []
	var reach: Array[float] = [1.0, 0.98, 0.82, 0.5]
	var height: Array[float] = [-1.0, -0.25, 0.45, 1.0]
	for level: int in reach.size():
		var ring := PackedVector3Array()
		for i: int in 8:
			var angle: float = i * TAU / 8.0
			var square := Vector2(cos(angle), sin(angle))
			square /= maxf(absf(square.x), absf(square.y))
			var pull: float = reach[level] * rng.randf_range(0.72, 1.0)
			var y: float = height[level] * half.y
			if level == 2 or level == 3:
				y *= rng.randf_range(0.6, 1.0)
			ring.append(Vector3(square.x * half.x * pull, y, square.y * half.z * pull))
		rings.append(ring)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	for level: int in rings.size() - 1:
		for i: int in 8:
			var j: int = (i + 1) % 8
			var quad: Array[Vector3] = [
				rings[level][i], rings[level][j], rings[level + 1][j], rings[level + 1][i]
			]
			for corner: int in [0, 1, 2, 0, 2, 3]:
				tool.add_vertex(quad[corner])
	var top: PackedVector3Array = rings[rings.size() - 1]
	for i: int in range(1, 7):
		for point: Vector3 in [top[0], top[i], top[i + 1]]:
			tool.add_vertex(point)
	tool.generate_normals()
	return tool.commit()


## A flat strip of gravel. It is only looked at: the ground under it does the work.
static func road(
	parent: Node3D, from: Vector3, to: Vector3, width: float = ROAD_WIDTH, tone := 1.0
) -> void:
	var length: float = from.distance_to(to)
	if length < 0.5:
		return
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(width, length + width * 0.5)
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	if _road_material == null:
		_road_material = ShaderMaterial.new()
		_road_material.shader = load("res://assets/shaders/site_road.gdshader")
		_road_material.set_shader_parameter(
			"gravel", load(Surfaces.MAPS % ["gravel_stones", "col"])
		)
	if _road_core_material == null:
		_road_core_material = ShaderMaterial.new()
		_road_core_material.shader = load("res://assets/shaders/site_road_core.gdshader")
		_road_core_material.set_shader_parameter(
			"gravel", load(Surfaces.MAPS % ["gravel_stones", "col"])
		)
	var core_mesh := PlaneMesh.new()
	core_mesh.size = Vector2(maxf(width - 1.2, 0.01), maxf(length + width * 0.5 - 1.2, 0.01))
	var core := MeshInstance3D.new()
	core.mesh = core_mesh
	core.material_override = _road_core_material
	parent.add_child(core)
	core.set_instance_shader_parameter(&"road_width", width)
	core.set_instance_shader_parameter(&"road_tone", clampf(tone, 0.0, 1.0))
	visual.material_override = _road_material
	parent.add_child(visual)
	visual.set_instance_shader_parameter(&"road_width", width)
	visual.set_instance_shader_parameter(&"road_length", length + width * 0.5)
	visual.set_instance_shader_parameter(&"road_tone", clampf(tone, 0.0, 1.0))
	var along: Vector3 = (to - from) / length
	# Alternate heights keep crossing strips from flickering.
	var lift: float = 0.05 + fmod(absf(from.x + to.z), 7.0) * 0.002
	visual.transform = Transform3D(
		Basis(Vector3.UP, atan2(along.x, along.z)), (from + to) * 0.5 + Vector3.UP * lift
	)
	core.transform = visual.transform
	visual.position.y += 0.005


## A wide dark strip with a broken centre line.
static func runway(parent: Node3D, from: Vector3, to: Vector3) -> void:
	road(parent, from, to, 22.0, 0.7)
	var length: float = from.distance_to(to)
	var along: Vector3 = (to - from) / length
	if _paint_material == null:
		_paint_material = ShaderMaterial.new()
		_paint_material.shader = load("res://assets/shaders/runway_paint.gdshader")
		_paint_material.render_priority = 1
	for i: int in int(length / 16.0):
		var mesh := PlaneMesh.new()
		mesh.size = Vector2(0.6, 8.0)
		var dash := MeshInstance3D.new()
		dash.mesh = mesh
		dash.material_override = _paint_material
		parent.add_child(dash)
		dash.transform = Transform3D(
			Basis(Vector3.UP, atan2(along.x, along.z)),
			from + along * (i * 16.0 + 8.0) + Vector3.UP * 0.08
		)


## A narrow dirt side road with two ruts, its edges fading into the ground.
static func track(parent: Node3D, from: Vector3, to: Vector3) -> void:
	var length: float = from.distance_to(to)
	if length < 0.5:
		return
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(3.6, length + 1.5)
	var material := ShaderMaterial.new()
	material.shader = load("res://assets/shaders/track.gdshader")
	material.set_shader_parameter("soil_col", load(Surfaces.MAPS % ["brown_mud_leaves_01", "col"]))
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	parent.add_child(visual)
	var along: Vector3 = (to - from) / length
	var lift: float = 0.03 + fmod(absf(from.x + to.z), 5.0) * 0.002
	visual.transform = Transform3D(
		Basis(Vector3.UP, atan2(along.x, along.z)), (from + to) * 0.5 + Vector3.UP * lift
	)


## The burnt patch a shell leaves. The oldest go first.
static func scorch(parent: Node3D, at: Vector3) -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.45, 0.75, 1.0])
	gradient.colors = PackedColorArray(
		[
			Color(0.03, 0.025, 0.02, 0.75),
			Color(0.09, 0.065, 0.04, 0.6),
			Color(0.16, 0.12, 0.08, 0.3),
			Color(0.16, 0.12, 0.08, 0.0),
		]
	)
	var picture := GradientTexture2D.new()
	picture.gradient = gradient
	picture.fill = GradientTexture2D.FILL_RADIAL
	picture.fill_from = Vector2(0.5, 0.5)
	picture.fill_to = Vector2(1.0, 0.5)
	picture.width = 64
	picture.height = 64
	var mark := Decal.new()
	var wide: float = randf_range(4.0, 7.0)
	mark.size = Vector3(wide, 1.2, wide * randf_range(0.7, 1.0))
	mark.texture_albedo = picture
	mark.position = at
	mark.rotation.y = randf() * TAU
	mark.add_to_group(&"scorch")
	parent.add_child(mark)
	var marks: Array[Node] = parent.get_tree().get_nodes_in_group(&"scorch")
	if marks.size() > 60:
		marks[0].queue_free()
