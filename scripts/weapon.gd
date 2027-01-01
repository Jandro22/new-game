class_name Weapon
extends RefCounted
## A firearm's numbers and its firing state. Defaults describe an automatic rifle.

enum Kind { RIFLE, LMG, DMR, SMG, PISTOL, LAUNCHER }
enum FireMode { SEMI, BURST, AUTO }

const NAMES: Array[String] = ["RIFLE", "LMG", "MARKSMAN", "SMG", "PISTOL", "AT LAUNCHER"]
const ZEROES: Array[float] = [50.0, 100.0, 200.0, 300.0, 400.0, 500.0]
## Heat lost a second, and the level an overheated gun must fall to before it fires again.
const COOLING: float = 0.11
const COOLED: float = 0.45
const JAM_CLEAR_TIME: float = 1.4
const PROFILES: Array[Dictionary] = [
	{},
	{
		"muzzle_velocity": 915.0,
		"rounds_per_minute": 750.0,
		"magazine_size": 100,
		"reload_time": 5.5,
		"recoil_kick": 0.014,
		"hip_spread": 0.045,
		"aim_spread": 0.0022,
		"burst": 9,
		"burst_pause": 0.45,
		"bot_spread": 1.35,
		"bot_rpm": 700.0,
		"suppression": 1.5,
		"heat_per_shot": 0.0085,
		"max_spares": 4,
		"reach": 400.0,
		"brace_bonus": 0.35,
		"optics": [45.0, 30.0]
	},
	{
		"muzzle_velocity": 800.0,
		"drag": 0.0007,
		"bullet_mass": 0.0095,
		"rounds_per_minute": 260.0,
		"magazine_size": 20,
		"reload_time": 2.6,
		"zero_distance": 200.0,
		"recoil_kick": 0.022,
		"hip_spread": 0.04,
		"aim_spread": 0.0003,
		"burst": 1,
		"burst_pause": 1.1,
		"bot_spread": 0.4,
		"bot_rpm": 60.0,
		"suppression": 1.3,
		"max_spares": 5,
		"reach": 500.0,
		"brace_bonus": 0.45,
		"optics": [22.0, 11.0, 45.0]
	},
	{
		"muzzle_velocity": 400.0,
		"drag": 0.0025,
		"bullet_mass": 0.008,
		"rounds_per_minute": 800.0,
		"reload_time": 2.0,
		"zero_distance": 50.0,
		"recoil_kick": 0.008,
		"hip_spread": 0.018,
		"aim_spread": 0.0025,
		"burst": 5,
		"burst_pause": 0.4,
		"bot_spread": 1.5,
		"bot_rpm": 750.0,
		"suppression": 0.7,
		"reach": 70.0,
		"optics": [55.0]
	},
	{
		"muzzle_velocity": 370.0,
		"drag": 0.003,
		"bullet_mass": 0.008,
		"rounds_per_minute": 400.0,
		"magazine_size": 15,
		"reload_time": 1.5,
		"zero_distance": 50.0,
		"recoil_kick": 0.016,
		"hip_spread": 0.022,
		"aim_spread": 0.004,
		"burst": 2,
		"burst_pause": 0.5,
		"bot_spread": 1.8,
		"bot_rpm": 300.0,
		"suppression": 0.5,
		"max_spares": 2,
		"reach": 40.0,
		"optics": [60.0]
	},
	{
		"muzzle_velocity": 150.0,
		"drag": 0.0006,
		"bullet_mass": 0.6,
		"rounds_per_minute": 30.0,
		"magazine_size": 1,
		"reload_time": 4.5,
		"zero_distance": 50.0,
		"recoil_kick": 0.05,
		"hip_spread": 0.03,
		"aim_spread": 0.003,
		"burst": 1,
		"burst_pause": 3.0,
		"bot_spread": 0.5,
		"bot_rpm": 30.0,
		"suppression": 2.0,
		"max_spares": 3,
		"reach": 150.0,
		"optics": [35.0]
	},
]

var kind: Kind = Kind.RIFLE
## Set once a soldier has been handed this weapon's role.
var issued: bool = false
## The other weapon carried: a sidearm, or a launcher slung behind the rifle.
var holstered: Weapon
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
## How a bot handles it: rounds to a burst, the wait between, and how loosely it holds.
var burst: int = 4
var burst_pause: float = 0.6
var bot_spread: float = 1.0
## Scales how hard a passing round presses on those it misses.
var suppression: float = 1.0
var heat_per_shot: float = 0.006
var max_spares: int = 6
var reach: float = 300.0
## Share of kick and spread left when rested on a bipod or cover.
var brace_bonus: float = 0.55
## Fields of view of the sights fitted, and the one in use.
var optics: Array = [45.0, 24.0]
var optic: int = 0

var ammo: int = magazine_size
## Finite spare magazines retain their individual round counts.
var magazines: Array[int] = []
## Compatibility for the campaign's magazine-based logistics; -1 means unlimited.
var spares: int:
	get:
		return -1 if _unlimited else magazines.size()
	set(value):
		if value < 0:
			_unlimited = true
			magazines.clear()
		else:
			_unlimited = false
			while magazines.size() < value:
				magazines.append(magazine_size)
			while magazines.size() > value:
				magazines.pop_back()
var fire_mode: FireMode = FireMode.SEMI
var reload_left: float = 0.0
var heat: float = 0.0
var overheated: bool = false
var jammed: bool = false
var fouling: float = 0.0
var fired: int = 0
## Tells this gun from others of its kind, so that they do not all jam on the same round.
var serial: int = 0

var _unlimited: bool = true
var _clearing: bool = false
var _cooldown: float = 0.0
var _zero: float = NAN
var _emergency: bool = false


static func make(which: Kind, for_bot: bool = false) -> Weapon:
	var weapon: Weapon = Weapon.new()
	weapon.issue(which, for_bot)
	return weapon


## Turns this weapon into another kind with a fresh load.
func issue(which: Kind, for_bot: bool = false) -> void:
	kind = which
	issued = true
	var profile: Dictionary = PROFILES[which]
	for key: String in profile:
		if key != "bot_rpm":
			set(key, profile[key])
	if for_bot:
		rounds_per_minute = profile.get("bot_rpm", 500.0)
	ammo = magazine_size
	magazines.clear()
	fire_mode = FireMode.SEMI
	_zero = NAN


func title() -> String:
	return NAMES[kind]


## Advances time. Returns true when a round leaves the barrel this tick.
func tick(delta: float, trigger: bool) -> bool:
	heat = maxf(heat - COOLING * delta, 0.0)
	overheated = overheated and heat > COOLED
	if reload_left > 0.0:
		reload_left = maxf(reload_left - delta, 0.0)
		if reload_left == 0.0:
			_finish_handling()
	_cooldown -= delta
	if not trigger or reload_left > 0.0 or jammed or overheated:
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
	fired += 1
	heat = minf(heat + heat_per_shot, 1.0)
	overheated = heat >= 1.0
	fouling = minf(fouling + 0.0003, 1.0)
	jammed = (
		kind != Kind.LAUNCHER and _roll() < 0.0001 + fouling * 0.002 + maxf(heat - 0.7, 0.0) * 0.01
	)
	return true


func _finish_handling() -> void:
	if _clearing:
		_clearing = false
		jammed = false
		return
	if _unlimited:
		ammo = magazine_size
	else:
		var fullest: int = magazines.find(magazines.max())
		if fullest < 0:
			return
		var replacement: int = magazines.pop_at(fullest)
		if ammo > 0 and not _emergency:
			magazines.append(ammo)
		ammo = replacement
	_emergency = false


## Works the action to free a stoppage.
func clear_jam() -> void:
	if jammed and reload_left == 0.0:
		_clearing = true
		reload_left = JAM_CLEAR_TIME


func start_reload() -> void:
	if jammed:
		clear_jam()
	elif reload_left == 0.0 and ammo < magazine_size and spares != 0:
		reload_left = reload_time
		_emergency = false


## Convert an in-progress tactical reload into an emergency drop.
func emergency_reload() -> int:
	if reload_left <= 0.0 or _clearing or _emergency:
		return 0
	_emergency = true
	reload_left = maxf(reload_left - 0.5, 0.01)
	var dropped: int = ammo
	ammo = 0
	return dropped


func transfer_spares_to(other: Weapon, count: int) -> void:
	if _unlimited or other._unlimited:
		return
	for i: int in mini(count, magazines.size()):
		other.magazines.append(magazines.pop_back())


func cycle_fire_mode() -> void:
	if kind in [Kind.PISTOL, Kind.DMR, Kind.LAUNCHER]:
		fire_mode = FireMode.SEMI
	else:
		fire_mode = (fire_mode + 1) % FireMode.size() as FireMode


func fire_mode_name() -> String:
	return ["SEMI", "BURST", "AUTO"][fire_mode]


func barrel_length() -> float:
	match kind:
		Kind.PISTOL:
			return 0.40
		Kind.SMG:
			return 0.65
		Kind.DMR:
			return 1.10
		_:
			return 0.95


## Nothing loaded and nothing to load.
func is_dry() -> bool:
	return ammo == 0 and spares == 0


## Cone half-angle in radians. `moving` runs from 0 (still) to 1 (sprint speed).
func spread(aiming: bool, moving: float, grounded: bool) -> float:
	var base: float = aim_spread if aiming else hip_spread
	return base * (1.0 + moving * 1.5) * (1.0 if grounded else 3.0) * (1.0 + heat * 0.8)


## Steps the sight setting up or down through the marked ranges.
func adjust_zero(step: int) -> void:
	var nearest: int = 0
	for i: int in ZEROES.size():
		if absf(ZEROES[i] - zero_distance) < absf(ZEROES[nearest] - zero_distance):
			nearest = i
	zero_distance = ZEROES[clampi(nearest + step, 0, ZEROES.size() - 1)]
	_zero = NAN


func cycle_optic() -> void:
	optic = (optic + 1) % optics.size()


func optic_fov() -> float:
	return optics[optic % optics.size()]


func zero_angle() -> float:
	if is_nan(_zero):
		_zero = Ballistics.zero_angle(muzzle_velocity, drag, zero_distance)
	return _zero


## A repeatable number from 0 to 1 for this round, so identical fights stay identical.
func _roll() -> float:
	return float(hash(Vector3i(serial, kind, fired)) % 1000003) / 1000003.0
