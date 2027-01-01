class_name WarRout
extends RefCounted
## What becomes of a garrison that loses its base: a rear guard covers those who can get away
## down an open road, a cut-off garrison tries to break out, and one out of supplies gives up.

## Shares of the survivors when a road is open: who gets away, and who dies holding the door.
const AWAY: float = 0.65
const REAR_GUARD: float = 0.12
## When cut off but still supplied.
const BREAK_OUT: float = 0.3
const BREAK_OUT_DEAD: float = 0.25
## Days without supplies after which a garrison next to the enemy lays down its arms.
const GIVES_UP: float = 3.0 * War.DAY


## Empties a base about to change hands. Everyone stays accounted for.
static func clear(war: War, node: int) -> void:
	var base: War.Base = war.bases[node]
	var refuge: int = _refuge(war, node)
	var supplied: float = clampf(
		base.stock[War.Good.SUPPLIES] / maxf(base.use[War.Good.SUPPLIES] * War.DAY, 0.001), 0.0, 1.0
	)
	var road: bool = refuge >= 0
	if refuge < 0:
		# No road: whoever breaks out makes for the landing zone across country.
		refuge = base.faction
	var home: War.Base = war.bases[refuge]
	var escapes: float = AWAY if road else BREAK_OUT
	escapes *= supplied
	var dies: float = (REAR_GUARD if road else BREAK_OUT_DEAD) * supplied
	if home.faction != base.faction or home.ledger == null or refuge == node:
		escapes = 0.0
	for entry: Ledger.Entry in base.ledger.entries:
		if not entry.is_alive():
			continue
		var roll: float = war._rng.randf()
		if roll < escapes:
			entry.has_pose = false
			home.ledger.entries.append(entry)
		elif roll < escapes + dies:
			entry.health = 0.0
			entry.health_state = Ledger.HealthState.DEAD
			war.defeated_killed += 1
		else:
			entry.health_state = Ledger.HealthState.CAPTURED
			war.defeated_prisoners += 1
	base.ledger = null
	if escapes > 0.0:
		war.sync_troops_stock(refuge)


## Starved garrisons with the enemy next door surrender without a fight.
static func surrenders(war: War, faction: int) -> void:
	for node: int in war.bases.size():
		var base: War.Base = war.bases[node]
		if base.faction != faction or war.is_landing(node) or base.starved < GIVES_UP:
			continue
		if base.stock[War.Good.SUPPLIES] > 0.0:
			continue
		for trip: SupplyNet.Trip in war.net.trips[Journey.Ride.TRUCK][node]:
			var other: War.Base = war.bases[trip.to]
			if war._is_enemy(trip.to, faction) and other.ledger != null:
				base.starved = 0.0
				war.capture(node, other.faction, trip.to)
				break


## The nearest friendly base still reachable by road, or -1.
static func _refuge(war: War, node: int) -> int:
	var faction: int = war.bases[node].faction
	var best: int = -1
	var least: float = INF
	for trip: SupplyNet.Trip in war.net.trips[Journey.Ride.TRUCK][node]:
		var other: War.Base = war.bases[trip.to]
		if other.faction == faction and other.ledger != null and trip.seconds() < least:
			least = trip.seconds()
			best = trip.to
	return best
