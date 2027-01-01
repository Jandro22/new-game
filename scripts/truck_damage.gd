class_name TruckDamage
extends RefCounted
## What can be broken on a truck one piece at a time, and what its crew can mend.
## Tyres are kept on the wheels themselves. Places are in the truck's own space.

const ENGINE: AABB = AABB(Vector3(-1.0, 1.05, -3.8), Vector3(2.0, 1.0, 1.6))
const TANK: AABB = AABB(Vector3(0.65, 0.5, -0.5), Vector3(0.6, 0.6, 1.2))
## Where the driver's head and body are, measured from the seat.
const DRIVER: Vector3 = Vector3(0.0, 1.05, 0.0)
const DRIVER_SIZE: float = 0.32
## Kilograms of fuel that can drain away before the engine starves, and the rate through a hole.
const FUEL: float = 60.0
const LEAK: float = 0.35
## A round slower than this does no harm to machinery.
const HARMS_ABOVE: float = 250.0
## Seconds of quiet each repair takes.
const NEW_DRIVER: float = 15.0
const PATCH_TANK: float = 30.0
const CHANGE_WHEEL: float = 45.0

## 100 sound, 0 seized.
var engine: float = 100.0
var fuel: float = FUEL
var holed: bool = false
var driver_down: bool = false
## Something the crew should be told, until it is read.
var news: String = ""
var _work: float = 0.0


func starved() -> bool:
	return fuel <= 0.0


## A round has flown from `from` to `to`.
func strike(truck: Truck, from: Vector3, to: Vector3, speed: float) -> void:
	if speed < HARMS_ABOVE:
		return
	for wheel: Truck.Wheel in truck.wheels:
		var hub: Vector3 = wheel.at + Vector3.DOWN * Truck.REST
		if not wheel.flat and _passes(from, to, hub, Truck.WHEEL_RADIUS * 0.85):
			wheel.flat = true
			_tell("Tyre's shot out!")
	if ENGINE.grow(0.08).intersects_segment(from, to) != null and engine > 0.0:
		engine = maxf(engine - speed / 80.0, 0.0)
		_tell("Engine's dead!" if engine == 0.0 else "Engine's hit!")
	if not holed and TANK.intersects_segment(from, to) != null:
		holed = true
		_tell("Fuel tank's holed!")
	var driver: Vector3 = truck.driver_seat.position + DRIVER
	if not driver_down and not truck.player_drives and _passes(from, to, driver, DRIVER_SIZE):
		driver_down = true
		_tell("Driver's hit!")
	_work = 0.0


## A burst close enough to matter.
func blast(truck: Truck, at: Vector3, amount: float) -> void:
	if amount < 15.0:
		return
	for wheel: Truck.Wheel in truck.wheels:
		if wheel.at.distance_to(at) < 2.5:
			wheel.flat = true
	engine = maxf(engine - amount * clampf(-at.z / 3.0, 0.1, 0.6), 0.0)
	_work = 0.0


## Leaks, and the crew's mending while the truck stands braked.
func step(truck: Truck, delta: float) -> void:
	if holed:
		fuel = maxf(fuel - LEAK * delta, 0.0)
	var standing: bool = truck.hand_brake and truck.linear_velocity.length() < 0.5
	if not standing or truck.passengers == 0 or truck.knocked_out():
		_work = 0.0
		return
	_work += delta
	if driver_down and _work >= NEW_DRIVER:
		driver_down = false
		_work = 0.0
		_tell("I've got the wheel.")
	elif not driver_down and holed and _work >= PATCH_TANK:
		holed = false
		_work = 0.0
		_tell("Tank's patched.")
	elif not driver_down and not holed and _work >= CHANGE_WHEEL:
		for wheel: Truck.Wheel in truck.wheels:
			if wheel.flat:
				wheel.flat = false
				_tell("Wheel's changed.")
				break
		_work = 0.0


func snapshot(truck: Truck) -> Dictionary:
	var flats: PackedInt32Array = []
	for i: int in truck.wheels.size():
		if truck.wheels[i].flat:
			flats.append(i)
	return {"engine": engine, "fuel": fuel, "holed": holed, "driver": driver_down, "flats": flats}


func restore(truck: Truck, state: Dictionary) -> void:
	engine = state.get("engine", 100.0)
	fuel = state.get("fuel", FUEL)
	holed = state.get("holed", false)
	driver_down = state.get("driver", false)
	var flats: PackedInt32Array = state.get("flats", PackedInt32Array())
	for i: int in truck.wheels.size():
		truck.wheels[i].flat = i in flats


func _tell(line: String) -> void:
	news = line


static func _passes(from: Vector3, to: Vector3, centre: Vector3, radius: float) -> bool:
	return Geometry3D.get_closest_point_to_segment(centre, from, to).distance_to(centre) < radius
