extends SceneTree
## Stage 4: Runs the real 3D Skirmish firefight headlessly across regimes (meeting, defense,
## assault), squad/platoon sizes, and mortars off/on. Separates rifle and mortar casualties.
## Usage: godot --headless --path . -s res://tools/calibrate_skirmish.gd

const MAX_SECONDS: float = 180.0
const SEEDS: Array[int] = [1, 2]
const SQUAD_SIZES: Array[int] = [4, 8]
const REGIMES: Array[String] = ["meeting", "defense", "assault"]
const TIME_SCALE: float = 8.0

var _configs: Array[Dictionary] = []
var _index: int = 0
var _skirmish: Skirmish = null


func _init() -> void:
	Engine.time_scale = TIME_SCALE
	Engine.physics_ticks_per_second = int(60.0 * TIME_SCALE)
	Engine.max_physics_steps_per_frame = 32
	for regime: String in REGIMES:
		for mortars: bool in [false, true]:
			for sz: int in SQUAD_SIZES:
				for s: int in SEEDS:
					_configs.append({"regime": regime, "size": sz, "seed": s, "mortars": mortars})
	_start_next()


func _start_next() -> void:
	if _skirmish != null:
		root.remove_child(_skirmish)
		_skirmish.queue_free()
	var cfg: Dictionary = _configs[_index]
	_skirmish = Skirmish.new()
	_skirmish.rng_seed = int(cfg["seed"])
	_skirmish.squad_size = int(cfg["size"])
	_skirmish.mortars_enabled = bool(cfg["mortars"])
	root.add_child(_skirmish)


func _physics_process(_delta: float) -> bool:
	if _skirmish == null:
		return true
	if _skirmish.result != "" or _skirmish.elapsed_time >= MAX_SECONDS:
		_record()
		_index += 1
		if _index >= _configs.size():
			quit(0)
			return true
		_start_next()
	return false


func _record() -> void:
	var cfg: Dictionary = _configs[_index]
	var shots: int = _skirmish.shots_fired[0] + _skirmish.shots_fired[1]
	var r_cas: int = _skirmish.rifle_casualties[0] + _skirmish.rifle_casualties[1]
	var m_cas: int = _skirmish.mortar_casualties[0] + _skirmish.mortar_casualties[1]
	var wounded: int = _skirmish.wounded_count[0] + _skirmish.wounded_count[1]
	var killed: int = _skirmish.killed_count[0] + _skirmish.killed_count[1]
	var pinned: float = _skirmish.pinned_time[0] + _skirmish.pinned_time[1]
	var active: float = _skirmish.active_time[0] + _skirmish.active_time[1]
	var rifle_rpc: float = float(shots) / float(maxi(r_cas, 1))
	print(
		(
			(
				"%s %dv%d seed=%d mortars=%s | %s | time=%.1fs | shots=%d"
				+ " | r_cas=%d m_cas=%d (W:%d K:%d) | rifle_rpc=%.1f | pin=%.2f | quiet=%.2f"
			)
			% [
				String(cfg["regime"]),
				int(cfg["size"]),
				int(cfg["size"]),
				int(cfg["seed"]),
				str(bool(cfg["mortars"])),
				_skirmish.result if _skirmish.result != "" else "timeout",
				_skirmish.elapsed_time,
				shots,
				r_cas,
				m_cas,
				wounded,
				killed,
				rifle_rpc,
				pinned / maxf(active, 1.0),
				_skirmish.quiet_time / maxf(_skirmish.elapsed_time, 1.0),
			]
		)
	)
