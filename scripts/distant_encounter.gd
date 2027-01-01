class_name DistantEncounter
extends RefCounted
## The local area's scene-free combat tier. Soldier records carry pose, health and weapon state.

const STEP: float = 1.0 / 6.0
const SQUAD: int = 4
const FRONTAGE: int = 48
## A squad's halves take turns to move and to cover, this many seconds each.
const BOUND: float = 5.0
const FLANK_WIDTH: float = 22.0
const GRENADE_RANGE: float = 18.0
const GRENADE_ODDS: float = 0.004
const MORTAR_PERIOD: float = 30.0
const MORTAR_KILL: float = 5.0

var _routes: Dictionary[int, PackedVector3Array] = {}
var _time: float = 0.0
var _withdrawn: PackedFloat64Array = [0.0, 0.0]


func reset() -> void:
	_routes.clear()
	_time = 0.0
	_withdrawn = [0.0, 0.0]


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
			if not entry.is_fit() or entry.nerve.surrendered:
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
			var heading: Vector3 = _waypoint(squad, entry.position, goal) + offset
			heading += _flank(count / SQUAD, entry.position, goal)
			# The covering half stays put while the other bounds forward.
			var moving: bool = (int(_time / BOUND) + int(count % SQUAD < 2)) % 2 == 0
			goals.append(heading if moving and not entry.nerve.broken else entry.position)
			sides.append(team)
			rolls.append(entry.bot_rng.randf())
			count += 1
	var plans: PackedVector3Array = site.world_queries.core.call(
		&"plan_distant", positions, goals, sides, rolls, STEP, 4
	)
	_time += STEP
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
		entry.nerve.low_supply = entry.weapon.spares <= 1
		entry.nerve.breaks(entry.bot_rng, STEP)
		entry.morale = entry.nerve.morale()
		if entry.weapon.tick(
			STEP,
			(
				target.x >= 0.0
				and not entry.nerve.is_pinned()
				and not entry.nerve.broken
				and not entry.nerve.surrendered
			)
		):
			var enemy: int = int(target.x)
			misses.append(Vector2(enemy, maxf(0.6, target.z / 35.0)))
			var odds: float = DistantRifleFit.probability(target.z)
			hit_counts[enemy] += int(rolls[slot] < odds)
			if target.z < GRENADE_RANGE and entry.bot_rng.randf() < GRENADE_ODDS:
				_fragments(site.clear_line, roster, roster[enemy].position, 4.0, hit_counts)
	_mortars(site.clear_line, roster, sides, hit_counts)
	for event: Vector2 in misses:
		roster[int(event.x)].nerve.near_miss(event.y, 650.0)
	var casualties: PackedInt32Array = [0, 0]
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
				casualties[sides[slot]] += 1
			else:
				entry.health_state = Ledger.HealthState.WOUNDED
	for slot: int in roster.size():
		if casualties[sides[slot]] > 0 and roster[slot].is_fit():
			roster[slot].nerve.casualty(
				float(casualties[sides[slot]]) / maxf(1.0, float(roster.size()))
			)
	var beaten: Array[bool] = [false, false]
	for team: int in 2:
		var source: Ledger = operation.attacker_ledger if team == 0 else operation.defender_ledger
		beaten[team] = _side_beaten(team, source)
	war.sync_troops_stock(operation.node)
	if beaten[0]:
		operation.finish(war, false)
	elif beaten[1]:
		operation.finish(war, true)


func _side_beaten(team: int, source: Ledger) -> bool:
	var fit: int = 0
	var broken: int = 0
	for entry: Ledger.Entry in source.entries:
		if entry.is_fit() and not entry.nerve.surrendered:
			fit += 1
			broken += int(entry.nerve.broken)
	_withdrawn[team] = _withdrawn[team] + STEP if fit > 0 and broken == fit else 0.0
	return fit == 0 or _withdrawn[team] >= Skirmish.WITHDRAWN_TIME


## Every third squad swings wide, left or right, until it is close.
func _flank(squad: int, from: Vector3, goal: Vector3) -> Vector3:
	var toward: Vector3 = Vector3(goal.x - from.x, 0.0, goal.z - from.z)
	if squad % 3 == 0 or toward.length() < 35.0:
		return Vector3.ZERO
	var side: float = 1.0 if squad % 3 == 1 else -1.0
	return toward.normalized().cross(Vector3.UP) * side * FLANK_WIDTH


## Each side with a section to spare drops a bomb on the other from time to time.
func _mortars(
	clear_line: Callable,
	roster: Array[Ledger.Entry],
	sides: PackedInt32Array,
	hit_counts: PackedInt32Array
) -> void:
	for team: int in 2:
		var now: float = _time + team * MORTAR_PERIOD * 0.5
		if int(now / MORTAR_PERIOD) == int((now - STEP) / MORTAR_PERIOD):
			continue
		var enemies: Array[int] = []
		for slot: int in roster.size():
			if sides[slot] != team:
				enemies.append(slot)
		if enemies.is_empty() or roster.size() - enemies.size() < 5:
			continue
		var dice: RandomNumberGenerator = null
		for slot: int in roster.size():
			if sides[slot] == team and roster[slot].bot_rng != null:
				dice = roster[slot].bot_rng
				break
		if dice == null:
			continue
		var aim: Vector3 = roster[enemies[dice.randi() % enemies.size()]].position
		aim += Vector3(dice.randf_range(-5.0, 5.0), 0.0, dice.randf_range(-5.0, 5.0))
		_fragments(clear_line, roster, aim, MORTAR_KILL, hit_counts)


## A burst suppresses nearby soldiers on both sides; solid cover stops fragments.
func _fragments(
	clear_line: Callable,
	roster: Array[Ledger.Entry],
	at: Vector3,
	lethal: float,
	hit_counts: PackedInt32Array
) -> void:
	for slot: int in roster.size():
		var distance: float = roster[slot].position.distance_to(at)
		if distance > lethal * 3.0:
			continue
		roster[slot].nerve.near_miss(minf(distance * 0.2, Nerve.RADIUS - 0.1), 650.0)
		if clear_line.call(at + Vector3.UP * 0.2, roster[slot].position + Vector3.UP):
			hit_counts[slot] += int(distance < lethal) + int(distance < lethal * 0.4)


func _waypoint(squad: int, position: Vector3, fallback: Vector3) -> Vector3:
	var path: PackedVector3Array = _routes.get(squad, PackedVector3Array())
	if path.is_empty():
		return fallback
	var nearest: int = 0
	for index: int in range(1, path.size()):
		if position.distance_squared_to(path[index]) < position.distance_squared_to(path[nearest]):
			nearest = index
	return path[mini(nearest + 1, path.size() - 1)]
