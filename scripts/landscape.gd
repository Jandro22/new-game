class_name Landscape
extends Node3D
## The ground around the player at full detail, built on worker threads as they move: land, roads,
## bridges, tunnels and water, with rough hills farther out.
## Positions in the scene are measured from `origin`, because Godot's positions are only exact to
## a few centimetres at the far side of the continent.

const CHUNK: float = 160.0
## Cells along a chunk, near the player and farther out.
const CELLS: Array[int] = [128, 32]
## Chunks each way at the finer spacing.
const FINE: int = 1
## Points along a chunk's picture of where roads and tracks run.
const MARKS: int = 320
## Chunks each way that are built in full.
const NEAR: int = 4
const FAR_SIZE: float = 9600.0
const FAR_CELLS: int = 96
## Rough ground starts here, just inside the edge of the full detail, and a little lower.
const FAR_FROM: float = 420.0
const FAR_DROP: float = 4.0
const ROADS_WITHIN: float = 1200.0
## Roads are looked over again after moving this far.
const ROADS_EVERY: float = 200.0
const ADDED_A_FRAME: int = 3

var roads: RoadNet
## Where the scene's zero point is on the continent.
var origin: Vector2
var approach_start: Vector2 = Vector2.INF
var approach_height: float = 0.0
var approach_end: Vector3 = Vector3.INF

## Holes dug in the land, as (map x, map z, radius).
var _craters: PackedVector3Array = []
var _stale: Dictionary[Vector2i, bool] = {}
var _chunks: Dictionary[Vector2i, Node3D] = {}
var _levels: Dictionary[Vector2i, int] = {}
var _road_nodes: Dictionary[RoadShape, Node3D] = {}
var _roads_at: Vector2 = Vector2.INF
var _far: Node3D
var _far_at: Vector2i = Vector2i.MAX
var _pending: Dictionary[Variant, int] = {}
var _done: Array[Dictionary] = []
var _lock: Mutex = Mutex.new()
## Raised when everything is thrown away, so late results are ignored.
var _age: int = 0
var _material: ShaderMaterial = _ground_material("leafy_grass", "rock_face_03", 2.5)
var _land: ShaderMaterial = _land_material()
var _paving: ShaderMaterial = _ground_material("gravel_stones", "gravel_stones", 1.8)
var _water: StandardMaterial3D = StandardMaterial3D.new()


func _init() -> void:
	_water.albedo_color = Color(0.12, 0.24, 0.32)
	_water.roughness = 0.12
	_water.metallic_specular = 0.7


## The means are each picture's average colour, so that the land keeps its own.
static func _ground_material(level: String, steep: String, metres: float) -> ShaderMaterial:
	var means: Dictionary[String, Vector3] = {
		"leafy_grass": Vector3(0.318, 0.234, 0.104),
		"rock_face_03": Vector3(0.232, 0.145, 0.083),
		"gravel_stones": Vector3(0.080, 0.079, 0.075),
	}
	var material := ShaderMaterial.new()
	material.shader = load("res://assets/shaders/terrain.gdshader")
	material.set_shader_parameter("flat_col", load(Surfaces.MAPS % [level, "col"]))
	material.set_shader_parameter("flat_nor", load(Surfaces.MAPS % [level, "nor"]))
	material.set_shader_parameter("steep_col", load(Surfaces.MAPS % [steep, "col"]))
	material.set_shader_parameter("flat_mean", means[level])
	material.set_shader_parameter("steep_mean", means[steep])
	material.set_shader_parameter("metres", metres)
	return material


static func _land_material() -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = load("res://assets/shaders/ground.gdshader")
	var pictures: Dictionary[String, String] = {
		"grass": "leafy_grass",
		"soil": "brown_mud_leaves_01",
		"gravel": "sandy_gravel_02",
		"rock": "rock_face_03",
	}
	for layer: String in pictures:
		for map: String in ["col", "nor"]:
			material.set_shader_parameter(
				"%s_%s" % [layer, map], load(Surfaces.MAPS % [pictures[layer], map])
			)
	return material


func _exit_tree() -> void:
	for task: int in _pending.values():
		WorkerThreadPool.wait_for_task_completion(task)
	_pending.clear()


## Starts afresh around another part of the continent.
func move_to(at: Vector2) -> void:
	origin = (at / CHUNK).floor() * CHUNK
	_age += 1
	for child: Node in get_children():
		child.queue_free()
	_chunks.clear()
	_levels.clear()
	_road_nodes.clear()
	_roads_at = Vector2.INF
	_far = null
	_far_at = Vector2i.MAX


## Moves the scene's zero point without rebuilding anything.
func shift(by: Vector3) -> void:
	origin += Vector2(by.x, by.z)
	for child: Node3D in get_children():
		child.position -= by


## Takes the craters to shape the land with, re-building chunks near `around`, or all of them.
func set_craters(craters: PackedVector3Array, around: Vector2 = Vector2.INF) -> void:
	_craters = craters.duplicate()
	if not around.is_finite():
		for key: Vector2i in _chunks:
			_stale[key] = true
		return
	for corner: Vector2 in [Vector2(-5, -5), Vector2(5, -5), Vector2(-5, 5), Vector2(5, 5)]:
		_stale[Vector2i(((around + corner) / CHUNK).floor())] = true


## Builds what is needed around a place in the scene. Call every frame.
func follow(at: Vector3) -> void:
	_collect()
	# A chunk being built already may have missed a crater, so it waits its turn again.
	for key: Vector2i in _stale.keys():
		if not _pending.has(key):
			_levels.erase(key)
			_stale.erase(key)
	var place: Vector2 = origin + Vector2(at.x, at.z)
	var middle: Vector2i = Vector2i((place / CHUNK).floor())
	for ring: int in NEAR + 1:
		for x: int in range(-ring, ring + 1):
			for y: int in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) == ring:
					var key: Vector2i = middle + Vector2i(x, y)
					var level: int = 0 if ring <= FINE else 1
					# A fine chunk is kept until well behind, so it is not rebuilt at every step.
					var held: int = _levels.get(key, -1)
					if held != level and not (held == 0 and ring <= FINE + 1):
						_start(key, _build_chunk.bind(key, level, _age, _craters.duplicate()))
	if maxi(absi(_far_at.x - middle.x), absi(_far_at.y - middle.y)) > 1:
		_start(&"far", _build_far.bind(middle, _age))
	_start_roads(place)
	for key: Vector2i in _chunks.keys():
		if maxi(absi(key.x - middle.x), absi(key.y - middle.y)) > NEAR + 1:
			_chunks[key].queue_free()
			_chunks.erase(key)
			_levels.erase(key)


## Shapes a road in the background before anyone gets there.
func prepare(a: int, b: int) -> void:
	_start(
		&"prepare",
		func() -> void:
			roads.shape(a, b)
			_finish({"key": &"prepare", "age": -1})
	)


## Whether the ground under a place and the roads around it can be stood on.
func is_ready(at: Vector3) -> bool:
	var place: Vector2 = origin + Vector2(at.x, at.z)
	return (
		_chunks.has(Vector2i((place / CHUNK).floor()))
		and _roads_at.distance_to(place) < ROADS_WITHIN * 0.5
	)


func _start_roads(place: Vector2) -> void:
	if _roads_at.distance_to(place) < ROADS_EVERY:
		return
	var known: Array[RoadShape] = _road_nodes.keys()
	_start(&"roads", _build_roads.bind(place, known, _age))


func _start(key: Variant, work: Callable) -> void:
	if not _pending.has(key):
		_pending[key] = WorkerThreadPool.add_task(work)


func _finish(result: Dictionary) -> void:
	_lock.lock()
	_done.append(result)
	_lock.unlock()


func _collect() -> void:
	for i: int in ADDED_A_FRAME:
		_lock.lock()
		var result: Dictionary = {} if _done.is_empty() else _done.pop_front()
		_lock.unlock()
		if result.is_empty():
			return
		WorkerThreadPool.wait_for_task_completion(_pending[result["key"]])
		_pending.erase(result["key"])
		if result["age"] == _age:
			_add(result)


func _add(result: Dictionary) -> void:
	if result["key"] is Vector2i:
		if _chunks.has(result["key"]):
			remove_child(_chunks[result["key"]])
			_chunks[result["key"]].queue_free()
		var body: Node3D = _solid(result["mesh"], result["shape"], &"dirt")
		var material: ShaderMaterial = _land.duplicate()
		if result["marks"] != null:
			material.set_shader_parameter("marks", ImageTexture.create_from_image(result["marks"]))
		(body.get_child(0) as MeshInstance3D).material_override = material
		_levels[result["key"]] = result["level"]
		if result["level"] == 0:
			Scatter.build(body, result["scatter"], CHUNK)
		body.name = "Ground_%d_%d" % [result["key"].x, result["key"].y]
		_put(body, Vector2(result["key"]) * CHUNK)
		_chunks[result["key"]] = body
	elif result["key"] == &"far":
		if _far != null:
			_far.queue_free()
		_far = _mesh(result["mesh"], _land)
		if result["water"] != null:
			_far.add_child(_mesh(result["water"], _water))
		_far_at = result["middle"]
		_put(_far, result["corner"])
	else:
		_roads_at = result["place"]
		for built: Array in result["roads"]:
			var road: RoadShape = built[0]
			var body: Node3D = _solid(built[1].mesh, built[2], &"concrete")
			(body.get_child(0) as MeshInstance3D).material_override = _paving
			_put(body, road.base)
			_road_nodes[road] = body
		for road: RoadShape in _road_nodes.keys():
			if road not in result["wanted"]:
				_road_nodes[road].queue_free()
				_road_nodes.erase(road)


func _put(node: Node3D, at: Vector2) -> void:
	node.position = Vector3(at.x - origin.x, 0.0, at.y - origin.y)
	node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(node)


func _solid(mesh: Mesh, shape: Shape3D, material: StringName) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.set_meta(&"material", material)
	body.add_child(_mesh(mesh, _material))
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	return body


func _mesh(mesh: Mesh, material: Material) -> MeshInstance3D:
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.mesh = mesh
	visual.material_override = material
	return visual


# Everything below runs on worker threads and touches no nodes.


func _build_chunk(key: Vector2i, level: int, age: int, craters: PackedVector3Array) -> void:
	var corner: Vector2 = Vector2(key) * CHUNK
	var patch: RoadNet.Patch = roads.patch(Rect2(corner, Vector2.ONE * CHUNK), corner)
	var cells: int = CELLS[level]
	var step: float = CHUNK / cells
	var height: Callable = func(at: Vector2) -> float:
		var ground: float = patch.detailed(at)
		var world_at: Vector2 = corner + at
		if approach_start.is_finite():
			var run: Vector2 = Vector2(approach_end.x, approach_end.z) - approach_start
			var share: float = (world_at - approach_start).dot(run) / run.length_squared()
			if share >= 0.0 and share < 1.0:
				var distance: float = world_at.distance_to(approach_start + run * share)
				var grade: float = lerpf(approach_height, approach_end.y, minf(share / 0.72, 1.0))
				ground = lerpf(grade, ground, smoothstep(5.0, 13.0, distance))
		var hole: float = Craters.offset(craters, world_at)
		# Under a settlement's floor the land stays well below it, so it never shows through.
		for pad: Vector4 in patch.pads:
			if hole != 0.0 and RoadNet.clear_of(corner + at, pad) == 0.0:
				return ground + minf(hole, 0.0) - 0.3
		return ground + hole
	var skip: Callable = func(at: Vector2, low: float, high: float) -> bool:
		return patch.in_bore(at, low, high)
	var fields: Callable = func(at: Vector2) -> Vector4:
		var globe: Vector2 = corner + at
		var wet: float = 1.0 - smoothstep(0.0, 35.0, roads.rivers.edge(globe).x)
		# Settlements are built on drained ground.
		for pad: Vector4 in patch.pads:
			wet *= RoadNet.clear_of(globe, pad)
		var hard: float = roads.land.field_at(roads.land.hardness, globe)
		var rain: float = clampf(roads.land.field_at(roads.land.rain, globe) / 2.4, 0.0, 1.0)
		return Vector4(wet, hard, rain, 0.0)
	var made: Array = _grid(cells, step, height, skip, fields)
	var result: Dictionary = {
		"key": key,
		"age": age,
		"level": level,
		"mesh": made[0],
		"shape": _shape(made[1]),
		"marks": _marks(patch),
	}
	if level == 0:
		result["scatter"] = Scatter.plan(key, CHUNK, _probe.bind(patch, made[2], cells, fields))
	_finish(result)


## For scatter: position, flatness, hardness, rain, clearance and the local ground colour.
func _probe(
	at: Vector2, patch: RoadNet.Patch, heights: PackedFloat32Array, cells: int, fields: Callable
) -> Array:
	var wide: int = cells + 3
	var grid: Vector2 = (at / CHUNK * cells).clamp(Vector2.ZERO, Vector2.ONE * (cells - 0.001))
	var cell := Vector2i(grid)
	var part: Vector2 = grid - Vector2(cell)
	var i: int = cell.x + 1 + (cell.y + 1) * wide
	var high: float = lerpf(
		lerpf(heights[i], heights[i + 1], part.x),
		lerpf(heights[i + wide], heights[i + wide + 1], part.x),
		part.y
	)
	var step: float = CHUNK / cells
	var flat: float = (
		Vector3(heights[i] - heights[i + 1], step, heights[i] - heights[i + wide]).normalized().y
	)
	var field: Vector4 = fields.call(at)
	var clear: float = minf(patch.road_distance(at), patch.track_near(at).x)
	var globe: Vector2 = patch.origin + at
	for pad: Vector4 in patch.pads:
		if RoadNet.clear_of(globe, pad) < 0.6:
			clear = 0.0
	if high < 1.2 or field.x > 0.9:
		clear = 0.0
	return [Vector3(at.x, high, at.y), flat, field.y, field.z, clear, _color(high, flat)]


## Red holds the distance to side tracks, green to roads, as far as 8 m and 16 m.
func _marks(patch: RoadNet.Patch) -> Image:
	var data := PackedByteArray()
	data.resize(MARKS * MARKS * 2)
	data.fill(255)
	var used: bool = false
	for segment: Array in patch.segments:
		used = _draw_mark(data, 0, segment, 8.0, maxf(1.0 - segment[2] / 3.0, 0.0) * 1.4) or used
	for list: Array in patch.stretches.values():
		for stretch: Array in list:
			if stretch[2] == RoadShape.Kind.GROUND:
				used = _draw_mark(data, 1, stretch, 16.0, 0.0) or used
	if not used:
		return null
	return Image.create_from_data(MARKS, MARKS, false, Image.FORMAT_RG8, data)


## Writes one stretch's distances; `flare` widens a junction.
func _draw_mark(
	data: PackedByteArray, channel: int, stretch: Array, reach: float, flare: float
) -> bool:
	var a := Vector2(stretch[0].x, stretch[0].z)
	var b := Vector2(stretch[1].x, stretch[1].z)
	var texel: float = CHUNK / MARKS
	var box: Rect2 = Rect2(a, Vector2.ZERO).expand(b).grow(minf(reach, 9.0))
	var first := Vector2i((box.position / texel).floor()).clampi(0, MARKS - 1)
	var last := Vector2i((box.end / texel).floor()).clampi(0, MARKS - 1)
	if not box.intersects(Rect2(0.0, 0.0, CHUNK, CHUNK)):
		return false
	var along: Vector2 = b - a
	var over: float = maxf(along.length_squared(), 0.001)
	for y: int in range(first.y, last.y + 1):
		for x: int in range(first.x, last.x + 1):
			var at := Vector2(x + 0.5, y + 0.5) * texel
			var share: float = clampf((at - a).dot(along) / over, 0.0, 1.0)
			var away: float = maxf(at.distance_to(a + along * share) - flare, 0.0)
			var value: int = int(minf(away / reach, 1.0) * 255.0)
			var index: int = (x + y * MARKS) * 2 + channel
			if value < data[index]:
				data[index] = value
	return true


func _build_far(middle: Vector2i, age: int) -> void:
	var centre: Vector2 = (Vector2(middle) + Vector2.ONE * 0.5) * CHUNK
	var corner: Vector2 = centre - Vector2.ONE * FAR_SIZE * 0.5
	var step: float = FAR_SIZE / FAR_CELLS
	var height: Callable = func(at: Vector2) -> float:
		return roads.rivers.ground(corner + at) - FAR_DROP
	var half: Vector2 = Vector2.ONE * FAR_SIZE * 0.5
	var skip: Callable = func(at: Vector2, _low: float, _high: float) -> bool:
		var away: Vector2 = (at - half).abs()
		return maxf(away.x, away.y) < FAR_FROM
	var fields: Callable = func(at: Vector2) -> Vector4:
		var globe: Vector2 = corner + at
		var hard: float = roads.land.field_at(roads.land.hardness, globe)
		var rain: float = clampf(roads.land.field_at(roads.land.rain, globe) / 2.4, 0.0, 1.0)
		return Vector4(0.0, hard, rain, 0.0)
	var made: Array = _grid(FAR_CELLS, step, height, skip, fields)
	_finish(
		{
			"key": &"far",
			"age": age,
			"mesh": made[0],
			"water": _build_water(Rect2(corner, Vector2.ONE * FAR_SIZE)),
			"middle": middle,
			"corner": corner,
		}
	)


func _build_roads(place: Vector2, known: Array[RoadShape], age: int) -> void:
	var area: Rect2 = Rect2(place, Vector2.ZERO).grow(ROADS_WITHIN)
	var wanted: Array[RoadShape] = roads.shapes_in(area)
	var built: Array[Array] = []
	for road: RoadShape in wanted:
		if road not in known:
			var made: RoadMesh = RoadMesh.build(road)
			built.append([road, made, _shape(made.faces)])
	_finish({"key": &"roads", "age": age, "roads": built, "wanted": wanted, "place": place})


func _shape(faces: PackedVector3Array) -> ConcavePolygonShape3D:
	var shape: ConcavePolygonShape3D = ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	return shape


## A square of ground: its mesh, its triangles for collision and its heights. Triangles that `skip`
## names are left out. `fields` gives (wetness, hardness, rain, -) for the shader.
func _grid(cells: int, step: float, height: Callable, skip: Callable, fields: Callable) -> Array:
	var wide: int = cells + 3
	var heights: PackedFloat32Array = PackedFloat32Array()
	heights.resize(wide * wide)
	for i: int in heights.size():
		@warning_ignore("integer_division")
		heights[i] = height.call(Vector2(i % wide - 1, i / wide - 1) * step)
	var side: int = cells + 1
	var vertices: PackedVector3Array = PackedVector3Array()
	var normals: PackedVector3Array = PackedVector3Array()
	var colors: PackedColorArray = PackedColorArray()
	var wetness := PackedVector2Array()
	var weather := PackedVector2Array()
	# Fields vary slowly, so they are read every few metres.
	var every: int = maxi(roundi(8.0 / step), 1)
	var read: Dictionary[Vector2i, Vector4] = {}
	for y: int in side:
		for x: int in side:
			var i: int = x + 1 + (y + 1) * wide
			@warning_ignore("integer_division")
			var coarse := Vector2i(x / every, y / every)
			if not read.has(coarse):
				read[coarse] = fields.call(Vector2(coarse * every) * step)
			var field: Vector4 = read[coarse]
			var dip: float = (
				(heights[i - 1] + heights[i + 1] + heights[i - wide] + heights[i + wide]) * 0.25
				- heights[i]
			)
			wetness.append(Vector2(field.x, field.y))
			weather.append(Vector2(field.z, clampf(dip / step * 6.0, 0.0, 1.0)))
			var normal: Vector3 = Vector3(
				heights[i - 1] - heights[i + 1], 2.0 * step, heights[i - wide] - heights[i + wide]
			)
			vertices.append(Vector3(x * step, heights[i], y * step))
			normals.append(normal.normalized())
			colors.append(_color(heights[i], normals[-1].y))
	var indices: PackedInt32Array = PackedInt32Array()
	var faces: PackedVector3Array = PackedVector3Array()
	for y: int in cells:
		for x: int in cells:
			var i: int = x + y * side
			for corners: Array in [[i, i + 1, i + side + 1], [i, i + side + 1, i + side]]:
				var a: Vector3 = vertices[corners[0]]
				var b: Vector3 = vertices[corners[1]]
				var c: Vector3 = vertices[corners[2]]
				var middle: Vector3 = (a + b + c) / 3.0
				var low: float = minf(a.y, minf(b.y, c.y))
				var high: float = maxf(a.y, maxf(b.y, c.y))
				if skip.call(Vector2(middle.x, middle.z), low, high):
					continue
				indices.append_array([corners[0], corners[1], corners[2]])
				faces.append_array([a, b, c])
	# A skirt hides the crack where chunks of different spacing meet.
	if cells != FAR_CELLS:
		var rim: PackedInt32Array = []
		for x: int in side:
			rim.append(x)
		for y: int in range(1, side):
			rim.append(y * side + cells)
		for x: int in range(cells - 1, -1, -1):
			rim.append(cells * side + x)
		for y: int in range(cells - 1, -1, -1):
			rim.append(y * side)
		var below: int = vertices.size()
		for id: int in rim:
			vertices.append(vertices[id] + Vector3.DOWN * 3.0)
			normals.append(normals[id])
			colors.append(colors[id])
			wetness.append(wetness[id])
			weather.append(weather[id])
		for k: int in rim.size() - 1:
			indices.append_array([rim[k], below + k, below + k + 1])
			indices.append_array([rim[k], below + k + 1, rim[k + 1]])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = wetness
	arrays[Mesh.ARRAY_TEX_UV2] = weather
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh: ArrayMesh = ArrayMesh.new()
	if not indices.is_empty():
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return [mesh, faces, heights]


func _color(height: float, flat: float) -> Color:
	var grass: Color = Color(0.27, 0.34, 0.17).lerp(
		Color(0.42, 0.4, 0.26), clampf(height / 900.0, 0.0, 1.0)
	)
	var ground: Color = Color(0.43, 0.4, 0.36).lerp(grass, smoothstep(0.78, 0.92, flat))
	return ground.lerp(Color(0.9, 0.92, 0.95), smoothstep(1500.0, 1900.0, height) * flat)


## The sea, and a winding strip for each river.
func _build_water(area: Rect2) -> ArrayMesh:
	var vertices: PackedVector3Array = PackedVector3Array()
	for reach: Rivers.Reach in roads.rivers.reaches_in(area):
		var along: Vector2 = reach.to - reach.from
		var side: Vector2 = along.orthogonal() / along.length()
		var before: Array[Vector3] = []
		for i: int in 41:
			var t: float = i / 40.0
			var middle: Vector2 = reach.middle(t, side, along) - area.position
			var half: Vector2 = side * (lerpf(reach.width.x, reach.width.y, t) * 0.5 + 1.0)
			var level: float = lerpf(reach.level.x, reach.level.y, t)
			var now: Array[Vector3] = [
				Vector3(middle.x - half.x, level, middle.y - half.y),
				Vector3(middle.x + half.x, level, middle.y + half.y),
			]
			if i > 0:
				vertices.append_array([before[0], now[0], now[1], before[0], now[1], before[1]])
			before = now
	var sea: bool = false
	for x: float in [0.0, 0.5, 1.0]:
		for y: float in [0.0, 0.5, 1.0]:
			sea = sea or roads.land.height(area.position + area.size * Vector2(x, y)) < 1.0
	if sea:
		var far: float = FAR_SIZE
		var corners: Array[Vector3] = [
			Vector3(0.0, 0.5, 0.0),
			Vector3(far, 0.5, 0.0),
			Vector3(far, 0.5, far),
			Vector3(0.0, 0.5, far),
		]
		for i: int in [0, 1, 2, 0, 2, 3]:
			vertices.append(corners[i])
	if vertices.is_empty():
		return null
	var normals: PackedVector3Array = PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh: ArrayMesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
