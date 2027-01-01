class_name Scars
extends RefCounted
## What fighting leaves behind: craters dug as shells land, and the damage a site is rebuilt with.

const SAME: float = 0.05


## Digs where a burst meets the ground. Bursts on walls, roofs or paving leave no hole.
static func crater(world: ProjectileWorld, at: Vector3, kind: Ordnance.Kind) -> void:
	var radius: float = Craters.RADII[kind]
	if radius == 0.0 or not world.is_inside_tree():
		return
	var ray := PhysicsRayQueryParameters3D.create(at + Vector3.UP * 0.5, at + Vector3.DOWN * 1.2, 1)
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return
	var body: Node = hit.collider
	var site: bool = body.name == &"Ground" or body.has_meta(&"tile")
	if not site and not String(body.name).begins_with("Ground_"):
		return
	var field: Skirmish = body.get_parent().get_parent() as Skirmish if site else null
	world.cratered.emit(hit.position, radius)
	if field == null:
		return
	SiteGround.dig(field, PackedVector3Array([Vector3(hit.position.x, hit.position.z, radius)]))
	_settle(field, hit.position, radius)


## Those standing over a new hole drop into it.
static func _settle(field: Skirmish, at: Vector3, radius: float) -> void:
	for bot: Bot in field.bots:
		var body: Soldier = bot.soldier
		if body.is_fit() and body.position.distance_to(at) < radius * Craters.SPREAD:
			var floor_height: float = field.floor_height(body.position)
			if not is_nan(floor_height):
				body.position.y = floor_height


## Puts a site back the way the campaign last saw it. `origin` is where the scene's zero point
## lies on the map.
static func restore(field: Skirmish, war: War, node: int, origin: Vector2) -> void:
	Remains.restore(field, war, node)
	var wrecked: Array = war.wreckage.get_or_add(node, [])
	field.set_meta(&"wreckage", wrecked)
	if not wrecked.is_empty():
		field.set_meta(&"scarred", true)
		for child: Node in field._region.get_children():
			var body: StaticBody3D = child as StaticBody3D
			if body != null and _listed(wrecked, body.position - field.site_offset):
				Destruction.wreck(body)
				# Generous: the stump no longer tells how wide the wall was.
				field.cover.spoil(body.global_position, 2.0)
		field.world_queries.rebuild()
	var here: PackedVector3Array = []
	var ground := Rect2(field.site_offset.x, field.site_offset.z, 0.0, 0.0).grow(200.0)
	for mark: Vector3 in war.craters:
		var at := Vector2(mark.x, mark.y) - origin
		if ground.has_point(at):
			here.append(Vector3(at.x, at.y, mark.z))
	if not here.is_empty():
		SiteGround.dig(field, here)


static func _listed(wrecked: Array, place: Vector3) -> bool:
	for known: Vector3 in wrecked:
		if known.distance_to(place) < SAME:
			return true
	return false
