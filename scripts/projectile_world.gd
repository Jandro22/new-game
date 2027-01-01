class_name ProjectileWorld
extends Node3D
## Flies every bullet in code and ray-tests each tick's travel, so none tunnel through walls.

signal impacted(hit: Impact)

const LIFETIME: float = 4.0
const TRACER_LENGTH: float = 9.0
const MAX_MARKS: int = 200

var _live: Array[Projectile] = []
var _marks: Array[MeshInstance3D] = []
var _next_mark: int = 0
var _tracer_mesh: ImmediateMesh = ImmediateMesh.new()
var _mark_mesh: SphereMesh = SphereMesh.new()


func _ready() -> void:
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


func fire(origin: Vector3, velocity: Vector3, weapon: Weapon, shooter: RID) -> void:
	var bullet: Projectile = Projectile.new()
	bullet.origin = origin
	bullet.position = origin
	bullet.previous = origin
	bullet.velocity = velocity
	bullet.drag = weapon.drag
	bullet.mass = weapon.bullet_mass
	bullet.shooter = shooter
	_live.append(bullet)


func live_count() -> int:
	return _live.size()


func _physics_process(delta: float) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	for i: int in range(_live.size() - 1, -1, -1):
		var bullet: Projectile = _live[i]
		var next: Array[Vector3] = Ballistics.advance(
			bullet.position, bullet.velocity, bullet.drag, delta
		)
		var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
			bullet.position, next[0], 0xFFFFFFFF, [bullet.shooter]
		)
		var result: Dictionary = space.intersect_ray(query)
		bullet.age += delta
		if result:
			_hit(bullet, result, next[1], delta)
			_live.remove_at(i)
			continue
		bullet.previous = bullet.position
		bullet.position = next[0]
		bullet.velocity = next[1]
		if bullet.age > LIFETIME:
			_live.remove_at(i)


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


func _hit(bullet: Projectile, result: Dictionary, velocity: Vector3, delta: float) -> void:
	var hit: Impact = Impact.new()
	hit.position = result["position"]
	hit.normal = result["normal"]
	hit.collider = result["collider"]
	hit.distance = bullet.origin.distance_to(hit.position)
	var part: float = clampf(
		bullet.position.distance_to(hit.position) / maxf(bullet.velocity.length() * delta, 0.001),
		0.0,
		1.0
	)
	hit.flight_time = bullet.age - delta * (1.0 - part)
	hit.speed = bullet.velocity.lerp(velocity, part).length()
	var body: RigidBody3D = hit.collider as RigidBody3D
	if body != null:
		var impulse: Vector3 = bullet.velocity.normalized() * hit.speed * bullet.mass
		body.apply_impulse(impulse, hit.position - body.global_position)
	_add_mark(hit)
	impacted.emit(hit)


## Marks stick to what they hit; the oldest is reused once the pool is full.
func _add_mark(hit: Impact) -> void:
	var mark: MeshInstance3D = null
	if _marks.size() < MAX_MARKS:
		mark = MeshInstance3D.new()
		mark.mesh = _mark_mesh
		_marks.append(mark)
		add_child(mark)
	else:
		mark = _marks[_next_mark]
		_next_mark = (_next_mark + 1) % MAX_MARKS
	var anchor: Node = hit.collider as Node
	if anchor != null and mark.get_parent() != anchor:
		mark.reparent(anchor, false)
	mark.global_position = hit.position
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


class Impact:
	extends RefCounted
	var position: Vector3
	var normal: Vector3
	var collider: Object
	var distance: float
	var flight_time: float
	var speed: float
