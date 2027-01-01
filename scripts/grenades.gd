class_name Grenades
extends RefCounted
## Short-lived projectiles. State consists entirely of values so in-flight throws survive saves.

const MAX_LIVE: int = 24
const RADIUS: float = 8.0
const FUSE: float = 3.0

var live: Array[Dictionary] = []
var _markers: Dictionary = {}
var _next_id: int = 0


func throw_from(at: Vector3, direction: Vector3) -> bool:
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


func _burst(world: ProjectileWorld, space: PhysicsDirectSpaceState3D, at: Vector3) -> void:
	at += Vector3.UP * 0.16
	world.audio.burst(at)
	var player: Player = world.audio.listener
	if is_instance_valid(player) and player.is_alive():
		var damage: float = _damage(space, at, player.chest_marker.global_position)
		if damage > 0.0:
			player.hurt_at(damage, player.chest_marker.global_position)
	var battle: Skirmish = world.active_battle
	if not is_instance_valid(battle):
		return
	battle._spawn_flash(at)
	for bot: Bot in battle.bots:
		if not bot.soldier.is_fit() or bot.soldier.global_position.distance_to(at) > RADIUS:
			continue
		var part: SoldierPart = bot.soldier.part("Chest")
		var damage: float = _damage(space, at, part.global_position)
		if damage > 0.0:
			bot.nerve.near_miss(minf(at.distance_to(part.global_position), 9.0), 120.0)
			bot.soldier.hurt(part, damage, Vector3.ZERO, part.global_position)


static func _damage(space: PhysicsDirectSpaceState3D, origin: Vector3, target: Vector3) -> float:
	var distance: float = origin.distance_to(target)
	if distance >= RADIUS:
		return 0.0
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, target, 1)).is_empty():
		return 0.0
	return 120.0 * pow(1.0 - distance / RADIUS, 1.35)
