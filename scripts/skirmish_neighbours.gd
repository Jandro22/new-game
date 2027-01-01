class_name SkirmishNeighbours
extends RefCounted
## Captures candidate geometry before the bot loop. Combat and movement still run in Skirmish.

var _grid: RefCounted
var _active: bool = false
var _positions: PackedVector3Array
var _chests: PackedVector3Array
var _heads: PackedVector3Array
var _seen: Dictionary[int, int] = {}


func _init() -> void:
	if ClassDB.class_exists(&"BotNeighbourGrid"):
		_grid = ClassDB.instantiate(&"BotNeighbourGrid") as RefCounted


func begin_tick(
	bots: Array[Bot], player: Player, player_team: int, queries: BotWorldQueries, delta: float
) -> void:
	if _grid == null:
		return
	var count: int = bots.size()
	var positions: PackedVector3Array
	var teams: PackedInt32Array
	var requests: PackedInt32Array = []
	var goals: PackedVector3Array = []
	var tactics: PackedVector3Array = []
	var speeds: PackedFloat64Array = []
	var fit: PackedInt32Array = []
	goals.resize(count)
	tactics.resize(count)
	speeds.resize(count)
	fit.resize(count)
	_seen.clear()
	positions.resize(count + 1)
	_chests.resize(count + 1)
	_heads.resize(count + 1)
	teams.resize(count + 1)
	for slot: int in count:
		var bot: Bot = bots[slot]
		var soldier: Soldier = bot.soldier
		positions[slot] = soldier.position
		fit[slot] = int(soldier.is_fit())
		goals[slot] = bot.motion_waypoint()
		speeds[slot] = Bot.RUN_SPEED * (Bot.HURT_SPEED if soldier.health < 100.0 else 1.0)
		bot.planned_goal = Vector3.INF
		bot.planned_tactics = Vector3.INF
		bot.detail = (
			Bot.Detail.REDUCED
			if (
				soldier.position.distance_squared_to(player.position)
				> (55.0 * 55.0 if bot.detail == Bot.Detail.FULL else 47.0 * 47.0)
			)
			else Bot.Detail.FULL
		)
		tactics[slot] = Vector3(
			bot.state, bot._timer, int(bot.nerve.is_pinned() or bot.nerve.broken)
		)
		teams[slot] = -1
		if soldier.is_fit() and not bot.nerve.surrendered:
			_chests[slot] = soldier.part("Chest").global_position
			_heads[slot] = soldier.part("Head").global_position
			teams[slot] = soldier.team
			if bot._think <= delta and queries.covers(soldier.position, soldier.position):
				requests.append(slot)
	positions[count] = player.position
	_chests[count] = player.chest_marker.global_position
	_heads[count] = player.head_marker.global_position
	teams[count] = (player_team if player_team >= 0 else 2) if player.is_alive() else -1
	_positions = positions
	_grid.call(&"rebuild", positions, _chests, teams)
	if queries.active():
		var results: PackedInt32Array = queries.core.call(
			&"observe", positions, _chests, _heads, teams, requests, Bot.STAND_EYE, 4
		)
		for index: int in results.size():
			_seen[bots[requests[index]].soldier.soldier_id()] = results[index]
		var motions: PackedVector3Array = queries.core.call(
			&"plan_motion", positions, goals, fit, speeds, tactics, delta, Bot.SPACING, 4
		)
		for slot: int in count:
			var bot: Bot = bots[slot]
			bot.planned_goal = goals[slot]
			bot.planned_start = positions[slot]
			bot.planned_motion = motions[slot * 3]
			bot.planned_spacing = motions[slot * 3 + 1]
			bot.planned_tactics = motions[slot * 3 + 2]
			bot.planned_expired = bot._timer <= delta
	_active = true


func end_tick() -> void:
	_active = false


func segment_slots(from: Vector3, to: Vector3, radius: float, count: int) -> PackedInt32Array:
	if _grid == null or _positions.size() != count + 1:
		return PackedInt32Array(range(count))
	var flat: Vector2 = Vector2(to.x - from.x, to.z - from.z)
	var slots: PackedInt32Array = _grid.call(
		&"nearby", (from + to) * 0.5, flat.length() * 0.5 + radius + 0.8
	)
	if not slots.is_empty() and slots[-1] == count:
		slots.resize(slots.size() - 1)
	return slots


func _nearby(center: Vector3, radius: float, count: int) -> PackedInt32Array:
	if _active:
		var slots: PackedInt32Array = _grid.call(&"nearby", center, radius)
		# The player is the last sight candidate and is handled separately by radius users.
		if not slots.is_empty() and slots[-1] == count:
			slots.resize(slots.size() - 1)
		return slots
	return PackedInt32Array(range(count))


func can_occupy(body: Soldier, next: Vector3, bots: Array[Bot], player: Player) -> bool:
	for slot: int in _nearby(next, 0.75, bots.size()):
		var other: Soldier = bots[slot].soldier
		if (
			other != body
			and other.is_fit()
			and _closes_overlap(body.position, next, other.position)
		):
			return false
	return (
		not player.is_alive()
		or player.seat != null
		or not _closes_overlap(body.position, next, player.position)
	)


static func _closes_overlap(from: Vector3, to: Vector3, center: Vector3) -> bool:
	if absf(to.y - center.y) > 0.95:
		return false
	var prior: float = Vector2(from.x - center.x, from.z - center.z).length_squared()
	var next: float = Vector2(to.x - center.x, to.z - center.z).length_squared()
	return next < 0.55 * 0.55 and next < prior


func slots_at(center: Vector3, radius: float, count: int) -> PackedInt32Array:
	return _nearby(center, radius, count)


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
		var key: int = watcher.soldier_id()
		if _seen.has(key):
			var choice: int = _seen[key]
			if choice < 0:
				return null
			var slot: int = choice >> 1
			if clear_line.call(eye, _heads[slot] if choice & 1 else _chests[slot]):
				return _target_part(slot, bots, player, bool(choice & 1))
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
