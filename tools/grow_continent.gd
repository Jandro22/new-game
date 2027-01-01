extends SceneTree
## Grows a continent, saves it to assets/continent/, reports it, and draws a map to .screenshots/.
## godot --headless --path . -s res://tools/grow_continent.gd [-- seed]


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var seed_value: int = args[0].to_int() if not args.is_empty() else 5
	var started: int = Time.get_ticks_msec()
	var continent: Continent = Continent.grow(seed_value)
	print("grown in %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	continent.save()
	var land: Terrain = continent.land
	var transport: Transport = continent.transport
	var theatre: Theatre = continent.theatre
	_report(land, transport)
	_report_journeys(continent)
	var path: String = "res://.screenshots/continent_%d.png" % seed_value
	ContinentMap.draw(land, transport, theatre).save_png(path)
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


## How long the real trip from the first faction's landing to every base takes, by each means.
func _report_journeys(continent: Continent) -> void:
	var theatre: Theatre = continent.theatre
	var planner: Journey.Planner = continent.planner
	var times: Array[Array] = [[], [], []]
	for site: Theatre.Site in theatre.sites:
		for means: int in Journey.Means.size():
			var trip: Journey = planner.plan(
				theatre.landings[0].point, site.hub.point, means as Journey.Means
			)
			if trip == null:
				continue
			times[means].append(trip.time())
			if site == theatre.sites[-1]:
				print("  e.g. by %s: %s" % [Journey.MEANS_NAMES[means], trip.describe()])
	for means: int in times.size():
		var all: Array = times[means]
		all.sort()
		if not all.is_empty():
			print(
				(
					"by %s: %d of %d bases, %s to %s, middle %s"
					% [
						Journey.MEANS_NAMES[means],
						all.size(),
						theatre.sites.size(),
						Journey.clock(all[0]),
						Journey.clock(all[-1]),
						Journey.clock(all[floori(all.size() * 0.5)]),
					]
				)
			)
