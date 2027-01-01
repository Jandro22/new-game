extends SceneTree
## Fits distant rifle odds to actual bot shots rather than a second dice simulation.
## Use --fixed-fps 60 so the same physics ticks run regardless of host throughput.

const SEEDS: int = 4
const DURATIONS: float = 100.0
const LAYOUTS: Array[String] = [
	Skirmish.LAYOUT,
	Skirmish.DEPOT_LAYOUT,
	"res://tools/rifle_fit_range.layout",
]
const SIDES: int = 12

var _index: int = 0
var _arena: Skirmish
var _shots := PackedInt32Array([0, 0, 0, 0])
var _hits := PackedInt32Array([0, 0, 0, 0])
var _suppression_shots := PackedInt32Array([0, 0, 0, 0])
var _suppression_hits := PackedInt32Array([0, 0, 0, 0])
var _counted: Dictionary[int, bool] = {}


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	_shots.fill(0)
	_hits.fill(0)
	_suppression_shots.fill(0)
	_suppression_hits.fill(0)
	_counted.clear()
	_arena = Skirmish.new()
	_arena.rng_seed = 27 + _index % SEEDS
	_arena.layout_path = LAYOUTS[_index / SEEDS]
	_arena.squad_size = SIDES
	_arena.player_team = -1
	_arena.mortars_enabled = false
	root.add_child(_arena)
	_arena.player.position += Vector3.UP * 300.0
	_arena.player.set_physics_process(false)
	for bot: Bot in _arena.bots:
		bot.weapon = Weapon.make(Weapon.Kind.RIFLE, true)
		bot.weapon.spares = Skirmish.MAGAZINES
		bot.grenades = 0
	_arena.projectiles.launched.connect(_record_shot)
	_arena.projectiles.impacted.connect(_record_hit)


func _physics_process(_delta: float) -> bool:
	if _arena == null or _arena.elapsed_time < DURATIONS and _arena.result == "":
		return false
	print(
		(
			JSON
			. stringify(
				{
					"layout": LAYOUTS[_index / SEEDS],
					"seed": _arena.rng_seed,
					"shots": Array(_shots),
					"hits": Array(_hits),
					"suppressive_shots": Array(_suppression_shots),
					"suppressive_hits": Array(_suppression_hits),
					"holdout": _index % SEEDS == SEEDS - 1,
					"time": _arena.elapsed_time,
					"casualties": _arena.casualties_count,
				}
			)
		)
	)
	root.remove_child(_arena)
	_arena.queue_free()
	_arena = null
	_index += 1
	if _index == LAYOUTS.size() * SEEDS:
		quit()
	else:
		_start.call_deferred()
	return false


func _record_shot(bullet: ProjectileWorld.Projectile) -> void:
	if bullet.aim_range >= 0.0:
		var shots: PackedInt32Array = _suppression_shots if bullet.suppressive else _shots
		shots[DistantRifleFit.band(bullet.aim_range)] += 1


func _record_hit(impact: ProjectileWorld.Impact) -> void:
	var bullet: ProjectileWorld.Projectile = impact.round
	var struck: SoldierPart = impact.collider as SoldierPart
	if struck == null or bullet.aim_range < 0.0 or impact.damage <= 0.0:
		return
	var owner: Soldier = struck.get_parent() as Soldier
	if owner == null or owner.team == bullet.side or _counted.has(bullet.get_instance_id()):
		return
	_counted[bullet.get_instance_id()] = true
	var hits: PackedInt32Array = _suppression_hits if bullet.suppressive else _hits
	hits[DistantRifleFit.band(bullet.aim_range)] += 1
