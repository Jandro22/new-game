extends SceneTree
## Paired fixed-tick skirmishes. Pass an alternate seed count after -- for a short smoke run.

const SQUAD_SIZE: int = 8
const END_TICK: int = 1500
const DEFAULT_SEEDS: int = 30

var _seeds: int
var _run: int = 0
var _ticks: int = 0
var _fight: Skirmish
var _hits: Dictionary[int, bool] = {}
var _pin: Dictionary[Bot, float] = {}
var _break: Dictionary[Bot, float] = {}


func _initialize() -> void:
	if not ClassDB.class_exists(&"BotCombatCore"):
		quit(1)
		return
	_seeds = (
		int(OS.get_cmdline_user_args()[0])
		if not OS.get_cmdline_user_args().is_empty()
		else DEFAULT_SEEDS
	)
	_start.call_deferred()


func _start() -> void:
	if _fight != null:
		root.remove_child(_fight)
		_fight.free()
		_fight = null
	_hits.clear()
	_pin.clear()
	_break.clear()
	if _run >= _seeds * 2:
		quit()
		return
	_ticks = 0
	_fight = Skirmish.new()
	_fight.rng_seed = (_run >> 1) + 1
	_fight.squad_size = SQUAD_SIZE
	_fight.mortars_enabled = false
	if _run % 2 == 0:
		_fight.world_queries.enabled = false
		_fight._neighbours._grid = null
	root.add_child(_fight)
	_fight.player.no_respawn = true
	_fight.player.hurt(1000.0)
	_fight.projectiles.impacted.connect(_impact)


func _impact(hit: ProjectileWorld.Impact) -> void:
	var part: SoldierPart = hit.collider as SoldierPart
	if part != null and hit.round.side != (part.get_parent() as Soldier).team:
		_hits[hit.round.get_instance_id()] = true


func _physics_process(_delta: float) -> bool:
	if _fight == null:
		return false
	_ticks += 1
	if _ticks < END_TICK and _fight.result.is_empty():
		for bot: Bot in _fight.bots:
			if bot.nerve.is_pinned() and not _pin.has(bot):
				_pin[bot] = _fight.elapsed_time
			if bot.nerve.broken and not _break.has(bot):
				_break[bot] = _fight.elapsed_time
		return false
	_fight.set_physics_process(false)
	_fight.projectiles.set_physics_process(false)
	var shots: int = _fight.shots_fired[0] + _fight.shots_fired[1]
	print(
		(
			"PAIR "
			+ (
				JSON
				. stringify(
					{
						"seed": _fight.rng_seed,
						"native": _run % 2 == 1,
						"blue_casualties": float(_fight.casualties_count[0]) / (SQUAD_SIZE - 1),
						"red_casualties": float(_fight.casualties_count[1]) / SQUAD_SIZE,
						"hit_rate": float(_hits.size()) / maxi(shots, 1),
						"pin": _pin.values(),
						"break": _break.values(),
					}
				)
			)
		)
	)
	_run += 1
	_start.call_deferred()
	return false
