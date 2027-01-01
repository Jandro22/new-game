class_name Grenades
extends RefCounted
## Short-lived projectiles. State consists entirely of values so in-flight throws survive saves.

const MAX_LIVE: int = 24
const FUSE: float = 3.0

var live: Array[Dictionary] = []
var _markers: Dictionary = {}
var _next_id: int = 0


func throw_from(at: Vector3, direction: Vector3, smoke: bool = false) -> bool:
	if live.size() >= MAX_LIVE or direction.is_zero_approx():
		return false
	_next_id += 1
	(
		live
		. append(
			{
				"id": _next_id,
				"at": at,
				"velocity": direction.normalized() * 13.0 + Vector3.UP * 4.0,
				"fuse": FUSE,
				"smoke": smoke,
			}
		)
	)
	return true


func restore(state: Array) -> void:
	for mesh: MeshInstance3D in _markers.values():
		mesh.queue_free()
	_markers.clear()
	live.assign(state)
	_next_id = 0
	for entry: Dictionary in live:
		_next_id = maxi(_next_id, entry.id)


func step(world: ProjectileWorld, space: PhysicsDirectSpaceState3D, delta: float) -> void:
	for index: int in range(live.size() - 1, -1, -1):
		var item: Dictionary = live[index]
		var at: Vector3 = item.at
		var velocity: Vector3 = item.velocity
		velocity.y -= 10.0 * delta
		var next: Vector3 = at + velocity * delta
		var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(at, next, 1))
		if not hit.is_empty():
			var normal: Vector3 = hit.normal
			next = Vector3(hit.position) + normal * 0.03
			velocity = velocity.bounce(normal) * 0.46
		item.at = next
		item.velocity = velocity
		item.fuse -= delta
		if item.fuse <= 0.0:
			if item.get("smoke", false):
				world.atmosphere.add_smoke(next)
			else:
				_burst(world, space, next)
			if _markers.has(item.id):
				_markers[item.id].queue_free()
				_markers.erase(item.id)
			live.remove_at(index)
		elif DisplayServer.get_name() != "headless":
			_mark(world, item.id, next)


func _mark(world: ProjectileWorld, id: int, at: Vector3) -> void:
	if not _markers.has(id):
		var marker := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 0.085
		mesh.height = 0.17
		marker.mesh = mesh
		world.add_child(marker)
		_markers[id] = marker
	_markers[id].global_position = at


func _burst(world: ProjectileWorld, _space: PhysicsDirectSpaceState3D, at: Vector3) -> void:
	Blast.detonate(world, at, Ordnance.Kind.GRENADE)
