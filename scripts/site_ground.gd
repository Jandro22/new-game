class_name SiteGround
extends RefCounted
## A settlement's floor is one box until something digs it. Then it becomes tiles, and a dug tile
## is rows of boxes following the craters, which bullets, sight and the bot core all understand.

const TILE: float = 16.0
const CELL: float = 0.5
const STEP: float = 0.07
const DEPTH_BELOW: float = 1.5
## Churned earth, reached at this much above or below the old floor.
const SOIL: Color = Color(0.34, 0.25, 0.17)
const SOIL_AT: float = 0.3


## Adds craters, given in the field's own space as (x, z, radius).
static func dig(field: Skirmish, craters: PackedVector3Array) -> void:
	var region: Node3D = field._region
	var whole: StaticBody3D = region.get_node_or_null("Ground") as StaticBody3D
	if whole != null:
		_split(region, whole)
	var touched: Dictionary[StaticBody3D, bool] = {}
	for crater: Vector3 in craters:
		var reach: float = crater.z * Craters.SPREAD + CELL
		var circle := Rect2(crater.x - reach, crater.y - reach, reach * 2.0, reach * 2.0)
		for child: Node in region.get_children():
			var tile: StaticBody3D = child as StaticBody3D
			if tile == null or not tile.has_meta(&"tile"):
				continue
			if not (tile.get_meta(&"tile") as Rect2).intersects(circle):
				continue
			var own: PackedVector3Array = tile.get_meta(&"craters", PackedVector3Array())
			own.append(crater)
			tile.set_meta(&"craters", own)
			touched[tile] = true
	for tile: StaticBody3D in touched:
		_shape(tile)
	for crater: Vector3 in craters:
		if crater.z >= 1.5:
			var floor_at: float = (
				field.site_offset.y + Craters.offset(craters, Vector2(crater.x, crater.y))
			)
			field.cover.add_hollow(Vector3(crater.x, floor_at, crater.y))
	if touched.is_empty():
		return
	field.set_meta(&"scarred", true)
	field.world_queries.rebuild()


static func _split(region: Node3D, whole: StaticBody3D) -> void:
	var size: Vector3 = Vector3.ZERO
	var material: Material
	for child: Node in whole.get_children():
		if child is CollisionShape3D:
			size = ((child as CollisionShape3D).shape as BoxShape3D).size
		elif child is MeshInstance3D:
			material = (child as MeshInstance3D).material_override
	var corner := Vector2(whole.position.x - size.x * 0.5, whole.position.z - size.z * 0.5)
	var top: float = whole.position.y + size.y * 0.5
	for x: int in ceili(size.x / TILE):
		for z: int in ceili(size.z / TILE):
			var at: Vector2 = corner + Vector2(x, z) * TILE
			var wide: Vector2 = (corner + Vector2(size.x, size.z) - at).min(Vector2.ONE * TILE)
			var tile := StaticBody3D.new()
			tile.name = "GroundTile%d_%d" % [x, z]
			tile.set_meta(&"material", whole.get_meta(&"material", &""))
			tile.set_meta(&"tile", Rect2(at, wide))
			tile.set_meta(&"top", top)
			tile.set_meta(&"paint", material)
			region.add_child(tile)
			_shape(tile)
	region.remove_child(whole)
	whole.queue_free()


## Rebuilds one tile's boxes and picture from the craters in it.
static func _shape(tile: StaticBody3D) -> void:
	for child: Node in tile.get_children():
		tile.remove_child(child)
		child.queue_free()
	var area: Rect2 = tile.get_meta(&"tile")
	var top: float = tile.get_meta(&"top")
	var craters: PackedVector3Array = tile.get_meta(&"craters", PackedVector3Array())
	var visual := MeshInstance3D.new()
	visual.material_override = tile.get_meta(&"paint")
	tile.add_child(visual)
	if craters.is_empty():
		var flat := BoxMesh.new()
		flat.size = Vector3(area.size.x, DEPTH_BELOW, area.size.y)
		visual.mesh = flat
		var centre: Vector2 = area.get_center()
		visual.position = Vector3(centre.x, top - DEPTH_BELOW * 0.5, centre.y)
		_box(tile, area, top)
		return
	var columns: int = ceili(area.size.x / CELL)
	var rows: int = ceili(area.size.y / CELL)
	var cell := Vector2(area.size.x / columns, area.size.y / rows)
	# Cells of the same height in a row are joined into one box.
	for row: int in rows:
		var start: int = 0
		var level: float = 0.0
		for column: int in columns + 1:
			var here: float = INF
			if column < columns:
				var middle: Vector2 = area.position + cell * Vector2(column + 0.5, row + 0.5)
				here = snappedf(Craters.offset(craters, middle), STEP)
			if column > 0 and here != level:
				var from: Vector2 = area.position + cell * Vector2(start, row)
				_box(tile, Rect2(from, Vector2(cell.x * (column - start), cell.y)), top + level)
				start = column
			level = here
	visual.mesh = _mesh(area, top, craters, columns, rows)
	var paint: Material = tile.get_meta(&"paint") as Material
	if paint is ShaderMaterial:
		var earth: ShaderMaterial = paint.duplicate() as ShaderMaterial
		earth.set_shader_parameter("vertex_dirt", true)
		visual.material_override = earth
	elif paint is BaseMaterial3D:
		var earth: BaseMaterial3D = paint.duplicate() as BaseMaterial3D
		earth.vertex_color_use_as_albedo = true
		visual.material_override = earth


static func _box(tile: StaticBody3D, area: Rect2, top: float) -> void:
	var shape := BoxShape3D.new()
	shape.size = Vector3(area.size.x, DEPTH_BELOW, area.size.y)
	var collider := CollisionShape3D.new()
	collider.shape = shape
	var centre: Vector2 = area.get_center()
	collider.position = Vector3(centre.x, top - DEPTH_BELOW * 0.5, centre.y)
	tile.add_child(collider)


static func _mesh(
	area: Rect2, top: float, craters: PackedVector3Array, columns: int, rows: int
) -> ArrayMesh:
	var cell := Vector2(area.size.x / columns, area.size.y / rows)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for z: int in rows + 1:
		for x: int in columns + 1:
			var at: Vector2 = area.position + cell * Vector2(x, z)
			var height: float = Craters.offset(craters, at)
			vertices.append(Vector3(at.x, top + height, at.y))
			colors.append(Color.WHITE.lerp(SOIL, clampf(absf(height) / SOIL_AT, 0.0, 1.0)))
			var across: float = (
				Craters.offset(craters, at - Vector2(cell.x, 0.0))
				- Craters.offset(craters, at + Vector2(cell.x, 0.0))
			)
			var along: float = (
				Craters.offset(craters, at - Vector2(0.0, cell.y))
				- Craters.offset(craters, at + Vector2(0.0, cell.y))
			)
			normals.append(Vector3(across / cell.x, 2.0, along / cell.y).normalized())
	var indices := PackedInt32Array()
	var side: int = columns + 1
	for z: int in rows:
		for x: int in columns:
			var i: int = x + z * side
			indices.append_array([i, i + 1, i + side + 1, i, i + side + 1, i + side])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
