extends SceneTree
## Stage 4 (Section C): Runs the real 3D Skirmish firefight headlessly across multiple seeds
## and reports measured combat metrics next to historical targets.
## Usage: godot --headless --path . -s res://tools/calibrate_skirmish.gd

const MAX_SECONDS: float = 180.0
const SEEDS: Array[int] = [1, 2, 3, 4]

var _index: int = 0
var _skirmish: Skirmish = null
var _rows: Array[Dictionary] = []


func _init() -> void:
	_start_next()


func _start_next() -> void:
	if _skirmish != null:
		root.remove_child(_skirmish)
		_skirmish.queue_free()
	_skirmish = Skirmish.new()
	_skirmish.rng_seed = SEEDS[_index]
	_skirmish.mortars_enabled = true
	root.add_child(_skirmish)


func _physics_process(_delta: float) -> bool:
	if _skirmish == null:
		return true
	if _skirmish.result != "" or _skirmish.elapsed_time >= MAX_SECONDS:
		_record()
		_index += 1
		if _index >= SEEDS.size():
			_report()
			quit(0)
			return true
		_start_next()
	return false


func _record() -> void:
	var shots: int = _skirmish.shots_fired[0] + _skirmish.shots_fired[1]
	var cas: int = _skirmish.casualties_count[0] + _skirmish.casualties_count[1]
	var wounded: int = _skirmish.wounded_count[0] + _skirmish.wounded_count[1]
	var killed: int = _skirmish.killed_count[0] + _skirmish.killed_count[1]
	var pinned: float = _skirmish.pinned_time[0] + _skirmish.pinned_time[1]
	var active: float = _skirmish.active_time[0] + _skirmish.active_time[1]
	var row: Dictionary = {
		"seed": SEEDS[_index],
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
		"loss_pct": float(cas) / float(Skirmish.SQUAD_SIZE * 2),
	}
	_rows.append(row)
	print(
		(
			(
				"seed=%d | %s | time=%.1fs | shots=%d | cas=%d (W:%d K:%d)"
				+ " | rpc=%.1f | pin=%.2f | W/K=%.2f | quiet=%.2f"
			)
			% [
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
	var n: float = float(maxi(_rows.size(), 1))
	var sum_rpc: float = 0.0
	var sum_pin: float = 0.0
	var sum_wk: float = 0.0
	var sum_quiet: float = 0.0
	var sum_time: float = 0.0
	var sum_loss: float = 0.0
	for r: Dictionary in _rows:
		sum_rpc += float(r["rpc"])
		sum_pin += float(r["pinned"])
		sum_wk += float(r["wk"])
		sum_quiet += float(r["quiet"])
		sum_time += float(r["time"])
		sum_loss += float(r["loss_pct"])
	print("--- Stage 4 Live Skirmish Mean (%d seeds) vs Historical Targets ---" % _rows.size())
	print("  Rounds/casualty : %.1f  (target: 1000-5000 in prolonged combat)" % (sum_rpc / n))
	print("  Pinned fraction : %.2f  (target: 0.40-0.70)" % (sum_pin / n))
	print("  Wounded/killed  : %.2f  (target: 2.00-3.00)" % (sum_wk / n))
	print("  Loss at break   : %.2f  (target: 0.25-0.40)" % (sum_loss / n))
	print("  Quiet fraction  : %.2f  (target: 0.30-0.70)" % (sum_quiet / n))
	print("  Mean length     : %.1fs" % (sum_time / n))
