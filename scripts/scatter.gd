class_name Scatter
extends RefCounted
## Boulders, grass tufts and scrub, placed by the same ground fields that shape and colour the land.
## Transforms are worked out on worker threads; `build` makes the nodes.

const ROCK_SHAPES: int = 3
## Grass is drawn this far.
const TUFT_RANGE: float = 75.0
const TUFT_CELLS: int = 4

static var _rocks: Array[ArrayMesh] = []
static var _hulls: Array[ConvexPolygonShape3D] = []
static var _tuft: ArrayMesh
static var _bush: ArrayMesh
static var _rock_material: ShaderMaterial
static var _leaf_material: ShaderMaterial


## What to put on one chunk. `probe` returns, for a place in the chunk, [position, flatness,
## hardness, rain, clear, ground colour] where clear is distance to a road, pad or water.
static func plan(key: Vector2i, size: float, probe: Callable) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(key)
	var rocks: Array[Array] = []
	var bushes: Array[Array] = []
	var tufts: Array[Array] = []
	for i: int in TUFT_CELLS * TUFT_CELLS:
		tufts.append([])
	# Boulders gather at the foot of hard slopes and in the odd outcrop.
	for cluster: int in 34:
		var middle := Vector2(rng.randf(), rng.randf()) * size
		var found: Array = probe.call(middle)
		var steep: float = 1.0 - found[1]
		var chance: float = 0.16 + smoothstep(0.03, 0.2, steep) * found[2] * 1.4
		if rng.randf() > chance:
			continue
		for i: int in rng.randi_range(1, 6):
			var at: Vector2 = middle + Vector2(rng.randfn(0.0, 3.0), rng.randfn(0.0, 3.0))
			if not Rect2(Vector2.ZERO, Vector2.ONE * size).has_point(at):
				continue
			var spot: Array = probe.call(at)
			var scale: float = rng.randf_range(0.35, 1.0) + (0.9 if i == 0 else 0.0)
			if spot[4] < 8.0 + scale:
				continue
			var turn := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * scale)
			var place: Vector3 = spot[0] - Vector3.UP * scale * 0.15
			rocks.append([rng.randi() % ROCK_SHAPES, Transform3D(turn, place)])
	for i: int in 260:
		var spot: Array = probe.call(Vector2(rng.randf(), rng.randf()) * size)
		if spot[4] < 5.0 or spot[1] < 0.85 or rng.randf() > spot[3] - 0.15:
			continue
		var turn := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3.ONE * rng.randf_range(0.5, 1.4)
		)
		bushes.append([Transform3D(turn, spot[0]), spot[5]])
	for i: int in 9000:
		var at := Vector2(rng.randf(), rng.randf()) * size
		var spot: Array = probe.call(at)
		if spot[4] < 2.2 or spot[1] < 0.8:
			continue
		var cell := Vector2i((at / size * TUFT_CELLS).floor()).clampi(0, TUFT_CELLS - 1)
		var turn := Basis(Vector3.UP, rng.randf() * TAU).scaled(
			Vector3.ONE * rng.randf_range(0.6, 1.3)
		)
		var dry: float = clampf(1.0 - spot[3], 0.0, 1.0)
		var tint: Color = Color(0.43, 0.52, 0.28).lerp(Color(0.66, 0.59, 0.37), dry * rng.randf())
		tufts[cell.x + cell.y * TUFT_CELLS].append([Transform3D(turn, spot[0]), tint, spot[5]])
	return {"rocks": rocks, "bushes": bushes, "tufts": tufts}


static func build(ground: Node3D, planned: Dictionary, size: float) -> void:
	_make_meshes()
	var body := StaticBody3D.new()
	body.name = "Rocks"
	body.set_meta(&"material", &"rock")
	ground.add_child(body)
	var by_shape: Array[Array] = [[], [], []]
	for rock: Array in planned["rocks"]:
		by_shape[rock[0]].append(rock[1])
		var collider := CollisionShape3D.new()
		collider.shape = _hulls[rock[0]]
		collider.transform = rock[1]
		body.add_child(collider)
	for shape: int in ROCK_SHAPES:
		_many(ground, _rocks[shape], _rock_material, by_shape[shape], [], 0.0)
	var bushes: Array = planned["bushes"]
	var bush_places: Array = bushes.map(func(bush: Array) -> Transform3D: return bush[0])
	var bush_ground: Array = bushes.map(func(bush: Array) -> Color: return bush[1])
	_many(ground, _bush, _leaf_material, bush_places, [], 260.0 + size, bush_ground, 260.0)
	for cell: Array in planned["tufts"]:
		var places: Array = cell.map(func(tuft: Array) -> Transform3D: return tuft[0])
		var tints: Array = cell.map(func(tuft: Array) -> Color: return tuft[1])
		var earth: Array = cell.map(func(tuft: Array) -> Color: return tuft[2])
		_many(
			ground,
			_tuft,
			_leaf_material,
			places,
			tints,
			TUFT_RANGE + size / TUFT_CELLS,
			earth,
			TUFT_RANGE
		)


static func _many(
	parent: Node3D,
	mesh: Mesh,
	material: Material,
	places: Array,
	tints: Array,
	reach: float,
	ground_colors: Array = [],
	fade_distance: float = 0.0
) -> void:
	if places.is_empty():
		return
	var many := MultiMesh.new()
	many.transform_format = MultiMesh.TRANSFORM_3D
	many.use_colors = not tints.is_empty()
	many.use_custom_data = not ground_colors.is_empty()
	many.mesh = mesh
	many.instance_count = places.size()
	for i: int in places.size():
		many.set_instance_transform(i, places[i])
		if many.use_colors:
			many.set_instance_color(i, tints[i])
		if many.use_custom_data:
			many.set_instance_custom_data(i, ground_colors[i])
	var node := MultiMeshInstance3D.new()
	node.multimesh = many
	node.material_override = material
	if reach > 0.0:
		node.visibility_range_end = reach
	if fade_distance > 0.0:
		node.set_instance_shader_parameter(&"fade_distance", fade_distance)
	if not tints.is_empty():
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(node)


static func _make_meshes() -> void:
	if not _rocks.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 9
	for shape: int in ROCK_SHAPES:
		_add_rock(rng)
	_tuft = _blades(rng, 18, 0.26, 0.012, 0.22)
	_bush = _blades(rng, 90, 0.75, 0.16, 0.75)
	_rock_material = ShaderMaterial.new()
	_rock_material.shader = load("res://assets/shaders/boulder.gdshader")
	for map: String in ["col", "nor", "arm"]:
		_rock_material.set_shader_parameter(
			"rock_" + map, load(Surfaces.MAPS % ["rock_face_03", map])
		)
	_rock_material.set_shader_parameter(
		"soil_col", load(Surfaces.MAPS % ["brown_mud_leaves_01", "col"])
	)
	_leaf_material = ShaderMaterial.new()
	_leaf_material.shader = load("res://assets/shaders/foliage.gdshader")


## A lumpy squat stone about a metre in radius, faceted.
static func _add_rock(rng: RandomNumberGenerator) -> void:
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 9
	ball.rings = 5
	var arrays: Array = ball.get_mesh_arrays()
	var noise := FastNoiseLite.new()
	noise.seed = rng.randi()
	noise.frequency = 0.9
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i: int in points.size():
		var swell: float = 1.0 + noise.get_noise_3dv(points[i]) * 0.65
		points[i] = points[i] * swell * Vector3(1.15, 0.72, 0.95)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	for index: int in arrays[Mesh.ARRAY_INDEX] as PackedInt32Array:
		tool.add_vertex(points[index])
	tool.generate_normals()
	_rocks.append(tool.commit())
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	_hulls.append(hull)


## Narrow leaning leaves, darker at the foot.
static func _blades(
	rng: RandomNumberGenerator, count: int, high: float, wide: float, spread: float
) -> ArrayMesh:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i: int in count:
		var foot := Vector3(rng.randfn(0.0, spread * 0.5), 0.0, rng.randfn(0.0, spread * 0.5))
		if spread > 0.5:
			foot.y = rng.randf() * high * 0.7
		var tip: Vector3 = (
			foot
			+ Vector3(
				rng.randf_range(-0.5, 0.5) * high,
				high * rng.randf_range(0.5, 1.0) * 0.8,
				rng.randf_range(-0.5, 0.5) * high
			)
		)
		var side := Vector3(rng.randf() - 0.5, 0.0, rng.randf() - 0.5).normalized() * wide
		var base := Color(0.85, 0.85, 0.8) if spread <= 0.5 else Color(0.18, 0.26, 0.12)
		var top := Color(1.0, 1.0, 0.92) if spread <= 0.5 else Color(0.34, 0.44, 0.2)
		var normal: Vector3 = (side * 2.0).cross(tip - foot + side).normalized()
		var corners: Array = [[foot - side, base], [foot + side, base], [tip, top]]
		for corner_index: int in corners.size():
			var corner: Array = corners[corner_index]
			tool.set_color(corner[1])
			tool.set_normal(normal)
			tool.set_uv(Vector2(0.0, 1.0 if corner_index == 2 else 0.0))
			tool.add_vertex(corner[0])
	return tool.commit()
