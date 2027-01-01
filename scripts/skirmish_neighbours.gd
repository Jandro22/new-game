class_name SkirmishNeighbours
extends RefCounted
## Captures candidate geometry before the bot loop. Combat and movement still run in Skirmish.

var _grid: RefCounted
var _active: bool = false
var _positions: PackedVector3Array
var _chests: PackedVector3Array
var _heads: PackedVector3Array


func _init() -> void:
	if ClassDB.class_exists(&"BotNeighbourGrid"):
		_grid = ClassDB.instantiate(&"BotNeighbourGrid") as RefCounted


func begin_tick(bots: Array[Bot], player: Player, player_team: int) -> void:
	if _grid == null:
		return
	var count: int = bots.size()
	var positions: PackedVector3Array
	var teams: PackedInt32Array
	positions.resize(count + 1)
	_chests.resize(count + 1)
	_heads.resize(count + 1)
	teams.resize(count + 1)
	for slot: int in count:
		var bot: Bot = bots[slot]
		var soldier: Soldier = bot.soldier
		positions[slot] = soldier.position
		teams[slot] = -1
		if soldier.is_fit() and not bot.nerve.surrendered:
			_chests[slot] = soldier.part("Chest").global_position
			_heads[slot] = soldier.part("Head").global_position
			teams[slot] = soldier.team
	positions[count] = player.position
	_chests[count] = player.chest_marker.global_position
	_heads[count] = player.head_marker.global_position
	teams[count] = (player_team if player_team >= 0 else 2) if player.is_alive() else -1
	_positions = positions
	_grid.call(&"rebuild", positions, _chests, teams)
	_active = true


func end_tick() -> void:
	_active = false


func _nearby(center: Vector3, radius: float, count: int) -> PackedInt32Array:
	if _active:
		var slots: PackedInt32Array = _grid.call(&"nearby", center, radius)
		# The player is the last sight candidate and is handled separately by radius users.
		if not slots.is_empty() and slots[-1] == count:
			slots.resize(slots.size() - 1)
		return slots
	return PackedInt32Array(range(count))


func _position(slot: int, soldier: Soldier) -> Vector3:
	return _positions[slot] if _active else soldier.position


func _target_part(slot: int, bots: Array[Bot], player: Player, head: bool) -> Node3D:
	if slot == bots.size():
		return player.head_marker if head else player.chest_marker
	return bots[slot].soldier.part("Head" if head else "Chest")


func visible_enemy(
	watcher: Soldier, bots: Array[Bot], player: Player, clear_line: Callable, player_team: int
) -> Node3D:
	var eye: Vector3 = watcher.position + Vector3.UP * Bot.STAND_EYE
	if _active:
		var ordered: PackedInt32Array = _grid.call(&"sight_order", eye, watcher.team)
		for slot: int in ordered:
			if clear_line.call(eye, _chests[slot]):
				return _target_part(slot, bots, player, false)
			if clear_line.call(eye, _heads[slot]):
				return _target_part(slot, bots, player, true)
		return null
	var seen: Node3D = null
	var nearest: float = INF
	var candidates: Array[Array] = []
	for bot: Bot in bots:
		var other: Soldier = bot.soldier
		if other.team != watcher.team and other.is_fit() and not bot.nerve.surrendered:
			candidates.append([other.part("Chest"), other.part("Head")])
	if watcher.team != player_team and player.is_alive():
		candidates.append([player.chest_marker, player.head_marker])
	for points: Array in candidates:
		var distance: float = eye.distance_to((points[0] as Node3D).global_position)
		if distance >= nearest:
			continue
		for point: Node3D in points:
			if clear_line.call(eye, point.global_position):
				seen = point
				nearest = distance
				break
	return seen


func heart(
	soldier: Soldier, bots: Array[Bot], player: Player, radius: float, player_team: int
) -> float:
	var lift: float = 0.0
	if (
		soldier.team == player_team
		and player.is_alive()
		and player.position.distance_to(soldier.position) < radius
	):
		lift = 0.2
	for slot: int in _nearby(soldier.position, radius, bots.size()):
		var bot: Bot = bots[slot]
		var other: Soldier = bot.soldier
		if (
			other != soldier
			and other.team == soldier.team
			and other.is_fit()
			and bot.nerve.temper == Nerve.Temper.FIGHTER
			and not bot.nerve.broken
			and not bot.nerve.is_pinned()
			and _position(slot, other).distance_to(soldier.position) < radius
		):
			return 0.3
	return lift


func crowding(soldier: Soldier, spacing: float, bots: Array[Bot], player: Player) -> Vector3:
	var push: Vector3 = Vector3.ZERO
	var others: Array[Vector3] = [player.position]
	for slot: int in _nearby(soldier.position, spacing, bots.size()):
		var bot: Bot = bots[slot]
		if bot.soldier != soldier and bot.soldier.is_fit():
			others.append(_position(slot, bot.soldier))
	for other: Vector3 in others:
		var away: Vector3 = soldier.position - other
		# People on another floor are not in the way.
		if absf(away.y) > 1.5:
			continue
		away.y = 0.0
		var distance: float = away.length()
		if distance > 0.001 and distance < spacing:
			push += away / distance * (spacing - distance)
	return push


func is_encircled(soldier: Soldier, bots: Array[Bot]) -> bool:
	var dirs: Array[Vector3] = []
	for slot: int in _nearby(soldier.position, 22.0, bots.size()):
		var bot: Bot = bots[slot]
		if bot.soldier.team == soldier.team or not bot.soldier.is_fit() or bot.nerve.surrendered:
			continue
		var to_enemy: Vector3 = _position(slot, bot.soldier) - soldier.position
		to_enemy.y = 0.0
		var distance: float = to_enemy.length()
		if distance < 22.0 and distance > 0.1:
			var direction: Vector3 = to_enemy / distance
			for previous: Vector3 in dirs:
				if previous.dot(direction) < 0.2:
					return true
			dirs.append(direction)
	return false
