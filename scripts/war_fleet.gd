class_name WarFleet
extends RefCounted
## What happens to vehicles that are hit: some are crippled and dragged back for repair, the rest
## are stripped for parts, and the landing zone slowly brings over replacements.

## Share of vehicles hit on the road or water that can be recovered.
const RECOVERABLE: float = 0.55
## Share of those aboard a crippled vehicle who get back with it.
const SURVIVE: float = 0.7
const REPAIR_TIME: float = 2.0 * War.DAY
## Tonnes of materiel a repair and a replacement take.
const REPAIR_COST: float = 6.0
const REPLACE_COST: float = 40.0
const REPLACE_EVERY: float = 4.0 * War.DAY
## Wrecks that have to be stripped to put one vehicle back together.
const WRECKS_EACH: float = 3.0


## A vehicle has been caught on its way.
static func hit(war: War, vehicle: War.Vehicle) -> void:
	_prepare(war)
	var home: int = vehicle.source if vehicle.source >= 0 else vehicle.faction
	if war.bases[home].faction != vehicle.faction:
		home = vehicle.faction
	var afloat_or_road: bool = vehicle.mode != Journey.Ride.PLANE
	if (
		not afloat_or_road
		or war.bases[home].faction != vehicle.faction
		or war._rng.randf() >= RECOVERABLE
	):
		war.parts[vehicle.faction] += 1.0 / WRECKS_EACH if afloat_or_road else 0.0
		war._lose(vehicle)
		return
	war._drop_order(vehicle)
	for entry: Ledger.Entry in vehicle.roster.entries:
		if war._rng.randf() < SURVIVE and war.bases[home].ledger != null:
			entry.has_pose = false
			war.bases[home].ledger.entries.append(entry)
		else:
			entry.health = 0.0
			entry.health_state = Ledger.HealthState.DEAD
	vehicle.roster.entries.clear()
	war.sync_troops_stock(home)
	if vehicle.ferried != null:
		war._lose(vehicle.ferried)
		vehicle.ferried = null
	war._rest(vehicle)
	vehicle.at = home
	vehicle.route.clear()
	vehicle.state = War.State.REPAIR
	# Without materiel it waits longer for parts.
	var base: War.Base = war.bases[home]
	var stocked: bool = base.stock[War.Good.MATERIEL] >= REPAIR_COST
	if stocked:
		base.stock[War.Good.MATERIEL] -= REPAIR_COST
	war._schedule(war.now + REPAIR_TIME * (1.0 if stocked else 3.0), War.Event.REPAIRED, vehicle.id)


## Puts one lost vehicle back in service when there are parts or materiel for it.
static func replace(war: War, faction: int) -> void:
	_prepare(war)
	if war.now < war.replaced_at[faction] + REPLACE_EVERY:
		return
	var home: War.Base = war.bases[faction]
	if home.faction != faction:
		return
	for vehicle: War.Vehicle in war.vehicles:
		if vehicle.faction != faction or vehicle.state != War.State.LOST:
			continue
		if war.parts[faction] >= 1.0:
			war.parts[faction] -= 1.0
		elif home.stock[War.Good.MATERIEL] >= REPLACE_COST:
			home.stock[War.Good.MATERIEL] -= REPLACE_COST
		else:
			return
		vehicle.ferried = null
		vehicle.route.clear()
		war._rest(vehicle)
		vehicle.at = faction
		war.replaced_at[faction] = war.now
		return


## A war saved before there were wrecks to strip has no tallies yet.
static func _prepare(war: War) -> void:
	while war.parts.size() < Theatre.FACTIONS:
		war.parts.append(0.0)
		war.replaced_at.append(0.0)
