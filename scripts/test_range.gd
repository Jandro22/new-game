class_name TestRange
extends Node3D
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
const GRID_SHADER: String = """
shader_type spatial;
varying vec3 world;
void vertex() { world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 cell = abs(fract(world.xz - 0.5) - 0.5) / fwidth(world.xz);
	float line = 1.0 - min(min(cell.x, cell.y), 1.0);
	ALBEDO = mix(vec3(0.24, 0.25, 0.24), vec3(0.34), line);
	ROUGHNESS = 0.95;
}
"""

var player: Player = Player.new()
var projectiles: ProjectileWorld = ProjectileWorld.new()
var targets: Array[StaticBody3D] = []
## The current soldier at each gallery post, by name.
var soldiers: Dictionary[String, Soldier] = {}


func _ready() -> void:
	_build_environment()
	_build_ground()
	_build_targets()
	_build_course()
	_build_crates()
	_build_gallery()
	projectiles.name = "Projectiles"
	add_child(projectiles)
	projectiles.impacted.connect(_on_impact)
	player.name = "Player"
	player.projectiles = projectiles
	add_child(player)
	var hud: Hud = Hud.new()
	hud.name = "Hud"
	hud.setup(player, projectiles)
	add_child(hud)


func _build_environment() -> void:
	var sky: Sky = Sky.new()
	sky.sky_material = ProceduralSkyMaterial.new()
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.ssao_enabled = true
	var world: WorldEnvironment = WorldEnvironment.new()
	world.name = "World"
	world.environment = environment
	add_child(world)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 120.0
	add_child(sun)


func _build_ground() -> void:
	var shader: Shader = Shader.new()
	shader.code = GRID_SHADER
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = shader
	var ground: StaticBody3D = _block(
		"Ground", Vector3(200.0, 1.0, 500.0), Vector3(0.0, -0.5, -180.0)
	)
	(ground.get_child(0) as MeshInstance3D).material_override = material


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


func _cover(node_name: String, size: Vector3, at: Vector3, material: StringName) -> StaticBody3D:
	var colors: Dictionary[StringName, Color] = {
		&"wood": Color(0.5, 0.36, 0.2),
		&"concrete": Color(0.6, 0.6, 0.58),
		&"steel": Color(0.22, 0.25, 0.3),
	}
	var body: StaticBody3D = _block(node_name, size, at, colors[material])
	body.set_meta(&"material", material)
	return body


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


func _block(
	node_name: String, size: Vector3, at: Vector3, color: Color = Color(0.4, 0.4, 0.4)
) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = at
	_add_box(body, size, color)
	add_child(body)
	return body


static func _add_box(body: PhysicsBody3D, size: Vector3, color: Color) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	mesh.material = material
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.name = "Mesh"
	visual.mesh = mesh
	body.add_child(visual)
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.name = "Shape"
	collider.shape = shape
	body.add_child(collider)


func _on_impact(hit: ProjectileWorld.Impact) -> void:
	var plate: StaticBody3D = hit.collider as StaticBody3D
	if plate == null or not targets.has(plate):
		return
	var mesh: MeshInstance3D = plate.get_node("Mesh") as MeshInstance3D
	var material: StandardMaterial3D = (mesh.mesh as BoxMesh).material as StandardMaterial3D
	var base: Color = Color(0.85, 0.35, 0.1)
	material.albedo_color = Color.WHITE
	create_tween().tween_property(material, "albedo_color", base, 0.25)
