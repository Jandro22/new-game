class_name SkyClock
extends RefCounted
## Turns the campaign's clock into weather, the sun's place and the sound of far fighting.

## The hour at the campaign's first moment, as `Passage.clock` shows it.
const START_HOUR: float = 6.0
const PERIOD: float = 2.0
## Other fights beyond this many metres cannot be heard at all.
const HEARING: float = 15000.0

var _wait: float = 0.0


static func hour_of(seconds: float) -> float:
	return fposmod(START_HOUR + seconds / 3600.0, 24.0)


func update(
	delta: float,
	war: War,
	projectiles: ProjectileWorld,
	root: Node,
	at: Vector2,
	altitude: float,
	wetness: float
) -> void:
	_wait -= delta
	if _wait > 0.0:
		return
	_wait = PERIOD
	var air: Atmosphere = projectiles.atmosphere
	air.set_conditions(war._rng.seed, START_HOUR + war.now / 3600.0, altitude, wetness)
	RenderingServer.global_shader_parameter_set(&"rain_wetness", clampf(air.rain, 0.0, 1.0))
	RenderingServer.global_shader_parameter_set(&"wind_vec", air.wind)
	_light(root, air)
	var fights: PackedVector3Array = []
	for operation: Battle in war.operations.values():
		if operation.phase != Battle.Phase.FIGHT:
			continue
		var offset: Vector2 = war.net.nodes[operation.node].at - at
		if offset.length() > 250.0 and offset.length() < HEARING:
			fights.append(Vector3(offset.x, 0.0, offset.y))
	projectiles.audio.distant_fights = fights


static func reset_weather() -> void:
	RenderingServer.global_shader_parameter_set(&"rain_wetness", 0.0)
	RenderingServer.global_shader_parameter_set(&"wind_vec", Vector3.ZERO)


static func _light(root: Node, air: Atmosphere) -> void:
	var sun: DirectionalLight3D = root.get_node_or_null("Sun") as DirectionalLight3D
	var world: WorldEnvironment = root.get_node_or_null("World") as WorldEnvironment
	if sun == null or world == null:
		return
	var day: float = air.daylight()
	var arc: float = clampf((air.hour - 4.5) / 16.0, 0.0, 1.0)
	sun.rotation_degrees = Vector3(-8.0 - sin(arc * PI) * 52.0, lerpf(-95.0, 95.0, arc), 0.0)
	# Rain hides the sun and fills the shadows from the whole sky; dust does so by half.
	var overcast: float = maxf(clampf(air.rain / 0.3, 0.0, 1.0), air.dust * 0.5)
	sun.light_energy = lerpf(0.06, lerpf(3.6, 1.0 - air.rain * 0.4, overcast), day)
	sun.light_color = Color(0.55, 0.65, 0.9).lerp(Color(1.0, 0.93, 0.8), day)
	var bounce: DirectionalLight3D = root.get_node_or_null("Bounce") as DirectionalLight3D
	if bounce != null:
		bounce.light_energy = lerpf(0.02, 0.24, day) * (1.0 - overcast * 0.3)
	var environment: Environment = world.environment
	environment.background_energy_multiplier = lerpf(0.04, 1.0, day) * (1.0 - air.rain * 0.45)
	environment.fog_light_color = Color(0.84, 0.80, 0.72).lerp(Color(0.55, 0.6, 0.66), air.rain)
	environment.fog_light_color = environment.fog_light_color.lerp(Color(0.76, 0.6, 0.4), air.dust)
	environment.ambient_light_energy = lerpf(0.18, lerpf(0.42, 0.8, overcast), day)
	var sky := environment.sky.sky_material as PhysicalSkyMaterial
	if sky != null:
		sky.turbidity = lerpf(lerpf(6.0, 24.0, air.rain), 18.0, air.dust)
		sky.rayleigh_coefficient = lerpf(2.0, 0.6, overcast)
		sky.mie_coefficient = lerpf(0.005, 0.03, maxf(overcast, air.dust))
		var ground: Color = Color(0.22, 0.19, 0.13).lerp(Color(0.16, 0.17, 0.18), air.rain)
		sky.ground_color = ground.lerp(Color(0.42, 0.3, 0.17), air.dust)
	# Haze thickens as the weather closes in.
	environment.fog_density = 0.00009 + maxf(400.0 - air.visibility, 0.0) * 0.000012 * day
	# Campaign coordinates are relative to the deployment site's elevation.
	if root is CampaignWorld:
		environment.fog_height = 40.0 - root._datum
	var dawn: float = 1.0 - smoothstep(0.0, 2.0, absf(air.hour - 6.0))
	environment.fog_height_density = 0.00015 + 0.00025 * maxf(dawn, air.rain)
