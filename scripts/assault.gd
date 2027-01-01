class_name Assault
extends RefCounted
## The rules of an attack: which objective is next, who holds it, and when the attack has failed.

const OBJECTIVE_TIME: float = 20.0
const CAPTURE_RANGE: float = 16.0
## With no casualty or new ground for this long, every attacking team closes on the objective.
const PUSH_AFTER: float = 40.0
## And for this long, the attack has failed.
const STALL_LIMIT: float = 120.0

## Attackers with nothing in sight wait this long before closing, so the player can join them.
var delay: float = 0.0
var stall_time: float = 0.0
var _losses: int = 0
var _best: float = 0.0


## The objective now being fought over, or -1 when there is none left.
static func front(field: Skirmish) -> int:
	if field.defender_team < 0:
		return -1
	for i: int in field.objectives.size():
		if field.objective_owner[i] != 1 - field.defender_team:
			return i
	return -1


## Attackers (x) and defenders (y) able to fight within reach of an objective.
static func presence(field: Skirmish, index: int) -> Vector2i:
	var attacker: int = 1 - field.defender_team if field.defender_team >= 0 else Skirmish.BLUE
	var at: Vector3 = field.objectives[index].at
	var counts: Vector2i = Vector2i.ZERO
	var player: Player = field.player
	if field.player_team >= 0 and player.is_alive():
		if player.position.distance_to(at) <= CAPTURE_RANGE:
			counts += Vector2i(1, 0) if field.player_team == attacker else Vector2i(0, 1)
	for bot: Bot in field.bots:
		if not bot.soldier.is_fit() or bot.nerve.surrendered:
			continue
		if bot.soldier.position.distance_to(at) <= CAPTURE_RANGE:
			counts += Vector2i(1, 0) if bot.soldier.team == attacker else Vector2i(0, 1)
	return counts


## Sends teams on from ground already taken, and everyone forward once the attack stalls.
func direct(field: Skirmish) -> void:
	var next: int = front(field)
	if next < 0:
		return
	var taken: Array[String] = []
	for i: int in next:
		taken.append(field.objectives[i].name.to_lower())
	var objective: Layout.Objective = field.objectives[next]
	field.orders.follow_front(
		objective.name.to_lower(), objective.at, taken, 1 - field.defender_team, is_pushing()
	)


## Only a casualty or ground never gained before counts, so every fight has to end.
func step(field: Skirmish, delta: float) -> void:
	var next: int = front(field)
	if next < 0:
		return
	var gained: float = next * OBJECTIVE_TIME + field.objective_progress[next]
	var losses: int = field.casualties_count[Skirmish.BLUE] + field.casualties_count[Skirmish.RED]
	if losses != _losses or gained > _best:
		_losses = losses
		_best = maxf(gained, _best)
		stall_time = 0.0
	else:
		stall_time += delta


func is_pushing() -> bool:
	return stall_time >= PUSH_AFTER


func has_failed() -> bool:
	return stall_time >= STALL_LIMIT


func reset() -> void:
	stall_time = 0.0
	_losses = 0
	_best = 0.0


func snapshot() -> Array:
	return [stall_time, _losses, _best]


func restore(state: Array) -> void:
	reset()
	if state.size() == 3:
		stall_time = state[0]
		_losses = state[1]
		_best = state[2]
