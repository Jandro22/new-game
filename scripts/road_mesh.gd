class_name RoadMesh
extends RefCounted
## Turns a road's line into surface, bridges, piers, tunnels and portals. Plain shapes for now.

const ASPHALT: Color = Color(0.2, 0.2, 0.21)
const PAINT: Color = Color(0.75, 0.73, 0.62)
const CONCRETE: Color = Color(0.55, 0.55, 0.53)
const LINING: Color = Color(0.36, 0.36, 0.38)
## The gravel shoulder beside the asphalt.
const SHOULDER: Color = Color(0.46, 0.4, 0.31)
const DECK: float = 1.2
const PARAPET: Vector2 = Vector2(0.35, 0.95)
const PIER_EVERY: int = 4
const HALF: float = RoadNet.ROAD

var faces: PackedVector3Array = PackedVector3Array()
var mesh: ArrayMesh = ArrayMesh.new()

var _vertices: PackedVector3Array = PackedVector3Array()
var _normals: PackedVector3Array = PackedVector3Array()
var _colors: PackedColorArray = PackedColorArray()
var _road: RoadShape
var _sides: PackedVector3Array = PackedVector3Array()


static func build(road: RoadShape) -> RoadMesh:
	var made: RoadMesh = RoadMesh.new()
	made._road = road
	var last: int = road.points.size() - 1
	for i: int in last + 1:
		var along: Vector3 = road.points[mini(i + 1, last)] - road.points[maxi(i - 1, 0)]
		made._sides.append(Vector3(-along.z, 0.0, along.x).normalized())
	for i: int in last:
		if road.buried.has(i):
			continue
		made._surface(i)
		match road.kinds[i]:
			RoadShape.Kind.BRIDGE:
				made._bridge(i)
			RoadShape.Kind.TUNNEL:
				made._tunnel(i)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = made._vertices
	arrays[Mesh.ARRAY_NORMAL] = made._normals
	arrays[Mesh.ARRAY_COLOR] = made._colors
	made.mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made


func _surface(i: int) -> void:
	_strip(i, Vector2(-HALF, 0.0), Vector2(HALF, 0.0), ASPHALT)
	if i % 2 == 0:
		_strip(i, Vector2(-0.08, 0.02), Vector2(0.08, 0.02), PAINT, false)
	if _road.kinds[i] == RoadShape.Kind.GROUND:
		# Edges reach down to the ground beside them.
		_strip(i, Vector2(HALF, 0.0), Vector2(HALF + 1.0, -0.6), SHOULDER)
		_strip(i, Vector2(-HALF - 1.0, -0.6), Vector2(-HALF, 0.0), SHOULDER)


func _bridge(i: int) -> void:
	var out: float = HALF + PARAPET.x
	_strip(i, Vector2(out, -DECK), Vector2(-out, -DECK), CONCRETE)
	for side: float in [-1.0, 1.0]:
		_strip(i, Vector2(side * out, PARAPET.y), Vector2(side * out, -DECK), CONCRETE)
		_strip(i, Vector2(side * HALF, 0.0), Vector2(side * HALF, PARAPET.y), CONCRETE)
		_strip(i, Vector2(side * HALF, PARAPET.y), Vector2(side * out, PARAPET.y), CONCRETE)
	var top: Vector3 = _road.points[i] + Vector3.DOWN * DECK
	var tall: float = top.y - _road.ground[i] + 4.0
	if i % PIER_EVERY == 0 and tall > 5.5:
		_box(top + Vector3.DOWN * tall * 0.5, _sides[i], Vector3(5.0, tall, 1.2), CONCRETE)


func _tunnel(i: int) -> void:
	var half: float = RoadNet.BORE_HALF
	var high: float = RoadNet.BORE_HEIGHT
	_strip(i, Vector2(HALF, 0.0), Vector2(half, 0.0), LINING)
	_strip(i, Vector2(-half, 0.0), Vector2(-HALF, 0.0), LINING)
	_strip(i, Vector2(half, 0.0), Vector2(half, high), LINING)
	_strip(i, Vector2(-half, high), Vector2(-half, 0.0), LINING)
	_strip(i, Vector2(half, high), Vector2(-half, high), LINING)
	if _road.kinds[maxi(i - 1, 0)] != RoadShape.Kind.TUNNEL:
		_portal(i)
	if _road.kinds[i + 1] != RoadShape.Kind.TUNNEL:
		_portal(i + 1)


## A wall with an opening, standing where the hillside was cut away.
func _portal(i: int) -> void:
	var at: Vector3 = _road.points[i]
	var half: float = RoadNet.BORE_HALF
	var high: float = RoadNet.BORE_HEIGHT
	for side: float in [-1.0, 1.0]:
		var middle: Vector3 = at + _sides[i] * side * (half + 7.0) + Vector3.UP * 5.0
		_box(middle, _sides[i], Vector3(14.0, 18.0, 1.5), CONCRETE)
	_box(at + Vector3.UP * (high + 4.0), _sides[i], Vector3(half * 2.0, 8.0, 1.5), CONCRETE)


## A flat strip along one stretch. Its two edges are given as distance to the right and up.
func _strip(i: int, left: Vector2, right: Vector2, color: Color, solid: bool = true) -> void:
	var a: Vector3 = _road.points[i] + _sides[i] * left.x + Vector3.UP * left.y
	var b: Vector3 = _road.points[i] + _sides[i] * right.x + Vector3.UP * right.y
	var c: Vector3 = _road.points[i + 1] + _sides[i + 1] * right.x + Vector3.UP * right.y
	var d: Vector3 = _road.points[i + 1] + _sides[i + 1] * left.x + Vector3.UP * left.y
	_quad(a, d, c, b, color, solid)


func _quad(
	a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color, solid: bool = true
) -> void:
	var corners: PackedVector3Array = [a, b, c, a, c, d]
	var normal: Vector3 = (c - a).cross(b - a).normalized()
	_vertices.append_array(corners)
	for i: int in 6:
		_normals.append(normal)
		_colors.append(color)
	if solid:
		faces.append_array(corners)


func _box(middle: Vector3, side: Vector3, size: Vector3, color: Color) -> void:
	var x: Vector3 = side * size.x * 0.5
	var y: Vector3 = Vector3.UP * size.y * 0.5
	var z: Vector3 = side.cross(Vector3.UP) * size.z * 0.5
	for axes: Array in [[x, y, z], [y, z, x], [z, x, y]]:
		for way: float in [-1.0, 1.0]:
			var out: Vector3 = middle + axes[0] * way
			var u: Vector3 = axes[1] * way
			var v: Vector3 = axes[2]
			_quad(out - u - v, out - u + v, out + u + v, out + u - v, color)
