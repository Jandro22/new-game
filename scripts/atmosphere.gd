class_name Atmosphere
extends RefCounted
## The air over one battlefield: wind, thinning with height, the hour, haze, smoke and flares.

const SCALE_HEIGHT: float = 8400.0
const SMOKE_RADIUS: float = 5.0
const SMOKE_LIFE: float = 28.0
const SMOKE_BLOOM: float = 3.0
const FLARE_RADIUS: float = 45.0
const FLARE_LIFE: float = 30.0

var wind: Vector3 = Vector3.ZERO
## Air density relative to sea level; scales bullet drag.
var density: float = 1.0
var hour: float = 12.0
## How far an eye can make out a soldier, in metres.
var visibility: float = 400.0
## 0 to 1: how hard it rains, and how much dust the wind has up.
var rain: float = 0.0
var dust: float = 0.0
var smoke: Array[Dictionary] = []
var flares: Array[Dictionary] = []


## The same campaign moment and ground always give the same weather.
func set_conditions(
	campaign_seed: int, hours: float, altitude: float, wetness: float = 0.5
) -> void:
	var dice := RandomNumberGenerator.new()
	dice.seed = hash([campaign_seed, int(hours / 6.0)])
	var strength: float = dice.randf() * dice.randf() * 14.0
	var from: float = dice.randf() * TAU
	wind = Vector3(cos(from), 0.0, sin(from)) * strength
	density = exp(-maxf(altitude, 0.0) / SCALE_HEIGHT)
	hour = fposmod(hours, 24.0)
	var haze: float = dice.randf()
	var weather: float = 80.0 if haze < 0.08 else (180.0 if haze < 0.2 else 400.0)
	# Wet country gets rain; dry country with a wind gets dust.
	var roll: float = dice.randf()
	var heavy: float = dice.randf_range(0.3, 1.0)
	rain = heavy if roll < wetness * 0.45 else 0.0
	dust = clampf((strength - 3.0) / 8.0, 0.0, 1.0) if rain == 0.0 and wetness < 0.45 else 0.0
	visibility = minf(weather, lerpf(35.0, 400.0, daylight()))
	visibility = minf(visibility, minf(lerpf(400.0, 150.0, rain), lerpf(400.0, 90.0, dust)))


## 0 at night, 1 in full day, ramping through dawn and dusk.
func daylight() -> float:
	return clampf(minf(hour - 4.5, 20.5 - hour) / 1.5, 0.0, 1.0)


func add_smoke(at: Vector3) -> void:
	smoke.append({"at": at + Vector3.UP * 1.4, "age": 0.0})


func add_flare(at: Vector3) -> void:
	flares.append({"at": at, "age": 0.0})


func step(delta: float) -> void:
	for i: int in range(smoke.size() - 1, -1, -1):
		smoke[i].age += delta
		smoke[i].at += wind * delta * 0.12
		if smoke[i].age > SMOKE_LIFE:
			smoke.remove_at(i)
	for i: int in range(flares.size() - 1, -1, -1):
		flares[i].age += delta
		if flares[i].age > FLARE_LIFE:
			flares.remove_at(i)


func smoke_radius(cloud: Dictionary) -> float:
	var age: float = cloud.age
	return SMOKE_RADIUS * minf(age / SMOKE_BLOOM, 1.0) * minf((SMOKE_LIFE - age) / 5.0, 1.0)


## Whether one point can make out another through the haze and smoke. Walls are judged elsewhere.
func can_see(from: Vector3, to: Vector3) -> bool:
	for cloud: Dictionary in smoke:
		var at: Vector3 = cloud.at
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(at, from, to)
		if closest.distance_to(at) < smoke_radius(cloud):
			return false
	if from.distance_to(to) <= visibility:
		return true
	for flare: Dictionary in flares:
		if to.distance_to(flare.at) < FLARE_RADIUS:
			return true
	return false
