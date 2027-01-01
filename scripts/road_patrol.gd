class_name RoadPatrol
extends RefCounted
## A real detachment from a garrison assigned to watch a road during a war review.

const SIZE: int = 4
const MIN_GARRISON: int = 12

var faction: int = -1
var home: int = -1
var target: int = -1
var at: Vector2 = Vector2.ZERO
var until: float = 0.0
var roster: Ledger = Ledger.new()
var engaged: bool = false


static func review(war: War, faction_id: int) -> void:
	for patrol: RoadPatrol in war.road_patrols.duplicate():
		if patrol.faction != faction_id or patrol.engaged:
			continue
		var home: War.Base = war.bases[patrol.home]
		if (
			war.now >= patrol.until
			or home.faction != faction_id
			or home.upstream < 0
			or home.stock[War.Good.SUPPLIES] <= 0.05
		):
			patrol.release(war)
	for node: int in range(Theatre.FACTIONS, war.bases.size()):
		var base: War.Base = war.bases[node]
		if (
			base.faction != faction_id
			or base.ledger == null
			or base.upstream < 0
			or base.stock[War.Good.SUPPLIES] <= 0.05
		):
			continue
		if base.ledger.fit_count() < MIN_GARRISON + SIZE:
			continue
		var already: bool = false
		for patrol: RoadPatrol in war.road_patrols:
			if patrol.home == node:
				already = true
				break
		if already:
			continue
		var route: SupplyNet.Trip = null
		for candidate: SupplyNet.Trip in war.net.trips[Journey.Ride.TRUCK][node]:
			if (
				war._is_enemy(candidate.to, faction_id)
				and not war.mutations.is_edge_closed(node, candidate.to)
			):
				if route == null or candidate.seconds() < route.seconds():
					route = candidate
		if route == null:
			continue
		var patrol: RoadPatrol = RoadPatrol.new()
		patrol.faction = faction_id
		patrol.home = node
		patrol.target = route.to
		patrol.at = route.where(minf(route.seconds() * 0.5, 0.5 * War.HOUR))
		patrol.until = war.now + War.REVIEW_EVERY
		base.ledger.transfer_fit_to(patrol.roster, SIZE)
		war.sync_troops_stock(node)
		war.road_patrols.append(patrol)


## Stand down patrols whose base or opposing front has changed hands.
static func capture_changed(war: War, node: int) -> void:
	for patrol: RoadPatrol in war.road_patrols.duplicate():
		if patrol.engaged:
			continue
		if patrol.home == node and war.bases[node].faction != patrol.faction:
			patrol.release(war)
		elif patrol.target == node and war.bases[node].faction == patrol.faction:
			patrol.release(war)


## Returns the exact soldier records, including casualties, to a friendly base.
func release(war: War) -> void:
	var destination: int = home
	if war.bases[destination].faction != faction:
		destination = faction
	if war.bases[destination].faction != faction:
		for node: int in war.bases.size():
			if war.bases[node].faction == faction:
				destination = node
				break
	if war.bases[destination].faction == faction:
		if war.bases[destination].ledger == null:
			war.bases[destination].ledger = Ledger.new()
		war.bases[destination].ledger.entries.append_array(roster.entries)
		roster.entries.clear()
		war.sync_troops_stock(destination)
	else:
		for entry: Ledger.Entry in roster.entries:
			if entry.is_alive() and entry.health_state != Ledger.HealthState.CAPTURED:
				entry.health_state = Ledger.HealthState.CAPTURED
				war.defeated_prisoners += 1
	war.road_patrols.erase(self)
