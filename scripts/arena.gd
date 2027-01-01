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

var player: Player
var projectiles: ProjectileWorld

## Where static blocks are added.
var _solids: Node3D = self


func _init(existing_player: Player = null, existing_projectiles: ProjectileWorld = null) -> void:
	player = existing_player if existing_player != null else Player.new()
	projectiles = existing_projectiles if existing_projectiles != null else ProjectileWorld.new()


func _ready() -> void:
	if not get_parent() is CampaignWorld:
		SkyClock.reset_weather()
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
	hud.diagnostics = self is TestRange
	hud.campaign_controls = self is CampaignWorld
	projectiles.audio.listener = player
	add_child(hud)


func _build() -> void:
	pass


func _build_environment() -> void:
	var sky: Sky = Sky.new()
	# Drawn from the sun itself, so sky and reflections follow it round the day.
	sky.sky_material = PhysicalSkyMaterial.new()
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_AGX
	environment.tonemap_exposure = 1.0
	environment.ambient_light_energy = 0.42
	environment.ssao_enabled = true
	environment.ssr_enabled = RenderingServer.get_current_rendering_method() == "forward_plus"
	# Wide enough to darken where walls meet.
	environment.ssao_radius = 1.6
	environment.ssao_intensity = 1.45
	environment.ssao_power = 1.5
	environment.ssao_light_affect = 0.25
	environment.ssil_enabled = false
	environment.glow_enabled = true
	environment.glow_intensity = 0.35
	environment.fog_enabled = true
	environment.volumetric_fog_enabled = false
	environment.fog_aerial_perspective = 0.95
	environment.fog_height = 40.0
	environment.fog_height_density = 0.00015
	environment.fog_light_color = Color(0.62, 0.68, 0.74)
	environment.fog_density = 0.0009
	environment.fog_sky_affect = 0.15
	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.1
	environment.adjustment_saturation = 0.88
	var world: WorldEnvironment = WorldEnvironment.new()
	world.name = "World"
	world.environment = environment
	add_child(world)
	var sun: DirectionalLight3D = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48.0, -35.0, 0.0)
	sun.shadow_enabled = true
	sun.light_color = Color(1.0, 0.94, 0.84)
	sun.light_energy = 3.4
	sun.light_angular_distance = 0.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_blend_splits = true
	sun.directional_shadow_split_1 = 0.05
	sun.directional_shadow_split_2 = 0.16
	sun.directional_shadow_split_3 = 0.42
	sun.directional_shadow_fade_start = 0.85
	sun.directional_shadow_max_distance = 220.0
	add_child(sun)
	# Light thrown back up by the ground, in place of real global illumination.
	var bounce: DirectionalLight3D = DirectionalLight3D.new()
	bounce.name = "Bounce"
	bounce.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	bounce.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	bounce.light_specular = 0.0
	bounce.light_color = Color(0.72, 0.62, 0.44)
	bounce.light_energy = 0.24
	add_child(bounce)


func _build_ground(size: Vector2, centre: Vector3 = Vector3.ZERO) -> void:
	var shader: Shader = Shader.new()
	shader.code = GRID_SHADER
	var material: ShaderMaterial = ShaderMaterial.new()
	material.shader = shader
	var ground: StaticBody3D = _block(
		"Ground", Vector3(size.x, 1.0, size.y), centre + Vector3.DOWN * 0.5
	)
	var paving: Material = material
	# The test range keeps its metre grid for judging distances.
	if not self is TestRange:
		paving = Surfaces.structure("sandy_gravel_02", 3.0, Color(0.72, 0.76, 0.8), false)
	(ground.get_child(0) as MeshInstance3D).material_override = paving


## A slope rising from `foot`: toward -Z, or turned from there in quarters.
func _ramp(
	node_name: String,
	foot: Vector3,
	run: float,
	rise: float,
	color: Color,
	turn: int = 0,
	width: float = 4.0,
	yaw_rad: float = NAN
) -> StaticBody3D:
	var angle: float = atan2(rise, run)
	var thickness: float = 0.4
	# Placed so the top surface, not the middle of the slab, starts at the foot.
	var center: Vector3 = Vector3(0.0, rise * 0.5, -run * 0.5)
	center -= Vector3(0.0, cos(angle), sin(angle)) * thickness * 0.5
	var facing_yaw: float = turn * PI * 0.5 if is_nan(yaw_rad) else yaw_rad
	var facing: Basis = Basis(Vector3.UP, facing_yaw)
	var size: Vector3 = Vector3(width, thickness, Vector2(run, rise).length())
	var body: StaticBody3D = _block(node_name, size, foot + facing * center, color)
	body.rotation = Vector3(angle, facing_yaw, 0.0)
	return body


## Places every module of a layout, and offers its cover to `cover`.
func _build_layout(layout: Layout, kit: Kit, cover: CoverField) -> void:
	var slope_color: Color = Color(0.45, 0.5, 0.58)
	for i: int in layout.placements.size():
		var placement: Layout.Placement = layout.placements[i]
		for piece: Kit.Piece in placement.pieces(kit):
			var node_name: String = "%s%d_%s" % [placement.module, i, piece.name]
			if piece.ramp:
				var slope: StaticBody3D = _ramp(
					node_name,
					piece.at,
					piece.size.z,
					piece.size.y,
					slope_color,
					piece.turn,
					piece.size.x,
					piece.yaw if piece.segment else NAN
				)
				slope.set_meta(&"material", piece.material)
				var run := Vector2(piece.size.z, piece.size.y).length()
				_dress(
					slope,
					Vector3(piece.size.x, 0.4, run),
					false,
					Surfaces.block(piece.material, 2.0)
				)
				continue
			var body := _cover(node_name, piece.size, piece.at, piece.material)
			body.rotation.y = piece.yaw
			SiteSkin.apply(placement.module, body, piece.size)
			if piece.cover:
				cover.add_wall(piece.at, piece.size, piece.yaw, piece.segment)


## A block bullets can treat as a material: wood, concrete or steel.
func _cover(node_name: String, size: Vector3, at: Vector3, material: StringName) -> StaticBody3D:
	var colors: Dictionary[StringName, Color] = {
		&"wood": Color(0.5, 0.36, 0.2),
		&"concrete": Color(0.6, 0.6, 0.58),
		&"steel": Color(0.22, 0.25, 0.3),
	}
	var body: StaticBody3D = _block(node_name, size, at, colors[material])
	body.set_meta(&"material", material)
	# Layouts stand on a floor at zero, and only what reaches it takes on the ground's damp.
	var grounded: bool = at.y - size.y * 0.5 < 0.6
	_dress(body, size, grounded, Surfaces.block(material, size.y))
	return body


static func _dress(body: Node3D, size: Vector3, grounded: bool, material: Material) -> void:
	var visual := body.get_child(0) as MeshInstance3D
	visual.mesh = ChamferBox.mesh(size, grounded)
	visual.material_override = material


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
