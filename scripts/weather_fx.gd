class_name WeatherFx
extends Node3D
## Rain, blown dust, the earth a burst throws up and the smoke off a damaged truck, all made from
## particles and pictures built here.

const RAIN_DROPS: int = 5000
const DUST_MOTES: int = 260
const BOX: float = 18.0
const EARTH: Color = Color(0.42, 0.33, 0.23, 0.75)
const ROAD_DUST: Color = Color(0.62, 0.52, 0.38, 0.35)
const SMOKE: Color = Color(0.07, 0.07, 0.07, 0.75)
static var _cloud_materials: Dictionary[Color, ShaderMaterial] = {}

var _air: Atmosphere
var _rain: GPUParticles3D
var _dust: GPUParticles3D
var _hiss: AudioStreamPlayer
var _soft: GradientTexture2D
var _wait: float = 0.0


func _init(air: Atmosphere) -> void:
	_air = air
	name = "Weather"
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		set_process(false)
		return
	_soft = _blob()
	_rain = _falling(RAIN_DROPS, 0.9, Vector2(0.012, 0.55), Color(0.75, 0.8, 0.9, 0.38), null)
	_dust = _falling(DUST_MOTES, 4.0, Vector2(3.2, 2.2), Color(0.7, 0.58, 0.4, 0.14), _soft)
	_hiss = AudioStreamPlayer.new()
	_hiss.stream = _shower()
	add_child(_hiss)


func _process(delta: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	var eye: Vector3 = camera.global_position
	var roofed: bool = _roofed(eye)
	var rain: float = _air.rain
	_rain.emitting = rain > 0.0 and not roofed
	_rain.amount_ratio = rain
	_dust.emitting = _air.dust > 0.0 and not roofed
	_dust.amount_ratio = _air.dust
	var wind: Vector3 = _air.wind
	_blow(_rain, eye + Vector3.UP * 9.0 - wind * 0.4, Vector3(wind.x * 0.6, -17.0, wind.z * 0.6))
	_blow(_dust, eye - wind * 1.5, wind * 0.8 + Vector3.UP * 0.1)
	if rain > 0.0 and not _hiss.playing:
		_hiss.play()
	elif rain == 0.0:
		_hiss.stop()
	_hiss.volume_db = linear_to_db(maxf(rain, 0.01)) - (26.0 if roofed else 16.0)
	_trail(delta)


## Earth thrown up by a burst, or a cough of smoke, of about `size` metres.
func puff(at: Vector3, size: float, color: Color = EARTH, rise: float = 5.0) -> void:
	if not is_processing():
		return
	var cloud := GPUParticles3D.new()
	var motion := ParticleProcessMaterial.new()
	motion.direction = Vector3.UP
	motion.spread = 65.0
	motion.initial_velocity_min = rise * 0.25
	motion.initial_velocity_max = rise
	motion.gravity = Vector3(_air.wind.x * 0.4, -rise * 0.55, _air.wind.z * 0.4)
	motion.damping_min = 1.0
	motion.damping_max = 3.0
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	motion.emission_sphere_radius = size * 0.25
	motion.scale_min = 0.5
	motion.scale_max = 1.4
	motion.color_ramp = _fade()
	cloud.process_material = motion
	cloud.draw_pass_1 = _cloud_sheet(Vector2.ONE * size, color)
	cloud.amount = 28
	cloud.lifetime = 2.6
	cloud.one_shot = true
	cloud.explosiveness = 0.92
	# Rain soon beats dust out of the air.
	cloud.amount_ratio = 1.0 - _air.rain * 0.6 if color != SMOKE else 1.0
	add_child(cloud)
	cloud.global_position = at
	cloud.finished.connect(cloud.queue_free)
	cloud.emitting = true


## Damaged trucks smoke, and moving ones raise dust on dry ground.
func _trail(delta: float) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = 0.25
	for node: Node in get_tree().get_nodes_in_group(Truck.GROUP):
		var truck: Truck = node as Truck
		if truck.integrity < Truck.HURT_BELOW:
			var size: float = 2.2 if truck.knocked_out() else 1.0
			puff(truck.to_global(Vector3(0.0, 2.0, -2.8)), size, SMOKE, 2.5)
		if _air.rain == 0.0 and not truck.freeze and absf(truck.speed()) > 4.0:
			puff(truck.to_global(Vector3(0.0, 0.3, 4.2)), 2.0, ROAD_DUST, 1.5)


func _roofed(eye: Vector3) -> bool:
	var up := PhysicsRayQueryParameters3D.create(eye, eye + Vector3.UP * 12.0, 1)
	return not get_world_3d().direct_space_state.intersect_ray(up).is_empty()


func _falling(
	count: int, life: float, size: Vector2, color: Color, picture: Texture2D
) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	var motion := ParticleProcessMaterial.new()
	motion.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	motion.emission_box_extents = Vector3(BOX, 2.0 if picture == null else 5.0, BOX)
	motion.gravity = Vector3.ZERO
	motion.spread = 1.0
	particles.process_material = motion
	particles.draw_pass_1 = (
		_cloud_sheet(size, color) if picture != null else _sheet(size, color, picture, false)
	)
	particles.amount = count
	particles.lifetime = life
	particles.preprocess = life
	particles.emitting = false
	particles.visibility_aabb = AABB(Vector3.ONE * -60.0, Vector3.ONE * 120.0)
	add_child(particles)
	return particles


func _blow(particles: GPUParticles3D, at: Vector3, velocity: Vector3) -> void:
	particles.global_position = at
	var motion: ParticleProcessMaterial = particles.process_material
	motion.direction = velocity.normalized() if velocity.length() > 0.01 else Vector3.DOWN
	motion.initial_velocity_min = velocity.length() * 0.85
	motion.initial_velocity_max = velocity.length() * 1.15


static func _sheet(size: Vector2, color: Color, picture: Texture2D, round_on: bool) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = size
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = color
	material.albedo_texture = picture
	material.vertex_color_use_as_albedo = true
	material.billboard_mode = (
		BaseMaterial3D.BILLBOARD_PARTICLES if round_on else BaseMaterial3D.BILLBOARD_FIXED_Y
	)
	material.particles_anim_h_frames = 1
	material.particles_anim_v_frames = 1
	material.billboard_keep_scale = true
	quad.material = material
	return quad


static func _cloud_sheet(size: Vector2, color: Color) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = size
	if not _cloud_materials.has(color):
		var material := ShaderMaterial.new()
		material.shader = load("res://assets/shaders/smoke.gdshader")
		material.set_shader_parameter("tint", color)
		_cloud_materials[color] = material
	quad.material = _cloud_materials[color]
	return quad


## A soft round dab.
static func _blob() -> GradientTexture2D:
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.55, 1.0])
	ramp.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.5), Color(1, 1, 1, 0.0)])
	var picture := GradientTexture2D.new()
	picture.gradient = ramp
	picture.fill = GradientTexture2D.FILL_RADIAL
	picture.fill_from = Vector2(0.5, 0.5)
	picture.fill_to = Vector2(1.0, 0.5)
	return picture


static func _fade() -> GradientTexture1D:
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([Color.WHITE, Color(1, 1, 1, 0.0)])
	var picture := GradientTexture1D.new()
	picture.gradient = ramp
	return picture


## A second of filtered noise that loops as steady rain.
static func _shower() -> AudioStreamWAV:
	var sound: AudioStreamWAV = CombatAudio._noise(1.0, 0.0)
	sound.loop_mode = AudioStreamWAV.LOOP_FORWARD
	sound.loop_end = sound.data.size() / 2
	return sound
