extends SceneTree
## Run with -d --fixed-fps 60. Fixed frames provide one engine physics sample per tick.

const WARMUP: int = 180
const SAMPLES: int = 360

var _skirmish: Skirmish
var _ticks: int = 0
var _count: int
var _physics_ms: Array[float] = []
var _bot_ms: Array[float] = []
var _cpu_ms: Array[float] = []
var _gpu_ms: Array[float] = []
var _profiler: TickProfiler = TickProfiler.new()


class TickProfiler:
	extends EngineProfiler
	var record: Callable

	func _tick(_frame: float, _process_time: float, physics: float, _step: float) -> void:
		record.call(physics)


func _initialize() -> void:
	if not ClassDB.class_exists(&"BotCombatCore") or not EngineDebugger.is_active():
		printerr("Run the built project with -d --fixed-fps 60.")
		quit(1)
		return
	_count = (
		int(OS.get_cmdline_user_args()[0]) if not OS.get_cmdline_user_args().is_empty() else 256
	)
	_profiler.record = _sample
	EngineDebugger.register_profiler(&"bot_core_profile", _profiler)
	EngineDebugger.profiler_enable(&"bot_core_profile", true)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	RenderingServer.frame_post_draw.connect(_render)
	_start.call_deferred()


func _start() -> void:
	_skirmish = Skirmish.new()
	_skirmish.rng_seed = 7
	_skirmish.squad_size = floori(_count / 2.0)
	if OS.get_cmdline_user_args().has("--baseline"):
		_skirmish.world_queries.enabled = false
		_skirmish._neighbours._grid = null
	root.add_child(_skirmish)


func _physics_process(_delta: float) -> bool:
	if _skirmish == null:
		return false
	if _ticks == WARMUP + SAMPLES:
		_print_result()
		EngineDebugger.unregister_profiler(&"bot_core_profile")
		quit()
		return true
	_ticks += 1
	return false


func _sample(seconds: float) -> void:
	if _ticks <= WARMUP or _ticks > WARMUP + SAMPLES or seconds <= 0.0:
		return
	_physics_ms.append(seconds * 1000.0)
	_bot_ms.append(_skirmish.world_queries.bot_usec / 1000.0)


func _render() -> void:
	if _ticks <= WARMUP or _ticks > WARMUP + SAMPLES:
		return
	var viewport: RID = root.get_viewport_rid()
	_cpu_ms.append(RenderingServer.viewport_get_measured_render_time_cpu(viewport))
	_gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(viewport))


func _mean(samples: Array[float]) -> float:
	return (
		0.0
		if samples.is_empty()
		else samples.reduce(func(a: float, b: float) -> float: return a + b, 0.0) / samples.size()
	)


func _p95(samples: Array[float]) -> float:
	if samples.is_empty():
		return 0.0
	var ordered: Array[float] = samples.duplicate()
	ordered.sort()
	return ordered[ceili(ordered.size() * 0.95) - 1]


func _print_result() -> void:
	print(
		(
			"BOT_PROFILE %s"
			% (
				JSON
				. stringify(
					{
						"soldiers": _count,
						"bot_mean": _mean(_bot_ms),
						"bot_p95": _p95(_bot_ms),
						"physics_mean": _mean(_physics_ms),
						"physics_p95": _p95(_physics_ms),
						"render_cpu": _mean(_cpu_ms),
						"render_gpu": _mean(_gpu_ms),
						"frames": _cpu_ms.size(),
						"samples": _physics_ms.size(),
						"paths_deferred": _skirmish.world_queries.path_deferrals,
						"shots": _skirmish.shots_fired,
					}
				)
			)
		)
	)
