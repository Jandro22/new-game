class_name Continent
extends RefCounted
## The finished continent: land, transport, bases, and the planner for trips between them.
## Growing one takes about 15 s, so the one the game uses is saved by tools/grow_continent.gd.

const SAVED: String = "res://assets/continent/seed_%d.bin"
const SEED: int = 5

var land: Terrain
var transport: Transport
var theatre: Theatre
var planner: Journey.Planner


static func grow(seed_value: int, width: float = Terrain.WIDTH, points: int = 257) -> Continent:
	var made: Continent = Continent.new()
	made.land = Terrain.grow(seed_value, width, points)
	made.transport = Transport.build(made.land, Hub.settle(made.land))
	made._finish()
	return made


## The saved continent, or a new one if nothing was saved.
static func open(seed_value: int = SEED) -> Continent:
	var path: String = SAVED % seed_value
	if not FileAccess.file_exists(path):
		return grow(seed_value)
	var file: FileAccess = FileAccess.open_compressed(
		path, FileAccess.READ, FileAccess.COMPRESSION_ZSTD
	)
	var data: Dictionary = file.get_var()
	var made: Continent = Continent.new()
	made.land = Terrain.restore(data["land"])
	var hubs: Array[Hub] = []
	for row: Array in data["hubs"]:
		var hub: Hub = Hub.new()
		hub.point = row[0]
		hub.at = made.land.point_of(hub.point)
		hub.kind = row[1]
		hub.tier = row[2]
		hub.people = row[3]
		hubs.append(hub)
	made.transport = Transport.restore(made.land, hubs, data["flow"])
	made._finish()
	return made


func save() -> void:
	var path: String = SAVED % land.seed_value
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var rows: Array = []
	for hub: Hub in transport.hubs:
		rows.append([hub.point, hub.kind, hub.tier, hub.people])
	var file: FileAccess = FileAccess.open_compressed(
		path, FileAccess.WRITE, FileAccess.COMPRESSION_ZSTD
	)
	file.store_var({"land": land.save(), "hubs": rows, "flow": Dictionary(transport.flow)})


func _finish() -> void:
	theatre = Theatre.plan(land, transport)
	var fields: Array[int] = []
	for hub: Hub in theatre.landings:
		fields.append(hub.point)
	for site: Theatre.Site in theatre.sites:
		if site.type == Theatre.Type.AIRFIELD:
			fields.append(site.hub.point)
	planner = Journey.Planner.new(land, transport, fields)
