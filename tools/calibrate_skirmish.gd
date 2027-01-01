extends SceneTree
## Stage 4: Runs the real 3D Skirmish firefight headlessly and prints measured combat metrics.
## Usage: godot --headless --path . -s res://tools/calibrate_skirmish.gd

const MAX_SECONDS: float = 180.0
const STEP_DELTA: float = 1.0 / 60.0

var _skirmish: Skirmish = null
var _done: bool = false


func _init() -> void:
	_skirmish = Skirmish.new()
	_skirmish.rng_seed = 42
	root.add_child(_skirmish)


func _physics_process(_delta: float) -> bool:
	if _done:
		return true
	if _skirmish.result != "" or _skirmish.elapsed_time >= MAX_SECONDS:
		_report()
		_done = true
		quit(0)
		return true
	return false


func _report() -> void:
	var shots: int = _skirmish.shots_fired[0] + _skirmish.shots_fired[1]
	var cas: int = _skirmish.casualties_count[0] + _skirmish.casualties_count[1]
	var wounded: int = _skirmish.wounded_count[0] + _skirmish.wounded_count[1]
	var killed: int = _skirmish.killed_count[0] + _skirmish.killed_count[1]
	var pinned: float = _skirmish.pinned_time[0] + _skirmish.pinned_time[1]
	var active: float = _skirmish.active_time[0] + _skirmish.active_time[1]
	var rpc: float = float(shots) / float(maxi(cas, 1))
	var pin_frac: float = pinned / maxf(active, 1.0)
	var wk_ratio: float = float(wounded) / float(maxi(killed, 1))
	print(
		(
			(
				"Stage 4 Skirmish | result=%s | time=%.1fs | shots=%d"
				+ " | cas=%d (W:%d K:%d) | rpc=%.1f | pinned=%.2f | W/K=%.2f"
			)
			% [
				_skirmish.result if _skirmish.result != "" else "timeout",
				_skirmish.elapsed_time,
				shots,
				cas,
				wounded,
				killed,
				rpc,
				pin_frac,
				wk_ratio,
			]
		)
	)
