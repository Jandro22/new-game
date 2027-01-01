class_name Arena
extends Node3D
## What every playable area shares: sky, ground grid, blocks, bullets, the player and the HUD.
## Subclasses lay out their area in _build().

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

## Where static blocks are added.
var _solids: Node3D = self


func _ready() -> void:
	_build_environment()
	projectiles.name = "Projectiles"
	add_child(projectiles)
	player.name = "Player"
	player.projectiles = projectiles
	_build()
	add_child(player)
	var hud: Hud = Hud.new()
	hud.name = "Hud"
	hud.setup(player, projectiles)
	add_child(hud)


func _build() -> void:
	pass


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


func _build_ground(size: Vector2, centre: Vector3 = Vector3.ZERO) -> void:
	var shader: Shader = Shader.new()
	shader.code = GRID_SHADER
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = shader
	var ground: StaticBody3D = _block(
		"Ground", Vector3(size.x, 1.0, size.y), centre + Vector3.DOWN * 0.5
	)
	(ground.get_child(0) as MeshInstance3D).material_override = material


## A slope rising from `foot` toward -Z, or toward +Z when `reverse` is set.
func _ramp(
	node_name: String,
	foot: Vector3,
	run: float,
	rise: float,
	color: Color,
	reverse: bool = false,
	width: float = 4.0
) -> StaticBody3D:
	var angle: float = atan2(rise, run)
	var thickness: float = 0.4
	var ahead: float = 1.0 if reverse else -1.0
	# Placed so the top surface, not the middle of the slab, starts at the foot.
	var center: Vector3 = foot + Vector3(0.0, rise * 0.5, ahead * run * 0.5)
	center -= Vector3(0.0, cos(angle), -ahead * sin(angle)) * thickness * 0.5
	var size: Vector3 = Vector3(width, thickness, Vector2(run, rise).length())
	var body: StaticBody3D = _block(node_name, size, center, color)
	body.rotation = Vector3(angle, PI if reverse else 0.0, 0.0)
	return body


## A block bullets can treat as a material: wood, concrete or steel.
func _cover(node_name: String, size: Vector3, at: Vector3, material: StringName) -> StaticBody3D:
	var colors: Dictionary[StringName, Color] = {
		&"wood": Color(0.5, 0.36, 0.2),
		&"concrete": Color(0.6, 0.6, 0.58),
		&"steel": Color(0.22, 0.25, 0.3),
	}
	var body: StaticBody3D = _block(node_name, size, at, colors[material])
	body.set_meta(&"material", material)
	return body


func _block(
	node_name: String, size: Vector3, at: Vector3, color: Color = Color(0.4, 0.4, 0.4)
) -> StaticBody3D:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = node_name
	body.position = at
	_add_box(body, size, color)
	_solids.add_child(body)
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
