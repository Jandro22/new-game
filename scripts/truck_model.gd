class_name TruckModel
extends RefCounted
## Puts the M35A2 model over a Truck's boxes and wheels. Collisions and handling stay the truck's.

const MODEL: String = "res://assets/vehicles/m35a2.glb"
## The model is a little shorter than the truck's physics, and its axles sit elsewhere.
const STRETCH: float = 1.19
const SHIFT: float = 0.32
const HIDDEN: Array[String] = ["cargo_", "gear_", "steer_", "wheel"]
const WHEEL_CENTRE: Vector3 = Vector3(-1.005, 0.505, -2.44)


static func dress(truck: Truck) -> void:
	for child: Node in truck.get_children():
		if child is MeshInstance3D:
			(child as MeshInstance3D).hide()
	var body: Node3D = (load(MODEL) as PackedScene).instantiate()
	var tyre: MeshInstance3D = body.find_child("steer_l", true, false) as MeshInstance3D
	var wheel_mesh: Mesh = tyre.mesh
	for found: Node in body.find_children("*", "MeshInstance3D", true, false):
		var part := found as MeshInstance3D
		_paint(part)
		for prefix: String in HIDDEN:
			if String(part.name).begins_with(prefix):
				part.hide()
	body.scale = Vector3(1.0, 1.0, STRETCH)
	body.position.z = SHIFT
	truck.add_child(body)
	for side: float in [-1.0, 1.0]:
		var seat := MeshInstance3D.new()
		var bench := BoxMesh.new()
		bench.size = Vector3(0.48, 0.08, 4.1)
		bench.material = Surfaces.make("green_rough_planks", 1.1, Color(0.65, 0.58, 0.43), true)
		seat.mesh = bench
		seat.position = Vector3(side * 0.91, 1.84, 1.82)
		truck.add_child(seat)
	for wheel: Truck.Wheel in truck.wheels:
		for child: Node in wheel.visual.get_children():
			(child as Node3D).hide()
		var visual := MeshInstance3D.new()
		visual.mesh = wheel_mesh
		_paint(visual)
		var grow: float = Truck.WHEEL_RADIUS / WHEEL_CENTRE.y
		var turn := Basis.IDENTITY if wheel.at.x < 0.0 else Basis(Vector3.UP, PI)
		visual.transform = Transform3D(turn.scaled(Vector3.ONE * grow), Vector3.ZERO)
		visual.position = -(turn * (WHEEL_CENTRE * grow))
		wheel.visual.add_child(visual)


static func _paint(part: MeshInstance3D) -> void:
	for surface: int in part.mesh.get_surface_count():
		var source: Material = part.mesh.surface_get_material(surface)
		var named: String = source.resource_name if source != null else ""
		var material: Material = null
		match named:
			"paint":
				material = Surfaces.make("made_paint", 1.5, Color(0.27, 0.31, 0.17), true)
			"canvas":
				material = Surfaces.make("made_canvas", 0.6, Color(0.5, 0.48, 0.3), true)
			"rubber":
				material = Surfaces.make("made_rubber", 0.6, Color.WHITE, true)
			"wood":
				material = Surfaces.make("green_rough_planks", 1.1, Color(1.0, 0.85, 0.68), true)
			"steel", "dark":
				material = Surfaces.make("made_paint", 1.0, Color(0.09, 0.095, 0.085), true)
		if named == "glass":
			material = _glass()
		if material != null:
			part.set_surface_override_material(surface, material)


static func _glass() -> StandardMaterial3D:
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.55, 0.62, 0.62, 0.16)
	glass.roughness = 0.05
	return glass
