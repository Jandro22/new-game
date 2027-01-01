class_name Prisoners
extends RefCounted
## What becomes of a soldier who gives up: the weapon goes down and the hands go up, the nearest
## enemy marches them back, and a friend who reaches them unguarded sets them free.

const TAKE_RANGE: float = 10.0
const FREE_RANGE: float = 3.0
const GUARD_RANGE: float = 12.0
const WALK_SPEED: float = 1.4


static func step(bot: Bot, battle: Skirmish, delta: float) -> void:
	var soldier: Soldier = bot.soldier
	if not soldier.surrendered:
		soldier.surrendered = true
		bot.prone = false
		soldier.set_prone(false)
		soldier.set_motion(0.0, 0.0, 0.0)
		soldier.set_aim(0.0)
	if soldier.record != null and soldier.record.health_state == Ledger.HealthState.CAPTURED:
		return
	if _freed(bot, battle):
		return
	if not _guards(soldier, bot.captor, TAKE_RANGE):
		bot.captor = _captor(bot, battle)
	if bot.captor == null:
		return
	var home: Vector3 = battle.spawn_of(1 - soldier.team)
	var toward: Vector3 = home - soldier.position
	toward.y = 0.0
	if toward.length() < 4.0:
		if soldier.record != null:
			soldier.record.health_state = Ledger.HealthState.CAPTURED
		return
	var next: Vector3 = soldier.position + toward.normalized() * WALK_SPEED * delta
	var height: float = battle.floor_height(next)
	if is_nan(height) or absf(height - next.y) > Bot.MAX_STEP:
		return
	next.y = height
	soldier.position = next
	soldier.rotation.y = atan2(toward.x, toward.z)
	soldier.set_motion(0.0, soldier.position.length() * 4.0, 0.6)


static func _guards(soldier: Soldier, captor: Node3D, within: float) -> bool:
	if captor == null or not is_instance_valid(captor):
		return false
	var guard: Soldier = captor as Soldier
	if guard != null and not guard.is_fit():
		return false
	return captor.position.distance_to(soldier.position) < within


static func _captor(bot: Bot, battle: Skirmish) -> Node3D:
	var soldier: Soldier = bot.soldier
	var best: Node3D = null
	var nearest: float = TAKE_RANGE
	for other: Bot in battle.bots:
		var body: Soldier = other.soldier
		if body.team == soldier.team or not body.is_fit() or other.nerve.surrendered:
			continue
		var distance: float = body.position.distance_to(soldier.position)
		if distance < nearest:
			nearest = distance
			best = body
	var player: Player = battle.player
	if battle.player_team >= 0 and battle.player_team != soldier.team and player.is_alive():
		if player.position.distance_to(soldier.position) < nearest:
			best = player
	# The prisoner's magazines go to whoever takes them.
	var taker: Soldier = best as Soldier
	if taker != null and bot.weapon.spares > 0:
		for other: Bot in battle.bots:
			if other.soldier == taker and other.weapon.kind == bot.weapon.kind:
				other.weapon.spares += bot.weapon.spares
				bot.weapon.spares = 0
	return best


static func _freed(bot: Bot, battle: Skirmish) -> bool:
	var soldier: Soldier = bot.soldier
	var friend: bool = false
	for other: Bot in battle.bots:
		var body: Soldier = other.soldier
		if body == soldier or not body.is_fit() or other.nerve.surrendered:
			continue
		var distance: float = body.position.distance_to(soldier.position)
		if body.team != soldier.team and distance < GUARD_RANGE:
			return false
		friend = friend or (body.team == soldier.team and distance < FREE_RANGE)
	if not friend:
		return false
	bot.nerve.surrendered = false
	bot.nerve.broken = false
	bot.captor = null
	bot.weapon.spares = maxi(bot.weapon.spares, 1)
	soldier.surrendered = false
	soldier.set_motion(0.01, 0.0, 0.0)
	return true
