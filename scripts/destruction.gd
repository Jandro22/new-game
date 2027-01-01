class_name Destruction
extends RefCounted
## Blasts wear down wooden, concrete and steel cover until it gives way, leaving low wreckage.

## Wear each material takes before it breaks; anything else never does.
const STRENGTH: Dictionary[StringName, float] = {&"wood": 0.8, &"concrete": 5.0, &"steel": 9.0}
const POWER: Array[float] = [1.4, 5.0, 0.35, 2.5]
const REACH: Array[float] = [6.0, 10.0, 2.5, 4.0]
## Anything bigger than this, or thin and flat, is structure rather than cover.
const LARGEST: float = 40.0


static func blast(world: Node3D, at: Vector3, kind: Ordnance.Kind) -> void:
	var query := PhysicsShapeQueryParameters3D.new()
	var ball := SphereShape3D.new()
	ball.radius = REACH[kind]
	query.shape = ball
	query.transform = Transform3D(Basis.IDENTITY, at)
	query.collision_mask = 1
	if not world.is_inside_tree():
		return
	var broke: bool = false
	var seen: Dictionary[StaticBody3D, bool] = {}
	for found: Dictionary in world.get_world_3d().direct_space_state.intersect_shape(query, 512):
		var body: StaticBody3D = found.collider as StaticBody3D
		if body == null or seen.has(body):
			continue
		seen[body] = true
		broke = damage(body, at, kind) or broke
	var battle: Skirmish = (world as ProjectileWorld).active_battle
	if broke and is_instance_valid(battle):
		battle.world_queries.rebuild()


## Adds one blast's wear to a body. Returns true if that broke it.
static func damage(body: StaticBody3D, at: Vector3, kind: Ordnance.Kind) -> bool:
	var material: StringName = body.get_meta(&"material", &"")
	var size: Vector3 = _size(body)
	if not STRENGTH.has(material) or size == Vector3.ZERO:
		return false
	if size.x * size.y * size.z > LARGEST or size.y < 0.4:
		return false
	var local: Vector3 = body.global_transform.affine_inverse() * at
	var gap: float = local.distance_to(local.clamp(-size * 0.5, size * 0.5))
	var wear: float = body.get_meta(&"wear", 0.0)
	wear += POWER[kind] / maxf(1.0, gap * gap * 0.5)
	body.set_meta(&"wear", wear)
	if wear < STRENGTH[material] * clampf(size.x * size.y * size.z, 0.5, 4.0):
		return false
	var reach: float = maxf(_size(body).x, _size(body).z) * 0.5 + CoverField.STAND_OFF + 0.3
	wreck(body)
	_remember(body)
	var field: Skirmish = body.get_parent().get_parent() as Skirmish if body.get_parent() else null
	if field != null:
		field.cover.spoil(body.global_position, reach)
	return true


static func _size(body: StaticBody3D) -> Vector3:
	for child: Node in body.get_children():
		var shape: CollisionShape3D = child as CollisionShape3D
		if shape != null and shape.shape is BoxShape3D:
			return (shape.shape as BoxShape3D).size
	return Vector3.ZERO


## Notes the loss with the site, if it belongs to one the campaign keeps.
static func _remember(body: StaticBody3D) -> void:
	var field: Skirmish = body.get_parent().get_parent() as Skirmish if body.get_parent() else null
	if field == null or not field.has_meta(&"wreckage"):
		return
	(field.get_meta(&"wreckage") as Array).append(body.position - field.site_offset)
	field.set_meta(&"scarred", true)


## The box slumps to a low stump that no longer stops a sight line.
static func wreck(body: StaticBody3D) -> void:
	var size: Vector3 = _size(body)
	var height: float = minf(size.y * 0.25, 0.35)
	var drop: Vector3 = Vector3.DOWN * (size.y - height) * 0.5
	for child: Node in body.get_children():
		var shape: CollisionShape3D = child as CollisionShape3D
		if shape != null and shape.shape is BoxShape3D:
			var stump := BoxShape3D.new()
			stump.size = Vector3(size.x, height, size.z)
			shape.shape = stump
			shape.position += drop
		elif child is Node3D:
			var visual := child as Node3D
			visual.scale.y *= height / size.y
			visual.position = visual.position * Vector3(1.0, height / size.y, 1.0) + drop
	body.set_meta(&"material", &"")
