extends SceneTree
## Grows a continent and its transport network, reports it, and saves a map to .screenshots/.
## godot --headless --path . -s res://tools/grow_continent.gd [-- seed]


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var seed_value: int = args[0].to_int() if not args.is_empty() else 5
	var started: int = Time.get_ticks_msec()
	var land: Terrain = Terrain.grow(seed_value)
	print("land: %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	var hubs: Array[Hub] = Hub.settle(land)
	started = Time.get_ticks_msec()
	var transport: Transport = Transport.build(land, hubs)
	print("transport: %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	_report(land, transport)
	var path: String = "res://.screenshots/continent_%d.png" % seed_value
	ContinentMap.draw(land, transport).save_png(path)
	print("map: ", ProjectSettings.globalize_path(path))
	quit()


func _report(land: Terrain, transport: Transport) -> void:
	var top: float = 0.0
	for height: float in land.heights:
		top = maxf(top, height)
	print("%.0f km across, highest point %.0f m" % [land.spacing * (land.side - 1) / 1000.0, top])
	var kinds: Array[int] = [0, 0, 0, 0, 0]
	for hub: Hub in transport.hubs:
		kinds[hub.kind] += 1
	for kind: int in kinds.size():
		print("%s: %d" % [Hub.KIND_NAMES[kind], kinds[kind]])
	var lengths: Array[float] = [0.0, 0.0, 0.0]
	for link: Array in transport.links():
		var apart: float = land.point_of(link[0]).distance_to(land.point_of(link[1]))
		lengths[link[2]] += apart / 1000.0
	print("road %.0f km, river %.0f km, sea %.0f km" % lengths)
