class_name AircraftModel
extends Node3D
## Placeholder airframes built from simple solids. Nose toward -Z, wheels on y = 0.
## Parts that turn are children named "Rotor" (about Y) or "Prop" (about Z).

const DARK := Color(0.1, 0.11, 0.12)

var kind: Aircraft.Kind
var _skin: Material
var _mark: Material
var _spinning: Array[Node3D] = []


func _init(of: Aircraft.Kind, faction: Color) -> void:
	kind = of
	name = Aircraft.NAMES[of].replace(" ", "")
	_skin = Surfaces.make("made_paint", 2.5, Color(0.36, 0.4, 0.42).lerp(faction, 0.12), true)
	_mark = Surfaces.make("made_paint", 2.5, faction, true)
	match of:
		Aircraft.Kind.TRANSPORT:
			_transport()
		Aircraft.Kind.FIGHTER:
			_fighter()
		Aircraft.Kind.ATTACK:
			_attack()
		Aircraft.Kind.BOMBER:
			_bomber()
		Aircraft.Kind.LIFT_HELI:
			_lift_heli()
		Aircraft.Kind.GUNSHIP:
			_gunship()
		Aircraft.Kind.DRONE:
			_drone()


## Turns rotors and propellers; only worth doing while they can be seen running.
func spin(delta: float) -> void:
	for part: Node3D in _spinning:
		if part.name.begins_with("Rotor"):
			part.rotate_y(delta * 23.0)
		else:
			part.rotate_z(delta * 31.0)


func _transport() -> void:
	# A deep hold, a high straight wing with four propellers and a tail raised for the ramp.
	_body(
		[[-14.0, 0.5, 2.6], [-11.5, 1.7, 3.0], [4.0, 1.9, 3.0], [9.0, 1.3, 3.8], [13.0, 0.35, 4.6]],
		_skin
	)
	_glass(Vector3(0.0, 4.1, -12.0), Vector3(2.4, 0.7, 1.6))
	_wing(Vector3(0.0, 4.9, -1.0), 32.0, 5.0, 2.4, 0.8)
	for x: float in [-9.5, -5.0, 5.0, 9.5]:
		_engine(Vector3(x, 4.5, -2.4), 0.6, 3.2, true)
	_fin(Vector3(0.0, 5.0, 10.0), 5.0, 4.2, 2.2, 3.0)
	_wing(Vector3(0.0, 5.0, 11.4), 12.0, 2.8, 1.4, 0.6)
	_gear([Vector3(0, 0, -10.0), Vector3(-2.0, 0, 1.0), Vector3(2.0, 0, 1.0)], 1.3, 0.6)


func _fighter() -> void:
	_body(
		[[-8.0, 0.05, 1.9], [-5.0, 0.6, 2.0], [0.0, 0.9, 2.0], [5.0, 0.85, 2.0], [7.0, 0.6, 2.0]],
		_skin
	)
	_glass(Vector3(0.0, 2.75, -3.6), Vector3(0.8, 0.7, 2.8))
	_wing(Vector3(0.0, 1.9, 1.2), 10.5, 5.2, 1.2, 3.4)
	_wing(Vector3(0.0, 2.0, 5.8), 5.6, 2.0, 0.7, 1.4)
	for x: float in [-1.0, 1.0]:
		_fin(Vector3(x, 2.4, 4.2), 2.6, 2.4, 1.0, 1.8, x * 0.28)
		_engine(Vector3(x * 0.75, 1.7, 5.4), 0.55, 3.4, false)
	_gear([Vector3(0, 0, -5.0), Vector3(-1.4, 0, 1.6), Vector3(1.4, 0, 1.6)], 1.2, 0.35)


func _attack() -> void:
	# Straight thick wing, engines high at the back, twin fins: built to loiter low.
	_body([[-7.5, 0.35, 2.0], [-5.5, 0.9, 2.1], [2.0, 0.85, 2.1], [6.5, 0.35, 2.4]], _skin)
	_glass(Vector3(0.0, 2.95, -4.4), Vector3(0.9, 0.8, 2.2))
	_wing(Vector3(0.0, 1.7, -0.2), 17.0, 3.0, 1.8, 0.4)
	for x: float in [-1.6, 1.6]:
		_engine(Vector3(x, 3.1, 2.6), 0.75, 3.4, false)
		_fin(Vector3(x * 1.7, 2.6, 5.4), 2.6, 1.9, 1.2, 0.7)
	_wing(Vector3(0.0, 2.5, 5.8), 5.8, 1.7, 1.4, 0.1)
	_gear([Vector3(0, 0, -5.4), Vector3(-2.6, 0, 0.4), Vector3(2.6, 0, 0.4)], 1.3, 0.4)


func _bomber() -> void:
	_body(
		[[-12.5, 0.2, 2.6], [-9.0, 1.3, 2.8], [3.0, 1.7, 2.8], [9.0, 1.0, 3.0], [12.0, 0.25, 3.2]],
		_skin
	)
	_glass(Vector3(0.0, 3.85, -9.2), Vector3(1.6, 0.7, 2.0))
	_wing(Vector3(0.0, 3.0, 0.0), 30.0, 8.0, 2.0, 7.0)
	for x: float in [-7.0, -4.0, 4.0, 7.0]:
		_engine(Vector3(x, 2.1, 0.4 + absf(x) * 0.4), 0.65, 3.8, false)
	_fin(Vector3(0.0, 4.2, 9.0), 4.6, 4.0, 1.6, 3.2)
	_wing(Vector3(0.0, 3.2, 10.4), 11.0, 3.0, 1.1, 2.2)
	_gear([Vector3(0, 0, -9.0), Vector3(-2.4, 0, 1.4), Vector3(2.4, 0, 1.4)], 1.4, 0.55)


func _lift_heli() -> void:
	_body([[-6.0, 0.5, 1.9], [-4.4, 1.35, 2.1], [2.0, 1.35, 2.1], [3.6, 0.7, 2.6]], _skin)
	_body([[3.2, 0.5, 2.9], [9.0, 0.22, 3.2]], _skin)
	_glass(Vector3(0.0, 2.7, -4.8), Vector3(2.0, 0.9, 1.4))
	_fin(Vector3(0.0, 3.2, 8.0), 2.0, 1.6, 0.8, 0.9)
	_rotor(Vector3(0.0, 4.4, -0.6), 8.0, 4)
	_tail_rotor(Vector3(0.45, 3.9, 8.8), 1.4)
	_skids(1.6, 5.0)


func _gunship() -> void:
	_body([[-6.2, 0.2, 1.6], [-4.0, 0.7, 2.0], [1.5, 0.75, 2.2], [3.2, 0.3, 2.5]], _skin)
	_body([[3.0, 0.3, 2.6], [8.4, 0.15, 2.8]], _skin)
	_glass(Vector3(0.0, 2.7, -3.9), Vector3(0.9, 0.8, 2.6))
	_wing(Vector3(0.0, 1.9, 0.2), 5.2, 1.3, 0.9, 0.2)
	for x: float in [-2.1, 2.1]:
		_tube(Vector3(x, 1.4, 0.0), 0.3, 2.0, _dark())
	_tube(Vector3(0.0, 0.9, -5.4), 0.08, 1.8, _dark())
	_fin(Vector3(0.0, 2.9, 7.4), 1.8, 1.4, 0.7, 0.9)
	_rotor(Vector3(0.0, 3.9, -0.4), 7.0, 5)
	_tail_rotor(Vector3(0.35, 3.4, 8.2), 1.2)
	_skids(1.2, 3.6)


func _drone() -> void:
	_body([[-3.6, 0.1, 1.2], [-2.6, 0.45, 1.35], [0.0, 0.3, 1.2], [3.2, 0.12, 1.2]], _skin)
	_wing(Vector3(0.0, 1.25, -0.2), 14.0, 1.1, 0.45, 0.2)
	for x: float in [-1.0, 1.0]:
		_fin(Vector3(x * 0.5, 1.2, 2.6), 1.1, 0.8, 0.4, 0.5, x * 0.7)
	_prop(Vector3(0.0, 1.2, 3.35), 0.8)
	_tube(Vector3(0.0, 0.8, -2.4), 0.22, 0.4, _dark())
	_gear([Vector3(0, 0, -2.4), Vector3(-0.9, 0, 0.5), Vector3(0.9, 0, 0.5)], 0.9, 0.2)


# Solids.


static func _dark() -> Material:
	return Surfaces.make("made_paint", 1.0, DARK, true)


func _add(mesh: Mesh, material: Material, at: Vector3, into: Node3D = self) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.position = at
	into.add_child(part)
	return part


## A fuselage through rings given as [z, radius, centre height].
func _body(rings: Array, material: Material) -> void:
	const SIDES: int = 10
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var loops: Array[PackedVector3Array] = []
	for ring: Array in rings:
		var loop := PackedVector3Array()
		for i: int in SIDES:
			var angle: float = i * TAU / SIDES
			loop.append(Vector3(cos(angle) * ring[1], ring[2] + sin(angle) * ring[1], ring[0]))
		loops.append(loop)
	for k: int in loops.size() - 1:
		for i: int in SIDES:
			var j: int = (i + 1) % SIDES
			_quad(tool, loops[k][i], loops[k + 1][i], loops[k + 1][j], loops[k][j])
	for i: int in range(1, SIDES - 1):
		_triangle(tool, loops[0][0], loops[0][i], loops[0][i + 1])
		var last: PackedVector3Array = loops[loops.size() - 1]
		_triangle(tool, last[0], last[i + 1], last[i])
	tool.generate_normals()
	_add(tool.commit(), material, Vector3.ZERO)


## A slab wing: `root` is its middle, `sweep` how far the tips sit behind it.
func _wing(root: Vector3, span: float, chord: float, tip: float, sweep: float) -> void:
	for side: float in [-1.0, 1.0]:
		var corners: Array[Vector3] = [
			Vector3(0.0, 0.0, -chord * 0.5),
			Vector3(side * span * 0.5, 0.0, -tip * 0.5 + sweep),
			Vector3(side * span * 0.5, 0.0, tip * 0.5 + sweep),
			Vector3(0.0, 0.0, chord * 0.5),
		]
		_slab(corners, Vector3.UP * 0.22, root)


## An upright tail surface, leaning outward by `lean` radians.
func _fin(foot: Vector3, high: float, chord: float, tip: float, sweep: float, lean := 0.0) -> void:
	var up := Vector3(sin(lean), cos(lean), 0.0) * high
	var corners: Array[Vector3] = [
		Vector3(0.0, 0.0, -chord * 0.5),
		up + Vector3(0.0, 0.0, -tip * 0.5 + sweep),
		up + Vector3(0.0, 0.0, tip * 0.5 + sweep),
		Vector3(0.0, 0.0, chord * 0.5),
	]
	_slab(corners, Vector3.RIGHT * 0.2, foot, _mark)


func _slab(corners: Array[Vector3], thick: Vector3, at: Vector3, material: Material = null) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var low: Array[Vector3] = []
	var high: Array[Vector3] = []
	for corner: Vector3 in corners:
		low.append(corner - thick * 0.5)
		high.append(corner + thick * 0.5)
	_quad(tool, high[0], high[1], high[2], high[3])
	_quad(tool, low[3], low[2], low[1], low[0])
	for i: int in 4:
		var j: int = (i + 1) % 4
		_quad(tool, low[i], low[j], high[j], high[i])
	tool.generate_normals()
	var part: MeshInstance3D = _add(tool.commit(), material if material != null else _skin, at)
	# Mirrored halves wind the other way; draw both faces rather than sort them out.
	var both: Material = part.material_override.duplicate()
	(both as BaseMaterial3D).cull_mode = BaseMaterial3D.CULL_DISABLED
	part.material_override = both


func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_triangle(tool, a, b, c)
	_triangle(tool, a, c, d)


func _triangle(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	tool.set_smooth_group(-1)
	for point: Vector3 in [a, b, c]:
		tool.add_vertex(point)


## A cylinder lying along Z.
func _tube(at: Vector3, radius: float, length: float, material: Material) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = length
	mesh.radial_segments = 10
	var part: MeshInstance3D = _add(mesh, material, at)
	part.rotation.x = PI * 0.5
	return part


func _engine(at: Vector3, radius: float, length: float, propeller: bool) -> void:
	_tube(at, radius, length, _skin)
	_tube(at + Vector3(0.0, 0.0, -length * 0.5), radius * 0.75, 0.1, _dark())
	if propeller:
		_prop(at + Vector3(0.0, 0.0, -length * 0.5 - 0.3), 1.9)


func _prop(at: Vector3, radius: float) -> void:
	var hub := Node3D.new()
	hub.name = "Prop%d" % _spinning.size()
	hub.position = at
	add_child(hub)
	for i: int in 2:
		var blade := BoxMesh.new()
		blade.size = Vector3(radius * 2.0, 0.22, 0.06)
		_add(blade, _dark(), Vector3.ZERO, hub).rotation.z = i * PI * 0.5
	_spinning.append(hub)


func _rotor(at: Vector3, radius: float, blades: int) -> void:
	_tube(at + Vector3.DOWN * 0.4, 0.25, 0.8, _dark()).rotation.x = 0.0
	var hub := Node3D.new()
	hub.name = "Rotor"
	hub.position = at
	add_child(hub)
	for i: int in blades:
		var blade := BoxMesh.new()
		blade.size = Vector3(radius, 0.07, 0.45)
		var turn: float = i * TAU / blades
		var out := Vector3(cos(turn), 0.0, -sin(turn)) * radius * 0.5
		_add(blade, _dark(), out, hub).rotation.y = turn
	_spinning.append(hub)


func _tail_rotor(at: Vector3, radius: float) -> void:
	var hub := Node3D.new()
	hub.position = at
	hub.rotation.y = PI * 0.5
	add_child(hub)
	var turning := Node3D.new()
	turning.name = "PropTail"
	hub.add_child(turning)
	for i: int in 2:
		var blade := BoxMesh.new()
		blade.size = Vector3(radius * 2.0, 0.18, 0.05)
		_add(blade, _dark(), Vector3.ZERO, turning).rotation.z = i * PI * 0.5
	_spinning.append(turning)


func _skids(wide: float, long: float) -> void:
	for x: float in [-wide, wide]:
		_tube(Vector3(x, 0.1, -0.6), 0.1, long, _dark())
		for z: float in [-long * 0.3, long * 0.2]:
			var strut := BoxMesh.new()
			strut.size = Vector3(0.1, 1.2, 0.12)
			_add(strut, _dark(), Vector3(x * 0.85, 0.65, z - 0.6)).rotation.z = signf(x) * 0.28


func _gear(wheels: Array, high: float, radius: float) -> void:
	for at: Vector3 in wheels:
		var strut := BoxMesh.new()
		strut.size = Vector3(0.18, high, 0.18)
		_add(strut, _dark(), at + Vector3.UP * (radius + high * 0.5))
		var wheel := CylinderMesh.new()
		wheel.top_radius = radius
		wheel.bottom_radius = radius
		wheel.height = radius * 0.9
		_add(wheel, _dark(), at + Vector3.UP * radius).rotation.z = PI * 0.5


func _glass(at: Vector3, size: Vector3) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.08, 0.14, 0.2)
	glass.metallic = 0.6
	glass.roughness = 0.08
	_add(mesh, glass, at).scale = size
