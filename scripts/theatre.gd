class_name Theatre
extends RefCounted
## The war's map: where each faction lands, and the bases fought over across the whole continent.

enum Type { DEPOT, URBAN, FORT, AIRFIELD }

const TYPE_NAMES: Array[String] = ["depot", "urban block", "hill fort", "airfield"]
const FACTIONS: int = 3
const NAMES: Array[String] = ["Blue", "Red", "Black"]
const COLORS: Array[Color] = [Color(0.2, 0.5, 1.0), Color(1.0, 0.2, 0.2), Color(0.05, 0.05, 0.05)]
const BASES: int = 24
const AIRFIELDS: int = 6
## An airfield needs ground flatter than this.
const RUNWAY_SLOPE: float = 0.03


## A base to be attacked and held. It stands at a hub.
class Site:
	extends RefCounted
	var hub: Hub
	var type: Type


## Where each faction comes ashore. Everyone and everything it sends starts here.
var landings: Array[Hub] = []
var sites: Array[Site] = []


static func plan(land: Terrain, transport: Transport) -> Theatre:
	var made: Theatre = Theatre.new()
	var ports: Array[Hub] = transport.hubs.filter(
		func(hub: Hub) -> bool: return hub.kind == Hub.Kind.PORT
	)
	made.landings = _spread(ports, FACTIONS)
	var open: Array[Hub] = transport.hubs.filter(
		func(hub: Hub) -> bool: return hub not in made.landings
	)
	var flat: Array[Hub] = open.filter(
		func(hub: Hub) -> bool: return land.slope(hub.at) < RUNWAY_SLOPE
	)
	var runways: Array[Hub] = _spread(flat, AIRFIELDS)
	for hub: Hub in _spread(open, BASES, runways):
		var site: Site = Site.new()
		site.hub = hub
		site.type = Type.AIRFIELD if hub in runways else _type_for(hub)
		made.sites.append(site)
	return made


static func _type_for(hub: Hub) -> Type:
	if hub.kind == Hub.Kind.PASS:
		return Type.FORT
	if hub.kind in [Hub.Kind.PORT, Hub.Kind.MINE]:
		return Type.DEPOT
	return Type.URBAN if hub.tier < 3 else Type.DEPOT


## Picks hubs as far from each other as it can, one at a time, beginning with those in `chosen`.
static func _spread(from: Array[Hub], wanted: int, chosen: Array[Hub] = []) -> Array[Hub]:
	var picked: Array[Hub] = chosen.duplicate()
	while picked.size() < mini(wanted, from.size()):
		var best: Hub = null
		var farthest: float = -1.0
		for hub: Hub in from:
			if hub in picked:
				continue
			# Starting from nothing, the largest place comes first.
			var away: float = INF if picked.is_empty() else _nearest(hub, picked)
			if away > farthest:
				farthest = away
				best = hub
		picked.append(best)
	return picked


static func _nearest(hub: Hub, others: Array[Hub]) -> float:
	var least: float = INF
	for other: Hub in others:
		least = minf(least, hub.at.distance_to(other.at))
	return least
