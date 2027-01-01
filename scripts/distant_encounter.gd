class_name DistantEncounter
extends RefCounted
## The local area's scene-free combat tier. Soldier records carry pose, health and weapon state.

const STEP: float = 1.0 / 6.0
const SQUAD: int = 4
const FRONTAGE: int = 48

var _routes: Dictionary[int, PackedVector3Array] = {}


func reset() -> void:
	_routes.clear()


func advance(operation: Battle, site: CampaignDepot, war: War, delta: float) -> void:
	operation.distant_remainder += delta
	while operation.distant_remainder >= STEP and operation.phase == Battle.Phase.FIGHT:
		operation.distant_remainder -= STEP
		_step(operation, site, war)


func _step(operation: Battle, site: CampaignDepot, war: War) -> void:
	var roster: Array[Ledger.Entry] = []
	var positions: PackedVector3Array = []
	var goals: PackedVector3Array = []
	var sides: PackedInt32Array = []
	var rolls: PackedFloat64Array = []
	for team: int in [Skirmish.BLUE, Skirmish.RED]:
		var source: Ledger = operation.attacker_ledger if team == 0 else operation.defender_ledger
		var count: int = 0
		var goal: Vector3 = site.spawn_of(1 - team)
		if not site.objectives.is_empty():
			goal = site.objectives[0].at
		for entry: Ledger.Entry in source.entries:
			if not entry.is_fit():
				continue
			if count >= FRONTAGE:
				break
			if entry.bot_rng == null:
				entry.bot_rng = RandomNumberGenerator.new()
				entry.bot_rng.seed = war._rng.seed ^ entry.id
			var offset: Vector3 = Vector3((count % SQUAD - 1.5) * 1.2, 0, (count % 2) * 1.2)
			if not entry.has_pose or entry.pose_site != operation.node:
				entry.position = site.spawn_of(team) + offset + Vector3.BACK * floorf(count / 4.0)
				entry.pose_site = operation.node
				entry.has_pose = true
			var squad: int = team * FRONTAGE + (count - count % SQUAD)
			if not _routes.has(squad) and site.world_queries.allow_path():
				_routes[squad] = site.path(entry.position, goal)
			roster.append(entry)
			positions.append(entry.position)
			goals.append(_waypoint(squad, entry.position, goal) + offset)
			sides.append(team)
			rolls.append(entry.bot_rng.randf())
			count += 1
	var plans: PackedVector3Array = site.world_queries.core.call(
		&"plan_distant", positions, goals, sides, rolls, STEP, 4
	)
	var hit_counts: PackedInt32Array = []
	hit_counts.resize(roster.size())
	var misses: Array[Vector2] = []
	for slot: int in roster.size():
		var entry: Ledger.Entry = roster[slot]
		var proposed: Vector3 = plans[slot * 2]
		var target: Vector3 = plans[slot * 2 + 1]
		var floor_height: float = site.floor_height(proposed)
		if not is_nan(floor_height) and absf(floor_height - proposed.y) <= 0.4:
			proposed.y = floor_height
			if entry.position.distance_squared_to(proposed) > 0.01:
				var motion: Vector3 = proposed - entry.position
				entry.facing = atan2(motion.x, motion.z)
			entry.position = proposed
		entry.nerve.temper = entry.temper
		entry.nerve.tick(STEP)
		entry.morale = entry.nerve.morale()
		if entry.weapon.tick(STEP, target.x >= 0.0 and not entry.nerve.is_pinned()):
			var enemy: int = int(target.x)
			misses.append(Vector2(enemy, maxf(0.6, target.z / 35.0)))
			hit_counts[enemy] += int(rolls[slot] < DistantRifleFit.probability(target.z))
	for event: Vector2 in misses:
		roster[int(event.x)].nerve.near_miss(event.y, 650.0)
	for slot: int in roster.size():
		if hit_counts[slot] > 0:
			var entry: Ledger.Entry = roster[slot]
			entry.health = maxf(0.0, entry.health - 38.0 * hit_counts[slot])
			var source: Ledger = (
				operation.attacker_ledger if sides[slot] == 0 else operation.defender_ledger
			)
			if entry.health < Soldier.DOWN_BELOW:
				var health: float = entry.health
				source.inflict_casualty(entry, health <= 0.0)
				entry.health = health
			else:
				entry.health_state = Ledger.HealthState.WOUNDED
	war.sync_troops_stock(operation.node)
	if operation.attacker_ledger.fit_count() == 0:
		operation.finish(war, false)
	elif operation.defender_ledger.fit_count() == 0:
		operation.finish(war, true)


func _waypoint(squad: int, position: Vector3, fallback: Vector3) -> Vector3:
	var path: PackedVector3Array = _routes.get(squad, PackedVector3Array())
	if path.is_empty():
		return fallback
	var nearest: int = 0
	for index: int in range(1, path.size()):
		if position.distance_squared_to(path[index]) < position.distance_squared_to(path[nearest]):
			nearest = index
	return path[mini(nearest + 1, path.size() - 1)]
