class_name ChamferBox
extends RefCounted
## A box with its edges taken off, so that they catch the light. UV2 carries metres above the foot
## and below the top, for weathering; a piece that does not stand on the ground has no foot.

const BEVEL: float = 0.04
const NO_FOOT: float = 100.0

static var _made: Dictionary[Vector4, ArrayMesh] = {}


static func mesh(size: Vector3, grounded: bool = false) -> ArrayMesh:
	var key := Vector4(size.x, size.y, size.z, 1.0 if grounded else 0.0)
	if not _made.has(key):
		_made[key] = _build(size, grounded)
	return _made[key]


static func _build(size: Vector3, grounded: bool) -> ArrayMesh:
	var half: Vector3 = size * 0.5
	var cut: float = minf(BEVEL, minf(size.x, minf(size.y, size.z)) * 0.2)
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var heights := PackedVector2Array()
	# Each corner gives one point to each of the three faces that meet there.
	for corner: int in 8:
		var sign_of := Vector3(
			1.0 if corner & 1 else -1.0, 1.0 if corner & 2 else -1.0, 1.0 if corner & 4 else -1.0
		)
		for axis: int in 3:
			var at: Vector3 = (half - Vector3.ONE * cut) * sign_of
			at[axis] = half[axis] * sign_of[axis]
			var normal := Vector3.ZERO
			normal[axis] = sign_of[axis]
			points.append(at)
			normals.append(normal)
			heights.append(Vector2(at.y + half.y if grounded else NO_FOOT, half.y - at.y))
	var indices := PackedInt32Array()
	for axis: int in 3:
		var a: int = 1 << ((axis + 1) % 3)
		var b: int = 1 << ((axis + 2) % 3)
		for end: int in [0, 1 << axis]:
			# The face.
			_quad(indices, points, [end, end + a, end + a + b, end + b], [axis, axis, axis, axis])
		# The four edges that run along this axis.
		var along: int = 1 << axis
		for first: int in [0, a]:
			for second: int in [0, b]:
				var low: int = first + second
				var one: int = (axis + 1) % 3
				var two: int = (axis + 2) % 3
				_quad(indices, points, [low, low + along, low + along, low], [one, one, two, two])
	for corner: int in 8:
		_triangle(indices, points, corner * 3, corner * 3 + 1, corner * 3 + 2)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV2] = heights
	arrays[Mesh.ARRAY_INDEX] = indices
	var built := ArrayMesh.new()
	built.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return built


static func _quad(
	indices: PackedInt32Array, points: PackedVector3Array, corners: Array, axes: Array
) -> void:
	var at: Array[int] = []
	for i: int in 4:
		at.append(int(corners[i]) * 3 + int(axes[i]))
	_triangle(indices, points, at[0], at[1], at[2])
	_triangle(indices, points, at[0], at[2], at[3])


## Wound to face out from the middle of the box.
static func _triangle(
	indices: PackedInt32Array, points: PackedVector3Array, a: int, b: int, c: int
) -> void:
	var turn: Vector3 = (points[b] - points[a]).cross(points[c] - points[a])
	if turn.dot(points[a] + points[b] + points[c]) > 0.0:
		indices.append_array([a, c, b])
	else:
		indices.append_array([a, b, c])
