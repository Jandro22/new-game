class_name Weapon
extends RefCounted
## A firearm's numbers and its firing state. Defaults describe an automatic rifle.

var muzzle_velocity: float = 850.0
var drag: float = 0.001
var bullet_mass: float = 0.004
var rounds_per_minute: float = 650.0
var magazine_size: int = 30
var reload_time: float = 2.2
var zero_distance: float = 100.0
var recoil_kick: float = 0.011
var hip_spread: float = 0.025
var aim_spread: float = 0.0008

var ammo: int = magazine_size
## Full magazines carried beyond the one loaded, or -1 for no limit.
var spares: int = -1
var reload_left: float = 0.0

var _cooldown: float = 0.0
var _zero: float = NAN


## Advances time. Returns true when a round leaves the barrel this tick.
func tick(delta: float, trigger: bool) -> bool:
	if reload_left > 0.0:
		reload_left = maxf(reload_left - delta, 0.0)
		if reload_left == 0.0:
			ammo = magazine_size
			spares = maxi(spares - 1, -1) if spares != -1 else -1
	_cooldown -= delta
	if not trigger or reload_left > 0.0:
		_cooldown = maxf(_cooldown, 0.0)
		return false
	if ammo == 0:
		start_reload()
		return false
	if _cooldown > 0.0:
		return false
	# Carrying the remainder keeps the true fire rate despite fixed ticks.
	_cooldown += 60.0 / rounds_per_minute
	ammo -= 1
	return true


func start_reload() -> void:
	if reload_left == 0.0 and ammo < magazine_size and spares != 0:
		reload_left = reload_time


## Nothing loaded and nothing to load.
func is_dry() -> bool:
	return ammo == 0 and spares == 0


## Cone half-angle in radians. `moving` runs from 0 (still) to 1 (sprint speed).
func spread(aiming: bool, moving: float, grounded: bool) -> float:
	var base: float = aim_spread if aiming else hip_spread
	return base * (1.0 + moving * 1.5) * (1.0 if grounded else 3.0)


func zero_angle() -> float:
	if is_nan(_zero):
		_zero = Ballistics.zero_angle(muzzle_velocity, drag, zero_distance)
	return _zero
