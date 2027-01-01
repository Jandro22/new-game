class_name BotWorldQueries
extends RefCounted
## Main-thread adapter. Native boxes keep the same poses and dimensions as the old hit volumes.

const DYNAMIC_LAYER: int = 1 << 18

var core: RefCounted
var bounds: Rect2
var enabled: bool = true
var bot_usec: int = 0
var body_usec: int = 0
var path_deferrals: int = 0
var ground_deferrals: int = 0
var _world: Array[StaticBody3D] = []
var _region: Node3D
var _parts: Array[SoldierPart] = []
var _body_transforms: Array[Transform3D] = []
var _body_sizes: PackedVector3Array = []
var _body_frame: int = -1
var _ragdolls: Array[Soldier] = []
var _budget_frame: int = -1
var _paths: int = 0
var _ground: int = 0


func setup(region: Node3D, centre: Vector3, extent: Vector2) -> void:
	if not enabled or not ClassDB.class_exists(&"BotCombatCore"):
		return
	core = ClassDB.instantiate(&"BotCombatCore") as RefCounted
	bounds = Rect2(Vector2(centre.x, centre.z) - extent * 0.5, extent)
	_region = region
	rebuild()


## Takes the fixed boxes afresh, after some of them have been broken.
func rebuild() -> void:
	if core == null or not is_instance_valid(_region):
		return
	_world.clear()
	var transforms: Array[Transform3D] = []
	var sizes: PackedVector3Array = []
	for child: Node in _region.get_children():
		var body: StaticBody3D = child as StaticBody3D
		if body == null:
			continue
		for owner: int in body.get_shape_owners():
			var shape: BoxShape3D = body.shape_owner_get_shape(owner, 0) as BoxShape3D
			if shape != null:
				_world.append(body)
				transforms.append(body.global_transform * body.shape_owner_get_transform(owner))
				sizes.append(shape.size)
	core.call(&"set_world", transforms, sizes)


func active() -> bool:
	return core != null


func covers(from: Vector3, to: Vector3) -> bool:
	return (
		active()
		and bounds.has_point(Vector2(from.x, from.z))
		and bounds.has_point(Vector2(to.x, to.z))
	)


func refresh_bodies(bots: Array[Bot], player_position: Vector3) -> void:
	if not active() or _body_frame == Engine.get_physics_frames():
		return
	var started: int = Time.get_ticks_usec()
	_body_frame = Engine.get_physics_frames()
	var slot: int = 0
	for bot: Bot in bots:
		if not bot.soldier.is_alive():
			continue
		bot.soldier.set_native_contact(
			bot.soldier.position.distance_squared_to(player_position) < 25.0
		)
		for part: SoldierPart in bot.soldier._parts.values():
			if slot < _parts.size():
				_parts[slot] = part
				_body_transforms[slot] = part.global_transform
				_body_sizes[slot] = part.size
			else:
				_parts.append(part)
				_body_transforms.append(part.global_transform)
				_body_sizes.append(part.size)
			slot += 1
	if slot < _parts.size():
		_parts.resize(slot)
		_body_transforms.resize(slot)
		_body_sizes.resize(slot)
	core.call(&"set_bodies", _body_transforms, _body_sizes)
	body_usec = Time.get_ticks_usec() - started


func clear_sight(from: Vector3, to: Vector3) -> bool:
	return core.call(&"clear_sight", from, to)


func hit(from: Vector3, to: Vector3, mask: int = 3) -> Dictionary:
	if not active():
		return {}
	var sweep: PackedFloat64Array = core.call(&"trace", from, to, mask)
	if sweep.is_empty():
		return {}
	var slot: int = int(sweep[1])
	var collider: CollisionObject3D = _world[slot] if int(sweep[0]) == 1 else _parts[slot]
	if not is_instance_valid(collider) or not collider.is_inside_tree():
		return {}
	return {
		"position": from.lerp(to, sweep[2]),
		"normal": Vector3(sweep[3], sweep[4], sweep[5]),
		"collider": collider,
		"shape": 0,
	}


func allow_ragdoll(body: Soldier) -> bool:
	_ragdolls = _ragdolls.filter(
		func(other: Variant) -> bool: return is_instance_valid(other) and other.is_inside_tree()
	)
	if _ragdolls.size() >= 16:
		return false
	_ragdolls.append(body)
	return true


func _refresh_budget() -> void:
	var tick: int = Engine.get_physics_frames()
	if tick != _budget_frame:
		_budget_frame = tick
		_paths = 0
		_ground = 0


func allow_path() -> bool:
	if not active():
		return true
	_refresh_budget()
	if _paths >= 8:
		path_deferrals += 1
		return false
	_paths += 1
	return true


func allow_ground_query() -> bool:
	if not active():
		return true
	_refresh_budget()
	if _ground >= 256:
		ground_deferrals += 1
		return false
	_ground += 1
	return true


func invalidate() -> void:
	_body_frame = -1


func apply_suppression(
	battle: Skirmish, from: Vector3, to: Vector3, energy: float, shooter: RID, side: int
) -> void:
	var team: int = (
		battle.player_team if side == -1 and shooter == battle.player.get_rid() else side
	)
	if team != battle.player_team and battle.player.is_alive():
		var p_head: Vector3 = battle.player.head_marker.global_position
		var p_closest: Vector3 = Geometry3D.get_closest_point_to_segment(p_head, from, to)
		if not p_closest.is_equal_approx(from):
			var p_dist: float = p_head.distance_to(p_closest)
			if p_dist < Nerve.RADIUS:
				battle.player.suppress(
					(1.0 - p_dist / Nerve.RADIUS) * sqrt(energy / Nerve.ROUND_ENERGY) * 0.25
				)
	var slots: PackedInt32Array = (
		battle._neighbours.segment_slots(from, to, Nerve.RADIUS, battle.bots.size())
		if battle.is_physics_processing()
		else PackedInt32Array(range(battle.bots.size()))
	)
	for slot: int in slots:
		var bot: Bot = battle.bots[slot]
		if bot.soldier.team == team or not bot.soldier.is_fit():
			continue
		var head: Vector3 = bot.soldier.part("Head").global_position
		var closest: Vector3 = Geometry3D.get_closest_point_to_segment(head, from, to)
		# Closest at the very start means the stretch before this one already counted it.
		if not closest.is_equal_approx(from):
			bot.nerve.near_miss(head.distance_to(closest), energy)
