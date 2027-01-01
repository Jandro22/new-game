class_name TerrainSlice
extends Node3D
## Deterministic 1 km x 1 km terrain slice around a depot battle site:
## - 1 m ground mesh + static collision within 100 m around origin
## - Land use classified from rain (discharge), slope, water, and road proximity
## - Solid features (ditches, walls, hedges, trees, rocks) blocking bullets & feeding CoverField
## - MultiMesh grass and rocks for fast GPU instancing

enum LandUse { GRASS, FIELD, WOODS, ROCK, SCRUB, ROAD }

const NEAR_HALF: int = 100
const NEAR_STEP: float = 1.0
const SLICE_HALF: float = 500.0
const WALL_LAYER: int = 1

var seed_value: int = 1
var continent: Continent = null
var centre: Vector2 = Vector2.ZERO
var cover: CoverField = CoverField.new()
var feature_count: int = 0
var grass_count: int = 0
var rock_count: int = 0
var build_time_ms: int = 0

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _noise: FastNoiseLite = FastNoiseLite.new()
var _base_height: float = 0.0


static func create(from_continent: Continent, at: Vector2, from_seed: int = 1) -> TerrainSlice:
	var slice: TerrainSlice = TerrainSlice.new()
	slice.name = "TerrainSlice"
	slice.continent = from_continent
	slice.centre = at
	slice.seed_value = from_seed
	return slice


func _ready() -> void:
	var start_ms: int = Time.get_ticks_msec()
	_rng.seed = seed_value
	_noise.seed = seed_value
	_noise.frequency = 0.015
	if continent != null:
		_base_height = continent.land.height(centre)
	_build_near_ground()
	_build_features()
	_build_multimesh_grass_and_rocks()
	build_time_ms = Time.get_ticks_msec() - start_ms


## Deterministic local height relative to the depot site at `(x, z)` metres.
func sample_height(x: float, z: float) -> float:
	var base: float = 0.0
	if continent != null:
		base = continent.land.height(centre + Vector2(x, z)) - _base_height
	# Gentle micro-undulation outside the central 36 m depot pad.
	var dist: float = Vector2(x, z).length()
	var pad_blend: float = clampf((dist - 36.0) / 30.0, 0.0, 1.0)
	var detail: float = _noise.get_noise_2d(x, z) * 2.4 * pad_blend
	return base * pad_blend + detail


## Land use derived from rain/drainage, slope, water level, and road distance.
func land_use_at(x: float, z: float) -> LandUse:
	var use: LandUse = LandUse.GRASS
	if absf(x) < 6.0 and absf(z) < SLICE_HALF:
		use = LandUse.ROAD
	else:
		var n: float = _noise.get_noise_2d(x * 0.7 + 100.0, z * 0.7 - 50.0)
		if continent != null:
			var world_pt: Vector2 = centre + Vector2(x, z)
			if continent.land.slope(world_pt) > 0.32:
				return LandUse.ROCK
			if continent.land.discharge(continent.land.point_at(world_pt)) > 0.45:
				return LandUse.WOODS
		if n > 0.28:
			use = LandUse.WOODS
		elif n > 0.05:
			use = LandUse.FIELD
		elif n < -0.32:
			use = LandUse.SCRUB
	return use


func _build_near_ground() -> void:
	var side: int = NEAR_HALF * 2
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for iz: int in side:
		var z0: float = float(iz - NEAR_HALF) * NEAR_STEP
		var z1: float = z0 + NEAR_STEP
		for ix: int in side:
			var x0: float = float(ix - NEAR_HALF) * NEAR_STEP
			var x1: float = x0 + NEAR_STEP
			var h00: float = sample_height(x0, z0)
			var h10: float = sample_height(x1, z0)
			var h01: float = sample_height(x0, z1)
			var h11: float = sample_height(x1, z1)
			var c: Color = _land_color(land_use_at(x0 + 0.5, z0 + 0.5))
			st.set_color(c)
			st.add_vertex(Vector3(x0, h00, z0))
			st.add_vertex(Vector3(x1, h10, z0))
			st.add_vertex(Vector3(x0, h01, z1))
			st.set_color(c)
			st.add_vertex(Vector3(x1, h10, z0))
			st.add_vertex(Vector3(x1, h11, z1))
			st.add_vertex(Vector3(x0, h01, z1))
	st.generate_normals()
	var mesh: ArrayMesh = st.commit()
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 0.92
	mesh.surface_set_material(0, mat)
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.name = "NearGround1m"
	visual.mesh = mesh
	add_child(visual)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "NearGroundCollider"
	body.collision_layer = WALL_LAYER
	var col: CollisionShape3D = CollisionShape3D.new()
	col.shape = mesh.create_trimesh_shape()
	body.add_child(col)
	add_child(body)


func _build_features() -> void:
	var wall_mat: StandardMaterial3D = _mat(Color(0.54, 0.52, 0.48))
	var hedge_mat: StandardMaterial3D = _mat(Color(0.20, 0.34, 0.16))
	var bank_mat: StandardMaterial3D = _mat(Color(0.42, 0.36, 0.28))
	var trunk_mat: StandardMaterial3D = _mat(Color(0.32, 0.22, 0.14))
	var leaf_mat: StandardMaterial3D = _mat(Color(0.22, 0.36, 0.17))
	var rock_mat: StandardMaterial3D = _mat(Color(0.46, 0.44, 0.41))
	var root_feat: Node3D = Node3D.new()
	root_feat.name = "Features"
	add_child(root_feat)
	# Ditch & bank berm flanking the road outside the central pad.
	for side: float in [-1.0, 1.0]:
		for seg: int in range(-4, 5):
			var z: float = float(seg) * 20.0
			if absf(z) < 42.0:
				continue
			var pos: Vector3 = Vector3(side * 8.0, sample_height(side * 8.0, z) + 0.45, z)
			_add_solid(root_feat, pos, Vector3(1.6, 0.9, 14.0), bank_mat)
			_register_cover(pos, 1.6)
	# Scattered land-use features: walls, hedges, trees, rocks, gullies.
	for _i: int in 90:
		var x: float = _rng.randf_range(-95.0, 95.0)
		var z: float = _rng.randf_range(-95.0, 95.0)
		if Vector2(x, z).length() < 42.0:
			continue
		var y: float = sample_height(x, z)
		var use: LandUse = land_use_at(x, z)
		match use:
			LandUse.FIELD:
				var is_wall: bool = _rng.randf() < 0.5
				var size: Vector3 = Vector3(7.5, 1.15, 0.55) if is_wall else Vector3(6.5, 1.4, 1.2)
				var pos: Vector3 = Vector3(x, y + size.y * 0.5, z)
				_add_solid(root_feat, pos, size, wall_mat if is_wall else hedge_mat)
				_register_cover(pos, size.x * 0.4)
			LandUse.WOODS:
				var tpos: Vector3 = Vector3(x, y + 1.8, z)
				_add_solid(root_feat, tpos, Vector3(0.55, 3.6, 0.55), trunk_mat)
				var crown: MeshInstance3D = MeshInstance3D.new()
				var cm: BoxMesh = BoxMesh.new()
				cm.size = Vector3(3.4, 3.6, 3.4)
				cm.material = leaf_mat
				crown.mesh = cm
				crown.position = Vector3(x, y + 4.8, z)
				root_feat.add_child(crown)
				_register_cover(tpos, 0.7)
			LandUse.ROCK:
				var rs: Vector3 = Vector3(
					_rng.randf_range(1.6, 3.8),
					_rng.randf_range(1.0, 2.2),
					_rng.randf_range(1.4, 3.2)
				)
				var rpos: Vector3 = Vector3(x, y + rs.y * 0.45, z)
				_add_solid(root_feat, rpos, rs, rock_mat)
				_register_cover(rpos, rs.x * 0.4)
			_:
				continue
		feature_count += 1


func _build_multimesh_grass_and_rocks() -> void:
	# MultiMesh grass tufts
	var g_count: int = 800
	var g_mm: MultiMesh = MultiMesh.new()
	g_mm.transform_format = MultiMesh.TRANSFORM_3D
	g_mm.instance_count = g_count
	var g_mesh: BoxMesh = BoxMesh.new()
	g_mesh.size = Vector3(0.28, 0.48, 0.14)
	g_mesh.material = _mat(Color(0.32, 0.46, 0.20))
	g_mm.mesh = g_mesh
	for i: int in g_count:
		var x: float = _rng.randf_range(-95.0, 95.0)
		var z: float = _rng.randf_range(-95.0, 95.0)
		var y: float = sample_height(x, z)
		var b: Basis = Basis(Vector3.UP, _rng.randf() * TAU)
		g_mm.set_instance_transform(i, Transform3D(b, Vector3(x, y + 0.22, z)))
	var g_inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
	g_inst.name = "GrassMultiMesh"
	g_inst.multimesh = g_mm
	add_child(g_inst)
	grass_count = g_count

	# MultiMesh small surface rocks
	var r_count: int = 220
	var r_mm: MultiMesh = MultiMesh.new()
	r_mm.transform_format = MultiMesh.TRANSFORM_3D
	r_mm.instance_count = r_count
	var r_mesh: BoxMesh = BoxMesh.new()
	r_mesh.size = Vector3(0.65, 0.42, 0.55)
	r_mesh.material = _mat(Color(0.49, 0.47, 0.43))
	r_mm.mesh = r_mesh
	for i: int in r_count:
		var x: float = _rng.randf_range(-95.0, 95.0)
		var z: float = _rng.randf_range(-95.0, 95.0)
		var y: float = sample_height(x, z)
		var sc: float = _rng.randf_range(0.6, 1.8)
		var b: Basis = Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3.ONE * sc)
		r_mm.set_instance_transform(i, Transform3D(b, Vector3(x, y + 0.14 * sc, z)))
	var r_inst: MultiMeshInstance3D = MultiMeshInstance3D.new()
	r_inst.name = "RockMultiMesh"
	r_inst.multimesh = r_mm
	add_child(r_inst)
	rock_count = r_count


func _add_solid(parent: Node3D, pos: Vector3, size: Vector3, mat: StandardMaterial3D) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = WALL_LAYER
	body.position = pos
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var vis: MeshInstance3D = MeshInstance3D.new()
	vis.mesh = mesh
	body.add_child(vis)
	var col: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	parent.add_child(body)


func _register_cover(pos: Vector3, offset: float) -> void:
	cover.points.append(pos + Vector3(0.0, -pos.y + sample_height(pos.x, pos.z + offset), offset))
	cover.points.append(pos + Vector3(0.0, -pos.y + sample_height(pos.x, pos.z - offset), -offset))


static func _land_color(use: LandUse) -> Color:
	match use:
		LandUse.ROAD:
			return Color(0.36, 0.34, 0.31)
		LandUse.FIELD:
			return Color(0.45, 0.44, 0.25)
		LandUse.WOODS:
			return Color(0.24, 0.34, 0.18)
		LandUse.ROCK:
			return Color(0.47, 0.45, 0.42)
		LandUse.SCRUB:
			return Color(0.40, 0.38, 0.24)
		_:
			return Color(0.34, 0.43, 0.23)


static func _mat(color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.88
	return m
