class_name Truck
extends RigidBody3D
## A six-wheel-drive army truck. Each wheel is a spring and damper under the body, with a tyre that
## slips as real ones do; the engine, gearbox and brakes turn the wheels, and the wheels move the
## truck. Forward is -Z. The boxes are placeholders for a Blender model.

const GROUP: StringName = &"vehicles"
## What a burst against the body does to it, by Ordnance.Kind. A howitzer shell or two rockets
## finish a truck.
const BLAST: Array[float] = [45.0, 120.0, 10.0, 70.0]
## Below this the engine runs rough.
const HURT_BELOW: float = 60.0
const BODY: AABB = AABB(Vector3(-1.25, 0.8, -3.8), Vector3(2.5, 2.2, 7.9))
const EMPTY_MASS: float = 10000.0
const SOLDIER_MASS: float = 110.0
const SEATS: int = 12
const WHEEL_RADIUS: float = 0.55
const WHEEL_INERTIA: float = 22.0
const TRACK: float = 1.0
## Axles from front to back.
const AXLES: Array[float] = [-2.6, 1.4, 2.75]
const WHEELBASE: float = 4.7
## Spring length with no weight on it, and how far it can be pressed.
const REST: float = 0.45
const TRAVEL: float = 0.38
const STIFFNESS: float = 125000.0
## About 0.35 of critical, like a real truck's shock absorbers.
const DAMPING: float = 11000.0
const ANTI_ROLL: float = 45000.0
const PEAK_TORQUE: float = 880.0
const BEST_RPM: float = 1500.0
const IDLE_RPM: float = 650.0
const MAX_RPM: float = 2600.0
const ENGINE_INERTIA: float = 2.2
const GEARS: Array[float] = [6.5, 3.6, 2.15, 1.4, 1.0]
const REVERSE: float = -6.5
const FINAL: float = 6.4
const DRIVELINE: float = 0.85
const SHIFT_UP: float = 2250.0
const SHIFT_DOWN: float = 900.0
const SHIFT_TIME: float = 0.35
const BRAKE_TORQUE: float = 6800.0
const ROLLING: float = 0.014
const DRAG_AREA: float = 6.3
const MAX_STEER: float = 0.56
const STEER_RATE: float = 0.7
## Sideways acceleration the driver will ask for, which limits steering at speed.
const MOST_LATERAL: float = 4.5
const FRICTION: Dictionary[StringName, float] = {&"concrete": 0.85, &"dirt": 0.6}
## The transfer case's low gearing, and when the driver takes it: slow, pulling, and uphill.
const LOW_RANGE: float = 2.1
const LOW_BELOW: float = 4.0
const LOW_GRADE: float = 0.05
## What an open differential still passes to the gripping wheel when the other spins, in Nm.
const DIFF_DRAG: float = 180.0
## A flat keeps this share of grip, has this radius, and rolls this many times harder.
const FLAT_GRIP: float = 0.55
const FLAT_RADIUS: float = 0.42
const FLAT_ROLLING: float = 9.0
## Bodywork is sheet steel this thick, whatever its box measures.
const SHEET: float = 0.002
## Kilograms of fuel for each joule at the crank, at 210 g a kWh.
const FUEL_PER_JOULE: float = 0.21 / 3.6e6

## Every truck in the world, for those who must walk round or shoot at one.
static var all: Array[Truck] = []


class Wheel:
	extends RefCounted
	var at: Vector3
	var steered: bool
	var pressed: float = 0.0
	## Turning speed, in radians a second.
	var spin: float = 0.0
	var turned: float = 0.0
	var load: float = 0.0
	var visual: Node3D
	var flat: bool = false
	## Torque from the differential this tick, and what the tyre could hold last tick.
	var drive: float = 0.0
	var holds: float = 0.0


## -1 to 1. Steering is positive to the left, and negative throttle brakes, then reverses.
var throttle: float = 0.0
var steering: float = 0.0
var hand_brake: bool = true
var passengers: int = 0:
	set(value):
		passengers = value
		mass = EMPTY_MASS + value * SOLDIER_MASS
## 100 whole, 0 knocked out.
var integrity: float = 100.0
var harm: TruckDamage = TruckDamage.new()
## Set while the player is at the wheel.
var player_drives: bool = false
## Low gearing with the differentials locked.
var low_range: bool = false
## The friction of what is under the wheels.
var surface_grip: float = 0.85
var gear: int = 0
var rpm: float = IDLE_RPM
var fuel_burnt: float = 0.0
var wheels: Array[Wheel] = []
## The side it serves.
var team: int = 0
## Set once the cover beside a wreck has been looked at again.
var wreck_noted: bool = false
## Seconds it stands broken down or filling up.
var stalled: float = 0.0
var driver_seat: Node3D = Node3D.new()
var bed_seats: Array[Node3D] = []

var _steer: float = 0.0
var _shifting: float = 0.0
## Where a parked truck stands, so that it does not creep.
var _parked: Vector3 = Vector3.INF


func _init() -> void:
	collision_layer |= BotWorldQueries.DYNAMIC_LAYER
	mass = EMPTY_MASS
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = Vector3(0.0, 1.15, 0.35)
	linear_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	angular_damp_mode = RigidBody3D.DAMP_MODE_REPLACE
	linear_damp = 0.0
	angular_damp = 0.05
	can_sleep = false
	set_meta(&"material", &"steel")
	var green: Color = Color(0.25, 0.3, 0.2)
	_part("Chassis", Vector3(2.0, 0.35, 7.6), Vector3(0.0, 0.95, 0.1), Color(0.12, 0.12, 0.12))
	_part("Bonnet", Vector3(1.9, 0.9, 1.5), Vector3(0.0, 1.55, -3.0), green)
	_part("CabFloor", Vector3(2.4, 0.3, 1.7), Vector3(0.0, 1.25, -1.4), green)
	_part("CabFront", Vector3(2.4, 0.75, 0.1), Vector3(0.0, 1.75, -2.2), green)
	_part("CabBack", Vector3(2.4, 1.6, 0.1), Vector3(0.0, 2.15, -0.55), green)
	_part("CabRoof", Vector3(2.4, 0.08, 1.75), Vector3(0.0, 2.98, -1.4), green)
	_part("Bed", Vector3(2.5, 0.15, 4.5), Vector3(0.0, 1.25, 1.85), green)
	for side: float in [-1.0, 1.0]:
		_part("Side", Vector3(0.08, 0.65, 4.5), Vector3(side * 1.21, 1.6, 1.85), green)
		_part("CabDoor", Vector3(0.08, 0.7, 1.6), Vector3(side * 1.16, 1.75, -1.4), green)
	_part("Tailgate", Vector3(2.5, 0.65, 0.08), Vector3(0.0, 1.6, 4.1), green)
	driver_seat.position = Vector3(-0.55, 1.0, -1.15)
	add_child(driver_seat)
	for i: int in SEATS:
		var seat: Node3D = Node3D.new()
		@warning_ignore("integer_division")
		seat.position = Vector3(-0.75 if i % 2 == 0 else 0.75, 1.35, 3.6 - 0.68 * (i / 2))
		add_child(seat)
		bed_seats.append(seat)
	for axle: float in AXLES:
		for side: float in [-1.0, 1.0]:
			_add_wheel(Vector3(side * TRACK, 1.0, axle))


func _enter_tree() -> void:
	all.append(self)


func _exit_tree() -> void:
	all.erase(self)


## Whether a point is inside its footprint, with a soldier's width to spare.
func occupies(at: Vector3) -> bool:
	var local: Vector3 = to_local(at)
	return absf(local.x) < 1.6 and local.z > -4.2 and local.z < 4.5 and absf(local.y - 1.0) < 2.0


func knocked_out() -> bool:
	return integrity <= 0.0


## Cannot move under its own power again without help.
func immobile() -> bool:
	return knocked_out() or harm.engine <= 0.0 or harm.starved()


## How hard a burst at a point in the world would hit.
func blast_damage(at: Vector3, kind: Ordnance.Kind) -> float:
	var local: Vector3 = to_local(at)
	var gap: float = local.distance_to(local.clamp(BODY.position, BODY.end))
	return BLAST[kind] / (1.0 + pow(gap / 1.5, 2.0))


## A round has flown between two places in the world, having been fired from `origin`.
func round_passed(from: Vector3, to: Vector3, origin: Vector3, speed: float) -> void:
	if from.distance_squared_to(global_position) > 400.0:
		return
	# Its own riders firing out do not shoot it to pieces.
	if BODY.has_point(to_local(origin)):
		return
	harm.strike(self, to_local(from), to_local(to), speed)


func damage(amount: float) -> void:
	var was_whole: bool = not knocked_out()
	integrity = maxf(integrity - amount, 0.0)
	if knocked_out() and was_whole:
		_char()


## Burnt black.
func _char() -> void:
	var soot := StandardMaterial3D.new()
	soot.albedo_color = Color(0.02, 0.02, 0.02, 0.72)
	soot.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for found: Node in find_children("*", "MeshInstance3D", true, false):
		(found as MeshInstance3D).material_overlay = soot


func _ready() -> void:
	add_to_group(GROUP)
	if DisplayServer.get_name() != "headless":
		TruckModel.dress(self)


func speed() -> float:
	return -global_basis.z.dot(linear_velocity)


func seats() -> Array[Node3D]:
	var all: Array[Node3D] = [driver_seat]
	all.append_array(bed_seats)
	return all


func _physics_process(delta: float) -> void:
	harm.step(self, delta)
	if freeze:
		return
	var forward: float = speed()
	var limit: float = minf(
		MAX_STEER, atan(WHEELBASE * MOST_LATERAL / maxf(forward * forward, 1.0))
	)
	_steer = move_toward(_steer, clampf(steering, -1.0, 1.0) * limit, STEER_RATE * delta)
	stalled = maxf(stalled - delta, 0.0)
	if immobile() or stalled > 0.0:
		throttle = 0.0
		hand_brake = true
	var brake: float = _pedals(forward, delta)
	var grade: float = absf(global_basis.z.y)
	low_range = (
		absf(forward) < LOW_BELOW * (1.5 if low_range else 1.0)
		and absf(throttle) > 0.4
		and grade > LOW_GRADE
	)
	var torque: float = _engine(delta)
	var health: float = minf(integrity / HURT_BELOW, harm.engine / 100.0)
	torque *= 0.0 if immobile() else clampf(health, 0.25, 1.0)
	_share_torque(torque)
	var grounded: int = 0
	for i: int in wheels.size():
		grounded += int(_turn_wheel(i, wheels[i].drive, brake, delta))
	var velocity: Vector3 = linear_velocity
	apply_central_force(-velocity.normalized() * Tyre.drag(velocity.length(), DRAG_AREA))
	_hold(grounded)


## Splits the drive between three axles and their differentials. Open, both wheels of an axle get
## what the weaker one can hold and the rest spins it; locked, the gripping wheel takes it.
func _share_torque(total: float) -> void:
	var each: float = total / AXLES.size()
	for axle: int in AXLES.size():
		var left: Wheel = wheels[axle * 2]
		var right: Wheel = wheels[axle * 2 + 1]
		left.drive = each * 0.5
		right.drive = each * 0.5
		if low_range:
			var held: float = left.holds + right.holds
			if held > 0.0:
				left.drive = each * left.holds / held
				right.drive = each * right.holds / held
			var together: float = (left.spin + right.spin) * 0.5
			left.spin = together
			right.spin = together
			continue
		var limit: float = minf(left.holds, right.holds) + DIFF_DRAG
		if absf(each) * 0.5 > limit:
			var strong: Wheel = left if left.holds >= right.holds else right
			var weak: Wheel = right if strong == left else left
			strong.drive = signf(each) * limit
			weak.drive = each - strong.drive


func _ratio() -> float:
	var ratio: float = (REVERSE if gear == -1 else GEARS[gear]) * FINAL
	return ratio * (LOW_RANGE if low_range else 1.0)


## Works out braking from the pedals, and when to go into reverse.
func _pedals(forward: float, delta: float) -> float:
	_shifting = maxf(_shifting - delta, 0.0)
	var reversing: bool = gear == -1
	if throttle < -0.05 and forward < 0.5 and not reversing:
		gear = -1
		_shifting = SHIFT_TIME
	elif throttle > 0.05 and forward > -0.5 and reversing:
		gear = 0
		_shifting = SHIFT_TIME
	if gear == -1:
		return maxf(throttle, 0.0)
	return maxf(-throttle, 0.0)


## Engine and automatic gearbox. Returns the torque on all wheels together.
func _engine(delta: float) -> float:
	var ratio: float = _ratio()
	var turning: float = 0.0
	for wheel: Wheel in wheels:
		turning += wheel.spin / wheels.size()
	var wanted: float = turning * ratio * 60.0 / TAU
	rpm = clampf(wanted, IDLE_RPM, MAX_RPM * 1.1)
	if gear >= 0 and _shifting == 0.0:
		if rpm > SHIFT_UP and gear < GEARS.size() - 1:
			gear += 1
			_shifting = SHIFT_TIME
		elif rpm < SHIFT_DOWN and gear > 0:
			gear -= 1
			_shifting = SHIFT_TIME
	if _shifting > 0.0:
		return 0.0
	var pedal: float = clampf(throttle if gear >= 0 else -throttle, 0.0, 1.0)
	var torque: float = 0.0
	if wanted < MAX_RPM:
		# Below the clutch's grip the engine turns faster than the wheels, near its best.
		var engine_speed: float = maxf(rpm, lerpf(IDLE_RPM, BEST_RPM, pedal))
		torque = pedal * Tyre.engine_torque(engine_speed, PEAK_TORQUE, BEST_RPM, MAX_RPM)
		fuel_burnt += (torque * engine_speed * TAU / 60.0 + 9000.0) * delta * FUEL_PER_JOULE
	if pedal < 0.05 and wanted > IDLE_RPM * 1.2:
		# Engine braking.
		torque = -PEAK_TORQUE * 0.18 * rpm / MAX_RPM
	return torque * ratio * DRIVELINE


func _turn_wheel(i: int, torque: float, brake: float, delta: float) -> bool:
	var wheel: Wheel = wheels[i]
	var up: Vector3 = global_basis.y
	var top: Vector3 = to_global(wheel.at)
	var radius: float = FLAT_RADIUS if wheel.flat else WHEEL_RADIUS
	var reach: float = REST + radius
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
		top, top - up * reach, collision_mask, [get_rid()]
	)
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
	wheel.load = 0.0
	wheel.pressed = 0.0
	wheel.holds = 0.0
	var turn: float = 0.0
	if wheel.steered:
		# Ackermann: the inside wheel turns more, so both roll about the same point.
		var lock: float = tan(_steer)
		turn = atan2(WHEELBASE * lock, WHEELBASE + wheel.at.x * lock)
	var ratio: float = absf(_ratio())
	var inertia: float = WHEEL_INERTIA + ENGINE_INERTIA * ratio * ratio / wheels.size()
	var held: float = brake * BRAKE_TORQUE
	if hand_brake and not wheel.steered:
		held = BRAKE_TORQUE
	if not hit.is_empty():
		var contact: Vector3 = hit["position"]
		var normal: Vector3 = hit["normal"]
		var arm: Vector3 = contact - global_position
		var point_speed: Vector3 = (
			linear_velocity + angular_velocity.cross(contact - to_global(center_of_mass))
		)
		wheel.pressed = reach - top.distance_to(contact)
		var other: Wheel = wheels[i ^ 1]
		var force: float = STIFFNESS * wheel.pressed - DAMPING * point_speed.dot(up)
		force += ANTI_ROLL * (wheel.pressed - other.pressed)
		force += STIFFNESS * 6.0 * maxf(wheel.pressed - TRAVEL, 0.0)
		wheel.load = maxf(force, 0.0)
		apply_force(up * wheel.load, arm)
		var ahead: Vector3 = (-global_basis.z).rotated(up, turn).slide(normal).normalized()
		var right: Vector3 = ahead.cross(normal)
		var material: StringName = (hit["collider"] as Object).get_meta(&"material", &"concrete")
		var slip: Vector2 = Vector2(point_speed.dot(ahead), point_speed.dot(right))
		var ground: float = FRICTION.get(material, 0.8)
		surface_grip = lerpf(surface_grip, ground, 0.05)
		var friction: float = ground * Tyre.load_factor(wheel.load)
		friction *= FLAT_GRIP if wheel.flat else 1.0
		wheel.holds = friction * wheel.load * radius
		var grip: Vector2 = _tyre(wheel, slip, friction, torque, held, inertia, delta)
		apply_force(ahead * grip.x + right * grip.y, arm)
	else:
		wheel.spin += torque / inertia * delta
		wheel.spin = move_toward(wheel.spin, 0.0, held / inertia * delta)
	wheel.turned = wrapf(wheel.turned + wheel.spin * delta, 0.0, TAU)
	wheel.visual.position = wheel.at + Vector3.DOWN * (REST - maxf(wheel.pressed, 0.0))
	wheel.visual.rotation = Vector3(-wheel.turned, turn, 0.0)
	wheel.visual.scale = Vector3(1.0, 0.76, 0.76) if wheel.flat else Vector3.ONE
	return not hit.is_empty()


## The tyre's push forward and to the right. The wheel's speed is solved one step ahead, because
## tyres are far too stiff to take it from the step before.
func _tyre(
	wheel: Wheel,
	slip: Vector2,
	friction: float,
	torque: float,
	held: float,
	inertia: float,
	delta: float
) -> Vector2:
	var base: float = maxf(absf(slip.x), 2.0)
	var radius: float = FLAT_RADIUS if wheel.flat else WHEEL_RADIUS
	var slope: float = friction * wheel.load * 15.0 * radius / base
	var now: float = Tyre.grip((wheel.spin * radius - slip.x) / base, friction) * wheel.load
	var rolling: float = ROLLING * wheel.load * radius * clampf(wheel.spin, -1.0, 1.0)
	rolling *= FLAT_ROLLING if wheel.flat else 1.0
	var change: float = (torque - now * radius - rolling) * delta
	wheel.spin += change / (inertia + slope * radius * delta)
	wheel.spin = move_toward(wheel.spin, 0.0, held * delta / (inertia + slope * radius * delta))
	var ahead: float = Tyre.grip((wheel.spin * radius - slip.x) / base, friction)
	var angle: float = atan2(slip.y, maxf(absf(slip.x), 1.0))
	var aside: float = -Tyre.grip(angle, friction)
	var push: Vector2 = Vector2(ahead, aside) * wheel.load
	# A tyre can stop a slide within one step but never throw it back.
	var stop: float = wheel.load / Tyre.GRAVITY / delta * 0.6
	push.y = clampf(push.y, -absf(slip.y) * stop, absf(slip.y) * stop)
	if held > 0.0 and absf(wheel.spin) < 0.05:
		push.x = clampf(push.x, -absf(slip.x) * stop, absf(slip.x) * stop)
	return Tyre.within_circle(push, friction * wheel.load)


## Static friction: a stopped truck with its brake on stays exactly where it is.
func _hold(grounded: int) -> void:
	var stopped: bool = hand_brake and linear_velocity.length() < 0.25 and grounded >= 4
	if not stopped:
		_parked = Vector3.INF
		return
	if _parked == Vector3.INF:
		_parked = global_position
	var back: Vector3 = (_parked - global_position) * 25.0 - linear_velocity * 8.0
	apply_central_force(back.slide(global_basis.y).limit_length(0.6 * Tyre.GRAVITY) * mass)


func _part(part_name: String, size: Vector3, at: Vector3, color: Color) -> void:
	var box: BoxMesh = BoxMesh.new()
	box.size = size
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	box.material = material
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.name = part_name
	visual.mesh = box
	visual.position = at
	add_child(visual, true)
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	var collider: CollisionShape3D = CollisionShape3D.new()
	collider.shape = shape
	collider.position = at
	# Panels stop little; the chassis, floors and engine are the boxes' real thickness.
	if part_name in ["CabFront", "CabBack", "CabRoof", "Tailgate", "Side", "CabDoor"]:
		collider.set_meta(&"thickness", SHEET)
	add_child(collider)


func _add_wheel(at: Vector3) -> void:
	var wheel: Wheel = Wheel.new()
	wheel.at = at
	wheel.steered = at.z < 0.0
	wheel.visual = Node3D.new()
	var tyre: CylinderMesh = CylinderMesh.new()
	tyre.top_radius = WHEEL_RADIUS
	tyre.bottom_radius = WHEEL_RADIUS
	tyre.height = 0.32
	tyre.radial_segments = 14
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color(0.07, 0.07, 0.07)
	tyre.material = material
	var visual: MeshInstance3D = MeshInstance3D.new()
	visual.mesh = tyre
	visual.rotation.z = PI * 0.5
	wheel.visual.add_child(visual)
	wheel.visual.position = at + Vector3.DOWN * REST
	add_child(wheel.visual)
	wheels.append(wheel)
