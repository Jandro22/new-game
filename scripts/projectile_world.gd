class_name ProjectileWorld
extends Node3D
## Flies every bullet in code and ray-tests each tick's travel, so none tunnel through walls.

signal impacted(hit: Impact)
signal launched(bullet: Projectile)
## A burst has dug the ground here.
signal cratered(at: Vector3, radius: float)
## One straight stretch of a bullet's flight, for whoever it passes. `side` is the shooter's team,
## or -1 if not given.
signal passed(from: Vector3, to: Vector3, energy: float, shooter: RID, side: int)

const LIFETIME: float = 4.0
const TRACER_LENGTH: float = 9.0
const MAX_MARKS: int = 200
const MAX_SURFACES_PER_TICK: int = 4
## A rocket that strikes sooner than this has not armed.
const ARMING: float = 12.0
## Millimetres of steel the shaped charge's jet defeats, whatever the rocket's speed.
const JET_DEPTH: float = 300.0
## Below this a light fast round no longer breaks apart in flesh.
const FRAGMENTS_ABOVE: float = 750.0
## How far past a surface the bullet restarts, so it does not hit it again.
const SKIN: float = 0.002

var active_battle: Skirmish
var audio: CombatAudio = CombatAudio.new()
var grenades: Grenades = Grenades.new()
var atmosphere: Atmosphere = Atmosphere.new()
var rng: RandomNumberGenerator = RandomNumberGenerator.new()
var weather: WeatherFx = WeatherFx.new(atmosphere)
var _live: Array[Projectile] = []
## Untyped so that freed marks can still be held and replaced.
var _marks: Array = []
var _next_mark: int = 0
var _tracer_mesh: ImmediateMesh = ImmediateMesh.new()
var _mark_mesh: SphereMesh = SphereMesh.new()


func _ready() -> void:
	add_child(audio)
	add_child(weather)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var tracers: MeshInstance3D = MeshInstance3D.new()
	tracers.name = "Tracers"
	tracers.mesh = _tracer_mesh
	tracers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tracers.material_override = _unshaded(Color(1.0, 0.75, 0.3))
	add_child(tracers)
	_mark_mesh.radius = 0.035
	_mark_mesh.height = 0.07
	_mark_mesh.radial_segments = 8
	_mark_mesh.rings = 4
	_mark_mesh.material = _unshaded(Color(0.05, 0.05, 0.05))


func fire(
	origin: Vector3,
	velocity: Vector3,
	weapon: Weapon,
	shooter: RID,
	side: int = -1,
	aim_range: float = -1.0,
	suppressive: bool = false
) -> void:
	var bullet: Projectile = Projectile.new()
	bullet.origin = origin
	bullet.position = origin
	bullet.previous = origin
	bullet.velocity = velocity
	bullet.drag = weapon.drag
	bullet.mass = weapon.bullet_mass
	bullet.shooter = shooter
	bullet.side = side
	bullet.aim_range = aim_range
	bullet.suppressive = suppressive
	bullet.suppression = weapon.suppression
	bullet.warhead = weapon.kind == Weapon.Kind.LAUNCHER
	_live.append(bullet)
	if bullet.warhead:
		Backblast.fire(self, origin, velocity.normalized())
	if launched.has_connections():
		launched.emit(bullet)
	if not shooter.is_valid():
		audio.report(origin)


func live_count() -> int:
	return _live.size()


func play_footstep(at: Vector3, sprinting: bool, low: bool) -> void:
	audio.footstep(at, sprinting, low)


func throw_grenade(at: Vector3, direction: Vector3, smoke: bool = false) -> bool:
	return grenades.throw_from(at, direction, smoke)


func _physics_process(delta: float) -> void:
	atmosphere.step(delta)
	if not grenades.live.is_empty():
		grenades.step(self, get_world_3d().direct_space_state, delta)
	if _live.is_empty():
		return
	if is_instance_valid(active_battle):
		active_battle.world_queries.refresh_bodies(
			active_battle.bots, active_battle.player.position
		)
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for i: int in range(_live.size() - 1, -1, -1):
		var bullet: Projectile = _live[i]
		bullet.previous = bullet.position
		if not _fly(bullet, space, delta) or bullet.age > LIFETIME:
			_live.remove_at(i)


## Moves one bullet through a tick, including every surface met on the way.
## Returns false once the bullet has stopped.
func _fly(bullet: Projectile, space: PhysicsDirectSpaceState3D, delta: float) -> bool:
	var left: float = delta
	for surface: int in MAX_SURFACES_PER_TICK:
		var next: Array[Vector3] = Ballistics.advance(
			bullet.position,
			bullet.velocity,
			bullet.drag * atmosphere.density,
			left,
			atmosphere.wind
		)
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			bullet.position, next[0], 0xFFFFFFFF, [bullet.shooter]
		)
		var result: Dictionary = _trace(space, query)
		var end: Vector3 = next[0] if result.is_empty() else result["position"]
		var energy: float = 0.5 * bullet.mass * bullet.velocity.length_squared()
		_near_crack(bullet, end)
		if not bullet.chip and is_inside_tree():
			for node: Node in get_tree().get_nodes_in_group(Truck.GROUP):
				(node as Truck).round_passed(
					bullet.position, end, bullet.origin, bullet.velocity.length()
				)
		passed.emit(bullet.position, end, energy * bullet.suppression, bullet.shooter, bullet.side)
		if result.is_empty():
			bullet.age += left
			bullet.position = next[0]
			bullet.velocity = next[1]
			return true
		var travel: float = maxf(bullet.position.distance_to(next[0]), 0.001)
		var part: float = clampf(bullet.position.distance_to(result["position"]) / travel, 0.0, 1.0)
		bullet.age += left * part
		left *= 1.0 - part
		bullet.velocity = bullet.velocity.lerp(next[1], part)
		if not _strike(bullet, result):
			return false
	return false


func _near_crack(bullet: Projectile, end: Vector3) -> void:
	if not audio.is_processing() or bullet.cracked or not is_instance_valid(audio.listener):
		return
	if bullet.shooter == audio.listener.get_rid():
		return
	if bullet.velocity.length_squared() <= Ordnance.SPEED_OF_SOUND * Ordnance.SPEED_OF_SOUND:
		return
	var eye: Vector3 = audio.listener.eye_position()
	var closest: Vector3 = Geometry3D.get_closest_point_to_segment(eye, bullet.position, end)
	if closest.distance_squared_to(eye) < 16.0:
		bullet.cracked = true
		audio.crack(closest)


func _trace(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D) -> Dictionary:
	if not is_instance_valid(active_battle) or not active_battle.world_queries.active():
		return space.intersect_ray(query)
	var native: BotWorldQueries = active_battle.world_queries
	if native.covers(query.from, query.to):
		query.collision_mask = BotWorldQueries.DYNAMIC_LAYER | Soldier.RAGDOLL_LAYER
	var native_hit: Dictionary = native.hit(query.from, query.to)
	var dynamic_hit: Dictionary = space.intersect_ray(query)
	if dynamic_hit.is_empty():
		return native_hit
	if native_hit.is_empty():
		return dynamic_hit
	var distance: float = query.from.distance_squared_to(native_hit["position"])
	return (
		native_hit
		if distance <= query.from.distance_squared_to(dynamic_hit["position"])
		else dynamic_hit
	)


func _process(_delta: float) -> void:
	_tracer_mesh.clear_surfaces()
	if _live.is_empty():
		return
	var fraction: float = Engine.get_physics_interpolation_fraction()
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera == null:
		return
	_tracer_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for bullet: Projectile in _live:
		_draw_tracer(bullet, fraction, camera.global_position)
	_tracer_mesh.surface_end()


## A thin ribbon facing the camera, starting a few metres out so it never covers the view.
func _draw_tracer(bullet: Projectile, fraction: float, eye: Vector3) -> void:
	var head: Vector3 = bullet.previous.lerp(bullet.position, fraction)
	var travelled: float = head.distance_to(bullet.origin)
	var length: float = minf(TRACER_LENGTH, travelled - 4.0)
	var tail: Vector3 = head - bullet.velocity.normalized() * maxf(length, 0.0)
	var side: Vector3 = (head - tail).cross(eye - head).normalized() * 0.015
	if length <= 0.0 or side.is_zero_approx():
		side = Vector3.ZERO
	for corner: Vector3 in [
		tail - side, head - side, head + side, tail - side, head + side, tail + side
	]:
		_tracer_mesh.surface_add_vertex(corner)


## Resolves a surface: reports it, then leaves the bullet past it or stops it.
func _strike(bullet: Projectile, result: Dictionary) -> bool:
	var hit: Impact = Impact.new()
	hit.position = result["position"]
	hit.normal = result["normal"]
	hit.collider = result["collider"]
	hit.distance = bullet.origin.distance_to(hit.position)
	hit.shooter = bullet.shooter
	hit.round = bullet
	hit.flight_time = bullet.age
	hit.speed = bullet.velocity.length()
	if bullet.warhead and hit.distance >= ARMING:
		impacted.emit(hit)
		Blast.detonate(
			self,
			hit.position + hit.normal * 0.1,
			Ordnance.Kind.ROCKET,
			atan2(bullet.velocity.z, bullet.velocity.x)
		)
		_jet(bullet, hit, result["shape"])
		return false
	bullet.warhead = false
	var direction: Vector3 = bullet.velocity / maxf(hit.speed, 0.001)
	var object: CollisionObject3D = hit.collider as CollisionObject3D
	var shape: CollisionShape3D = object.shape_owner_get_owner(
		object.shape_find_owner(result["shape"])
	)
	var thickness: float = _thickness(shape, hit.position, direction)

	var after: Vector3 = Vector3.ZERO
	var soldier_part: SoldierPart = object as SoldierPart
	var wound: SoldierPart.Wound = null
	if soldier_part != null:
		wound = soldier_part.take_bullet(bullet.velocity, hit.position, hit.normal, thickness)
		# A bullet that has glanced or passed through something tumbles, and tears wider.
		wound.damage *= 1.3 if bullet.tumbling else 1.0
		# A light round still whole and very fast breaks up inside, and does more harm.
		if not bullet.tumbling and bullet.mass <= 0.0045 and hit.speed > FRAGMENTS_ABOVE:
			wound.damage *= 1.2
		hit.outcome = wound.outcome
		hit.damage = wound.damage
		hit.armored = wound.armored
		after = wound.velocity
	else:
		var material: StringName = object.get_meta(&"material", &"")
		var protection: float = INF
		if Penetration.MATERIALS.has(material):
			protection = thickness * 1000.0 * Penetration.MATERIALS[material]
		var player: Player = object as Player
		if player != null:
			var struck: SoldierPart.Wound = player.take_bullet(
				bullet.velocity, hit.position, hit.normal
			)
			# A round that gets through stays in the body; only a glance goes on.
			if struck.outcome == Penetration.Outcome.RICOCHET:
				hit.outcome = struck.outcome
			hit.damage = struck.damage * (1.3 if bullet.tumbling else 1.0)
			hit.armored = struck.armored
			after = struck.velocity
			player.hurt_wounded(hit.damage, hit.position)
		else:
			var layer: Penetration.Result = Penetration.resolve(
				bullet.velocity, hit.normal, protection, Penetration.HARD.has(material)
			)
			hit.outcome = layer.outcome
			after = layer.velocity
			if Penetration.HARD.has(material):
				_spall(hit, bullet)
			if layer.outcome == Penetration.Outcome.PENETRATED:
				after = _deflect(after, hit.speed, hit.position)
				if Penetration.HARD.has(material) and not bullet.chip:
					# The far face breaks away behind the round.
					var exit: Vector3 = hit.position + direction * (thickness + SKIN * 2.0)
					_chips(bullet, exit, direction, hit.speed * 0.3, 0.0004, 4)

	# Mark before any damage, so the mark rides along with a falling body.
	if not object is Player:
		_add_mark(hit, hit.position)
	var momentum: Vector3 = (bullet.velocity - after) * bullet.mass
	if soldier_part != null:
		var soldier: Soldier = soldier_part.get_parent() as Soldier
		var was_alive: bool = soldier.is_alive()
		soldier.hurt(soldier_part, wound.damage, momentum, hit.position)
		hit.killed = was_alive and not soldier.is_alive()
	elif object is RigidBody3D:
		var body: RigidBody3D = object as RigidBody3D
		body.apply_impulse(momentum, hit.position - body.global_position)
	impacted.emit(hit)

	bullet.velocity = after
	if hit.outcome == Penetration.Outcome.STOPPED:
		return false
	if not bullet.tumbling:
		bullet.tumbling = true
		bullet.drag *= 2.5
	if hit.outcome == Penetration.Outcome.RICOCHET:
		bullet.position = hit.position + hit.normal * SKIN
		return true
	bullet.position = hit.position + direction * (thickness + SKIN)
	_add_mark(hit, hit.position + direction * thickness)
	return true


## A fast round breaking on steel, stone or concrete throws a few short-lived chips back off it.
func _spall(hit: Impact, bullet: Projectile) -> void:
	if bullet.chip or hit.speed < 350.0:
		return
	_chips(bullet, hit.position + hit.normal * 0.02, hit.normal, hit.speed * 0.25, 0.0004, 3)


## Short-lived splinters fanned about `axis`.
func _chips(
	from: Projectile, at: Vector3, axis: Vector3, speed: float, mass: float, count: int
) -> void:
	var across: Vector3 = axis.cross(Vector3.UP if absf(axis.y) < 0.9 else Vector3.RIGHT)
	across = across.normalized()
	for i: int in count:
		var chip: Projectile = Projectile.new()
		chip.chip = true
		chip.position = at
		chip.origin = at
		chip.previous = at
		var fan: Vector3 = across.rotated(axis, TAU * i / count) * 0.45
		chip.velocity = (axis + fan).normalized() * speed
		chip.mass = mass
		chip.drag = 0.02
		chip.age = LIFETIME - 0.05
		chip.side = from.side
		chip.shooter = from.shooter
		_live.append(chip)


## Getting through something knocks a round off line, the more speed it lost the further. The
## same hit always deflects the same way.
static func _deflect(after: Vector3, before: float, at: Vector3) -> Vector3:
	var lost: float = 1.0 - clampf(after.length() / maxf(before, 0.001), 0.0, 1.0)
	var spin: float = float(hash(Vector3i(at * 1000.0)) % 6283) / 1000.0
	var across: Vector3 = after.cross(Vector3.UP).normalized()
	if across.is_zero_approx():
		return after
	return after.rotated(across.rotated(after.normalized(), spin), lost * 0.08)


## The shaped charge's jet. It carries on through anything thinner than it can cut, and throws
## metal and masonry into what is behind.
func _jet(bullet: Projectile, hit: Impact, shape_index: int) -> void:
	var object: CollisionObject3D = hit.collider as CollisionObject3D
	var direction: Vector3 = bullet.velocity.normalized()
	if object is Truck:
		(object as Truck).damage(60.0)
	if object == null or object is SoldierPart or object is Player:
		return
	var shape: CollisionShape3D = object.shape_owner_get_owner(object.shape_find_owner(shape_index))
	var material: StringName = object.get_meta(&"material", &"")
	var thickness: float = _thickness(shape, hit.position, direction)
	if not Penetration.MATERIALS.has(material):
		return
	if thickness * 1000.0 * Penetration.MATERIALS[material] >= JET_DEPTH:
		return
	_chips(bullet, hit.position + direction * (thickness + SKIN * 2.0), direction, 700.0, 0.002, 8)


## Metres of a box shape along the path. Other shapes count as too thick to pass.
func _thickness(shape: CollisionShape3D, at: Vector3, direction: Vector3) -> float:
	if shape.has_meta(&"thickness"):
		return shape.get_meta(&"thickness")
	var box: BoxShape3D = shape.shape as BoxShape3D
	if box == null:
		return INF
	var to_box: Transform3D = shape.global_transform.affine_inverse()
	return Penetration.box_exit(to_box * at, to_box.basis * direction, box.size)


## Marks stick to what they hit; the oldest is reused once the pool is full.
func _add_mark(hit: Impact, at: Vector3) -> void:
	if not at.is_finite():
		return
	var slot: int = _marks.size()
	if slot == MAX_MARKS:
		slot = _next_mark
		_next_mark = (_next_mark + 1) % MAX_MARKS
	else:
		_marks.append(null)
	# A mark is gone if the body it was stuck to has been removed.
	if not is_instance_valid(_marks[slot]):
		var fresh: MeshInstance3D = MeshInstance3D.new()
		fresh.mesh = _mark_mesh
		add_child(fresh)
		_marks[slot] = fresh
	var mark: MeshInstance3D = _marks[slot] as MeshInstance3D
	var anchor: Node = hit.collider as Node
	if anchor != null and mark.get_parent() != anchor:
		mark.reparent(anchor, false)
	mark.global_position = at
	mark.reset_physics_interpolation()


static func _unshaded(color: Color) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


class Projectile:
	extends RefCounted
	var origin: Vector3
	var position: Vector3
	var previous: Vector3
	var velocity: Vector3
	var drag: float
	var mass: float
	var age: float = 0.0
	var shooter: RID
	var side: int = -1
	var cracked: bool = false
	var aim_range: float = -1.0
	var suppressive: bool = false
	var suppression: float = 1.0
	var warhead: bool = false
	var tumbling: bool = false
	var chip: bool = false


class Impact:
	extends RefCounted
	var round: Projectile
	var position: Vector3
	var normal: Vector3
	var collider: Object
	var distance: float
	var flight_time: float
	var speed: float
	var outcome: Penetration.Outcome = Penetration.Outcome.STOPPED
	var damage: float = 0.0
	var armored: bool = false
	var killed: bool = false
	var shooter: RID
