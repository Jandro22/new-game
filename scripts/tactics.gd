class_name Tactics
extends RefCounted
## A soldier's slower choices: stance, which weapon, smoke, drones and getting over obstacles.

const SMOKE_BEYOND: float = 18.0
const SMOKE_PRESSURE: float = 0.35


static func think(bot: Bot, battle: Skirmish) -> void:
	var soldier: Soldier = bot.soldier
	_mind_wrecks(battle)
	bot.armour = null
	if _launcher(bot) != null and not _launcher(bot).is_dry():
		bot.armour = RoleTactics.armour(bot, battle)
		if bot.armour != null:
			_swap_to(bot, true)
			return
	if bot.target == null or not is_instance_valid(bot.target):
		bot.low_firing = false
		bot.prone = bot.prone and bot.state != Bot.State.MOVE
		_swap_to(bot, false)
		_mind_drone(bot, battle)
		return
	var aim: Vector3 = bot.target.global_position
	var distance: float = soldier.position.distance_to(aim)
	var forward: Vector3 = Vector3(aim.x - soldier.position.x, 0.0, aim.z - soldier.position.z)
	var low: Vector3 = soldier.position + Vector3.UP * Bot.LOW_MUZZLE
	bot.low_firing = battle.clear_line(low + forward.normalized() * 0.55, aim)
	var exposed: bool = not bot.is_protected(soldier.position)
	var flat: Vector3 = soldier.position + Vector3.UP * Bot.PRONE_MUZZLE
	var steadied: bool = bot.weapon.kind in [Weapon.Kind.LMG, Weapon.Kind.DMR]
	bot.prone = (
		bot.state != Bot.State.MOVE
		and exposed
		and distance > (Bot.PRONE_BEYOND * (0.6 if steadied else 1.0))
		and battle.clear_line(flat, aim)
	)
	_swap_to(bot, _worth_a_rocket(bot, battle, aim, distance))
	if (
		bot.smokes > 0
		and bot.nerve.suppression() > SMOKE_PRESSURE
		and distance > SMOKE_BEYOND
		and exposed
	):
		var from: Vector3 = soldier.position + Vector3.UP * 1.5
		if battle.projectiles.throw_grenade(from, forward.normalized(), true):
			bot.smokes -= 1


## With nobody else in sight, some soldiers try to shoot the enemy's drone out of the sky.
static func _mind_drone(bot: Bot, battle: Skirmish) -> void:
	var drone: MeshInstance3D = battle.fire_support.drone_against(bot.soldier.team)
	if drone == null or bot.rng.randf() > 0.3:
		return
	if battle.clear_line(bot.soldier.position + Vector3.UP * Bot.STAND_EYE, drone.position):
		bot.watch(drone.position - Vector3.UP * 1.2)


## Cover that a burnt-out truck now lies across is no longer to be had.
static func _mind_wrecks(battle: Skirmish) -> void:
	for truck: Truck in Truck.all:
		if truck.knocked_out() and not truck.wreck_noted:
			truck.wreck_noted = true
			battle.cover.spoil(truck.global_position, 3.5)


static func _worth_a_rocket(bot: Bot, battle: Skirmish, aim: Vector3, distance: float) -> bool:
	var launcher: Weapon = _launcher(bot)
	if launcher == null or launcher.is_dry():
		return false
	if distance < Loadout.LAUNCH_NEAR or distance > Loadout.LAUNCH_FAR:
		return false
	# Rockets are too few to spend on one soldier.
	if RoleTactics.crowd(bot, battle, aim) < 2:
		return false
	var from: Vector3 = bot.soldier.position
	var ahead: Vector3 = (aim - from).normalized()
	for other: Bot in battle.bots:
		var body: Soldier = other.soldier
		if body.team != bot.soldier.team or not body.is_fit():
			continue
		# Nobody near the burst, and nobody in the backblast.
		if body.position.distance_to(aim) < 10.0:
			return false
		if Backblast.damage(from, ahead, body.position) > 0.0:
			return false
	return true


static func _launcher(bot: Bot) -> Weapon:
	if bot.weapon.kind == Weapon.Kind.LAUNCHER:
		return bot.weapon
	var slung: Weapon = bot.weapon.holstered
	return slung if slung != null and slung.kind == Weapon.Kind.LAUNCHER else null


static func _swap_to(bot: Bot, launcher: bool) -> void:
	if _launcher(bot) != null and (bot.weapon.kind == Weapon.Kind.LAUNCHER) != launcher:
		bot.weapon = Loadout.swap(bot.weapon)


## Waypoints over a waist-high obstacle when walking round it would be much farther.
static func vault(
	soldier: Soldier, battle: Skirmish, goal: Vector3, route: PackedVector3Array
) -> Array[Vector3]:
	var way: Array[Vector3] = []
	var start: Vector3 = soldier.position
	var direct: Vector3 = Vector3(goal.x - start.x, 0.0, goal.z - start.z)
	if direct.length() > 16.0 or _length(route) < direct.length() * 1.7 + 3.0:
		return way
	var forward: Vector3 = direct.normalized()
	for step: int in range(1, int(direct.length())):
		var near: Vector3 = start + forward * (step - 1.0)
		var far: Vector3 = near + forward * 1.8
		var waist: Vector3 = Vector3.UP * 0.5
		if battle.clear_line(near + waist, far + waist):
			continue
		var over: Vector3 = Vector3.UP * 1.35
		var floor_near: float = battle.floor_height(near)
		var floor_far: float = battle.floor_height(far)
		if (
			battle.clear_line(near + over, far + over)
			and absf(floor_near - start.y) < 0.4
			and absf(floor_far - start.y) < 0.4
		):
			way = [near, near + over, far + over, Vector3(far.x, floor_far, far.z)]
		break
	return way


static func _length(route: PackedVector3Array) -> float:
	var total: float = 0.0
	for i: int in range(1, route.size()):
		total += route[i - 1].distance_to(route[i])
	return total
