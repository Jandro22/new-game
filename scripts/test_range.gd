class_name TestRange
extends Arena
## Grey-box range: targets at known distances ahead, a movement course to the right,
## loose crates and an armor gallery to the left. The player starts at the origin facing -Z.

const TARGET_DISTANCES: Array[int] = [25, 50, 100, 200, 300]
## Sideways offsets that keep every target and sign apart as seen from the firing line.
const TARGET_OFFSETS: Array[float] = [-6.0, -5.0, 0.0, 14.0, 42.0]
## name, position, wears armor
const GALLERY: Array[Array] = [
	["Bare", Vector3(-10.0, 0.0, -18.0), false],
	["Armored", Vector3(-13.0, 0.0, -18.0), true],
	["BehindWood", Vector3(-16.0, 0.0, -18.0), false],
	["BehindConcrete", Vector3(-19.0, 0.0, -18.0), false],
]
const RESPAWN_TIME: float = 6.0

var targets: Array[StaticBody3D] = []
## The current soldier at each gallery post, by name.
var soldiers: Dictionary[String, Soldier] = {}


func _build() -> void:
	_build_ground(Vector2(200.0, 500.0), Vector3(0.0, 0.0, -180.0))
	_build_targets()
	_build_course()
	_build_crates()
	_build_gallery()
	projectiles.impacted.connect(_on_impact)


func _build_targets() -> void:
	for i: int in TARGET_DISTANCES.size():
		var distance: int = TARGET_DISTANCES[i]
		var x: float = TARGET_OFFSETS[i]
		var plate: StaticBody3D = _block(
			"Target%d" % distance,
			Vector3(1.0, 1.0, 0.1),
			Vector3(x, 1.65, -distance),
			Color(0.85, 0.35, 0.1)
		)
		targets.append(plate)
		_block("Post%d" % distance, Vector3(0.1, 1.15, 0.1), Vector3(x, 0.575, -distance))
		var label: Label3D = Label3D.new()
		label.name = "Label%d" % distance
		label.text = "%d m" % distance
		label.font_size = 64
		label.outline_size = 16
		# Bigger text farther out, so every sign reads from the firing line.
		label.pixel_size = 0.0006 * distance
		label.position = Vector3(x, 2.4 + distance * (0.015 + 0.035 * maxi(i - 2, 0)), -distance)
		add_child(label)


func _build_course() -> void:
	var color: Color = Color(0.45, 0.5, 0.58)
	# Ramp up to a deck, and a long ramp back down for slides.
	_ramp("RampUp", Vector3(12.0, 0.0, -2.0), 8.0, 3.0, color)
	_block("Deck", Vector3(4.0, 0.4, 5.0), Vector3(12.0, 2.8, -12.5), color)
	var down: StaticBody3D = _ramp("RampDown", Vector3(12.0, 0.0, -31.0), 16.0, 3.0, color)
	down.rotation.y = PI
	down.position = Vector3(12.0, 0.0, -31.0) + Vector3(0.0, down.position.y, 8.0)
	for i: int in 3:
		var height: float = 0.4 + i * 0.35
		_block(
			"Hurdle%d" % i,
			Vector3(4.0, height, 0.5),
			Vector3(19.0, height * 0.5, -6.0 - i * 5.0),
			color
		)
	# Too low to walk under upright.
	_block("LowBeam", Vector3(4.0, 0.6, 3.0), Vector3(26.0, 1.65, -10.0), color)
	_block("LowWallLeft", Vector3(0.3, 1.95, 3.0), Vector3(23.85, 0.975, -10.0), color)
	_block("LowWallRight", Vector3(0.3, 1.95, 3.0), Vector3(28.15, 0.975, -10.0), color)


func _build_crates() -> void:
	for i: int in 6:
		var row: int = 0 if i < 3 else (1 if i < 5 else 2)
		var column: float = [0.0, 1.0, 2.0, 0.5, 1.5, 1.0][i]
		var crate: RigidBody3D = RigidBody3D.new()
		crate.name = "Crate%d" % i
		crate.mass = 8.0
		crate.position = Vector3(-9.0 + column * 0.82, 0.4 + row * 0.8, -3.0)
		_add_box(crate, Vector3(0.8, 0.8, 0.8), Color(0.55, 0.4, 0.22))
		crate.set_meta(&"material", &"wood")
		add_child(crate)


func _build_gallery() -> void:
	for row: Array in GALLERY:
		_spawn(row[0], row[1], row[2])
		_sign(row[0], row[1] + Vector3(0.0, 2.35, 0.0))
	_cover("WoodWall", Vector3(1.4, 2.0, 0.1), Vector3(-15.1, 1.0, -17.0), &"wood")
	_cover("ConcreteWall", Vector3(1.4, 2.0, 0.2), Vector3(-17.9, 1.0, -17.0), &"concrete")
	# Turned nearly edge-on to the firing line, so rounds glance off.
	var plate: StaticBody3D = _cover(
		"RicochetPlate", Vector3(3.0, 1.6, 0.012), Vector3(-7.0, 1.2, -22.0), &"steel"
	)
	plate.rotation.y = atan2(7.0, 22.0) + deg_to_rad(78.0)
	_sign("RicochetPlate", Vector3(-7.0, 2.4, -22.0))


func _spawn(post: String, at: Vector3, armored: bool) -> void:
	var soldier: Soldier = Soldier.new()
	soldier.name = post
	soldier.armored = armored
	soldier.position = at
	# Turn to face the firing line.
	soldier.rotation.y = atan2(-at.x, -at.z)
	soldier.died.connect(_on_soldier_died.bind(soldier, post, at, armored))
	add_child(soldier)
	soldiers[post] = soldier


func _on_soldier_died(soldier: Soldier, post: String, at: Vector3, armored: bool) -> void:
	var timer: Timer = Timer.new()
	timer.one_shot = true
	timer.wait_time = RESPAWN_TIME
	timer.autostart = true
	soldier.add_child(timer)
	timer.timeout.connect(
		func() -> void:
			remove_child(soldier)
			soldier.queue_free()
			_spawn(post, at, armored)
	)


func _sign(text: String, at: Vector3) -> void:
	var label: Label3D = Label3D.new()
	label.name = "Sign%s" % text
	label.text = text.capitalize()
	label.font_size = 64
	label.outline_size = 16
	label.pixel_size = 0.005
	label.position = at
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	add_child(label)


func _ramp(node_name: String, foot: Vector3, run: float, rise: float, color: Color) -> StaticBody3D:
	var length: float = Vector2(run, rise).length()
	var angle: float = atan2(rise, run)
	var thickness: float = 0.4
	var center: Vector3 = foot + Vector3(0.0, rise * 0.5, -run * 0.5)
	center -= Vector3(0.0, cos(angle), sin(angle)) * thickness * 0.5
	var body: StaticBody3D = _block(node_name, Vector3(4.0, thickness, length), center, color)
	body.rotation.x = angle
	return body


func _on_impact(hit: ProjectileWorld.Impact) -> void:
	var plate: StaticBody3D = hit.collider as StaticBody3D
	if plate == null or not targets.has(plate):
		return
	var mesh: MeshInstance3D = plate.get_node("Mesh") as MeshInstance3D
	var material: StandardMaterial3D = (mesh.mesh as BoxMesh).material as StandardMaterial3D
	var base: Color = Color(0.85, 0.35, 0.1)
	material.albedo_color = Color.WHITE
	create_tween().tween_property(material, "albedo_color", base, 0.25)
