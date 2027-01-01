extends SceneTree
## Stage 4: Runs the real 3D Skirmish firefight headlessly across squad/platoon sizes and seeds.
## Reports raw measured metrics (no unsourced historical target ranges).
## Usage: godot --headless --path . -s res://tools/calibrate_skirmish.gd

const MAX_SECONDS: float = 180.0
const SEEDS: Array[int] = [1, 2]
const SQUAD_SIZES: Array[int] = [4, 8]

var _configs: Array[Dictionary] = []
var _index: int = 0
var _skirmish: Skirmish = null
var _rows: Array[Dictionary] = []


func _init() -> void:
	for sz: int in SQUAD_SIZES:
		for s: int in SEEDS:
			_configs.append({"size": sz, "seed": s})
	_start_next()


func _start_next() -> void:
	if _skirmish != null:
		root.remove_child(_skirmish)
		_skirmish.queue_free()
	var cfg: Dictionary = _configs[_index]
	_skirmish = Skirmish.new()
	_skirmish.rng_seed = int(cfg["seed"])
	_skirmish.squad_size = int(cfg["size"])
	_skirmish.mortars_enabled = true
	root.add_child(_skirmish)


func _physics_process(_delta: float) -> bool:
	if _skirmish == null:
		return true
	if _skirmish.result != "" or _skirmish.elapsed_time >= MAX_SECONDS:
		_record()
		_index += 1
		if _index >= _configs.size():
			_report()
			quit(0)
			return true
		_start_next()
	return false


func _record() -> void:
	var cfg: Dictionary = _configs[_index]
	var shots: int = _skirmish.shots_fired[0] + _skirmish.shots_fired[1]
	var cas: int = _skirmish.casualties_count[0] + _skirmish.casualties_count[1]
	var wounded: int = _skirmish.wounded_count[0] + _skirmish.wounded_count[1]
	var killed: int = _skirmish.killed_count[0] + _skirmish.killed_count[1]
	var pinned: float = _skirmish.pinned_time[0] + _skirmish.pinned_time[1]
	var active: float = _skirmish.active_time[0] + _skirmish.active_time[1]
	var row: Dictionary = {
		"size": int(cfg["size"]),
		"seed": int(cfg["seed"]),
		"result": _skirmish.result if _skirmish.result != "" else "timeout",
		"time": _skirmish.elapsed_time,
		"shots": shots,
		"cas": cas,
		"wounded": wounded,
		"killed": killed,
		"rpc": float(shots) / float(maxi(cas, 1)),
		"pinned": pinned / maxf(active, 1.0),
		"wk": float(wounded) / float(maxi(killed, 1)),
		"quiet": _skirmish.quiet_time / maxf(_skirmish.elapsed_time, 1.0),
		"loss_pct": float(cas) / float(int(cfg["size"]) * 2),
	}
	_rows.append(row)
	print(
		(
			(
				"size=%dv%d seed=%d | %s | time=%.1fs | shots=%d | cas=%d (W:%d K:%d)"
				+ " | rpc=%.1f | pin=%.2f | W/K=%.2f | quiet=%.2f"
			)
			% [
				row["size"],
				row["size"],
				row["seed"],
				row["result"],
				row["time"],
				row["shots"],
				row["cas"],
				row["wounded"],
				row["killed"],
				row["rpc"],
				row["pinned"],
				row["wk"],
				row["quiet"],
			]
		)
	)


func _report() -> void:
	for sz: int in SQUAD_SIZES:
		var n: float = 0.0
		var sum_rpc: float = 0.0
		var sum_pin: float = 0.0
		var sum_wk: float = 0.0
		var sum_quiet: float = 0.0
		var sum_time: float = 0.0
		var sum_loss: float = 0.0
		for r: Dictionary in _rows:
			if int(r["size"]) != sz:
				continue
			n += 1.0
			sum_rpc += float(r["rpc"])
			sum_pin += float(r["pinned"])
			sum_wk += float(r["wk"])
			sum_quiet += float(r["quiet"])
			sum_time += float(r["time"])
			sum_loss += float(r["loss_pct"])
		if n == 0.0:
			continue
		print("--- Live Skirmish Mean %dv%d (%d seeds) ---" % [sz, sz, int(n)])
		print("  Rounds/casualty : %.1f" % (sum_rpc / n))
		print("  Pinned fraction : %.2f" % (sum_pin / n))
		print("  Wounded/killed  : %.2f" % (sum_wk / n))
		print("  Loss at break   : %.2f" % (sum_loss / n))
		print("  Quiet fraction  : %.2f" % (sum_quiet / n))
		print("  Mean length     : %.1fs" % (sum_time / n))
