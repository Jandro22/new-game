class_name War
extends RefCounted
## The war's supply, run by events instead of frames: nothing is computed between a convoy leaving
## and arriving, so weeks pass in seconds. Every vehicle is one that exists: it is somewhere, and
## while it is away nobody else can use it. Bases order what they need from the nearest stocked
## base upstream. Times are in seconds and goods in tonnes of lift.

signal captured(node: int, faction: int)
signal vehicle_lost(vehicle: Vehicle)

enum Good { TROOPS, SUPPLIES, FUEL, MATERIEL }
enum State { IDLE, MOVING, WAITING, HANDLING, ABOARD, LOST }
enum Event { REVIEW, ARRIVED, HANDLED, LOST }

const HOUR: float = 3600.0
const DAY: float = 86400.0
## What one soldier with equipment takes up in a vehicle. One Ledger entry = one soldier.
const SOLDIER: float = 0.35
## By mode: truck convoy (8 trucks), river barge, cargo ship, transport plane.
const PAYLOAD: Array[float] = [80.0, 300.0, 1000.0, 20.0]
const FLEET: Array[int] = [14, 5, 3, 8]
## A faction whose landing zone has no road out.
const SEA_FLEET: Array[int] = [8, 12, 3, 10]
## Tonnes an hour that one bay handles.
const HANDLING: Array[float] = [80.0, 200.0, 450.0, 40.0]
## Tonnes of fuel a kilometre, and for each metre climbed (raising the load, at 35% efficiency).
const BURN: Array[float] = [0.0028, 0.006, 0.025, 0.0043]
const BURN_CLIMB: float = 0.0000094
## Share of a full load worth leaving for, when there is time to wait.
const WORTHWHILE: Array[float] = [0.35, 0.75, 0.5, 0.75]
## Bays for each mode: landing zone first, then by Theatre.Type.
const BAYS: Array[Array] = [[12, 4, 4, 3], [6, 2, 3, 0], [4, 2, 1, 0], [1, 1, 0, 0], [3, 2, 2, 2]]
const GARRISON: Array[int] = [2000, 500, 600, 300, 500]
## Largest stock of each good other than troops.
const STORAGE: Array[float] = [INF, 3000.0, 700.0, 65.0, 1200.0]
## Daily use for each soldier, and how much more in a fight. Troops are casualties.
const DAILY: Array[float] = [0.005 * SOLDIER, 0.020, 0.015, 0.004]
const FIGHTING: Array[float] = [6.0, 3.0, 3.0, 3.0]
## Spare time kept when deciding to reorder, and how long a refill should last.
const MARGIN: float = DAY
const REFILL: float = 3.0 * DAY
## Depots and airfields stock up for longer, which is what fills a ship.
const DEPOT_REFILL: float = 8.0 * DAY
## Troops a depot or airfield keeps ready to take the next base, in tonnes of lift.
const RESERVE: float = 60.0
## An empty truck convoy aboard a landing craft takes this much of its payload.
const CONVOY_WEIGHT: float = 80.0
const REVIEW_EVERY: float = 2.0 * HOUR
const RISK_AVERSION: float = 1.5
## Chance an hour of losing a vehicle right beside an enemy base.
const LOSS: float = 0.03
## A captor keeps this much of what it finds.
const SPOILS: float = 0.5
## Attacks under way at once.
const EXPEDITIONS: int = 2
## More for a faction that must cross water, since each craft is gone for longer.
const SEA_EXPEDITIONS: int = 5
## Landing craft unload this much more slowly on a bare shore.
const BEACH: float = 4.0
## When planning who supplies whom, a tonne of fuel burnt for each delivered counts as this long.
const FUEL_WEIGHT: float = 100.0 * HOUR
## Finite production rate at landing zones (tonnes/second) and finite storage caps.
const LANDING_RATE: Array[float] = [0.025, 0.08, 0.06, 0.02]
const LANDING_CAP: Array[float] = [1400.0, 5000.0, 3000.0, 1000.0]


class Base:
	extends RefCounted
	var faction: int = -1
	var ledger: Ledger = null
	var stock: PackedFloat64Array = [0.0, 0.0, 0.0, 0.0]
	var inbound: PackedFloat64Array = [0.0, 0.0, 0.0, 0.0]
	## Use each second here, and here plus everywhere supplied from here.
	var use: PackedFloat64Array = [0.0, 0.0, 0.0, 0.0]
	var demand: PackedFloat64Array = [0.0, 0.0, 0.0, 0.0]
	var upstream: int = -1
	## Seconds a tonne usually takes from upstream.
	var lead: float = 0.0
	var ordering: bool = false
	var as_of: float = 0.0
	var landing_as_of: float = 0.0
	var is_lz: bool = false
	## Seconds spent without food, ammunition or fuel.
	var starved: float = 0.0
	## By mode: vehicles being handled, and those waiting for a bay.
	var busy: PackedInt32Array = [0, 0, 0, 0]
	var queue: Array[Array] = [[], [], [], []]


class Vehicle:
	extends RefCounted
	var id: int
	var faction: int
	var mode: Journey.Ride
	var state: State = State.IDLE
	## Where it is, or where it last was.
	var at: int
	var source: int = -1
	var target: int = -1
	## Aboard, or set aside for it at the source.
	var cargo: PackedFloat64Array = [0.0, 0.0, 0.0, 0.0]
	var loaded: bool = false
	## It goes to take an empty base rather than to supply one.
	var expedition: bool = false
	## A truck convoy it carries over water.
	var ferried: Vehicle = null
	var route: Array[SupplyNet.Trip] = []
	var left: float = 0.0
	## When it began waiting for a bay.
	var waiting: float = 0.0
	## Raised when plans change, so that events from the old plan are ignored.
	var plan: int = 0


var net: SupplyNet
var now: float = 0.0
var bases: Array[Base] = []
var vehicles: Array[Vehicle] = []
var expanding: bool = true
## Stage 5-9 live integration hooks. Attacks stay off until Section E conservation is signed off.
var attacks_enabled: bool = false
var use_intel: bool = false
var intel: Array[Intel] = []
var mutations: MapMutation = MapMutation.new()
var battles: int = 0
## Displaced defenders accounted for on capture (never vanished).
var defeated_prisoners: int = 0
var defeated_killed: int = 0
## By faction.
var delivered: Array[PackedFloat64Array] = []
var burnt: PackedFloat64Array = PackedFloat64Array()
var lost: PackedInt32Array = PackedInt32Array()
var longest_wait: PackedFloat64Array = PackedFloat64Array()
## Every base that changed hands: [time, node, faction].
var captures: Array[Array] = []

var _events: MinHeap = MinHeap.new()
## [kind, vehicle or faction, plan]
var _details: Array[Array] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Routes by [faction, mode, from], cleared whenever a base changes hands.
var _routes: Dictionary[Vector3i, Dictionary] = {}


static func start(on: SupplyNet, seed_value: int = 1) -> War:
	var war: War = War.new()
	war.net = on
	war._rng.seed = seed_value
	for node: int in on.nodes.size():
		war.bases.append(Base.new())
	for faction: int in Theatre.FACTIONS:
		war.bases[faction].faction = faction
		war.bases[faction].is_lz = true
		war.bases[faction].stock = PackedFloat64Array(LANDING_CAP)
		war.bases[faction].ledger = Ledger.create(16, seed_value + faction * 31, 7)
		war.sync_troops_stock(faction)
		war.intel.append(Intel.new())
		war.delivered.append(PackedFloat64Array([0.0, 0.0, 0.0, 0.0]))
		war.burnt.append(0.0)
		war.lost.append(0)
		war.longest_wait.append(0.0)
		var fleet: Array[int] = on.fleet_of(faction)
		for mode: int in fleet.size():
			for i: int in fleet[mode]:
				var vehicle: Vehicle = Vehicle.new()
				vehicle.id = war.vehicles.size()
				vehicle.faction = faction
				vehicle.mode = mode as Journey.Ride
				vehicle.at = faction
				war.vehicles.append(vehicle)
		war._schedule(faction * 60.0, Event.REVIEW, faction)
	war._reorganise()
	return war


## Runs the war up to a moment.
func advance(until: float) -> void:
	while not _events.is_empty() and _events.peek() <= until:
		var event: Array = _details[_events.pop()]
		now = _events.key
		if event[0] == Event.REVIEW:
			_review(event[1])
			_schedule(now + REVIEW_EVERY, Event.REVIEW, event[1])
			continue
		var vehicle: Vehicle = vehicles[event[1]]
		if vehicle.plan != event[2] or vehicle.state == State.LOST:
			continue
		match event[0]:
			Event.ARRIVED:
				_arrive(vehicle)
			Event.HANDLED:
				_finish_handling(vehicle)
			Event.LOST:
				_lose(vehicle)
	now = until


## Keeps Good.TROOPS synced to the base's Ledger (1 entry = 1 soldier, single pool).
func sync_troops_stock(node: int) -> void:
	var base: Base = bases[node]
	if base.ledger != null:
		base.stock[Good.TROOPS] = float(base.ledger.fit_count()) * SOLDIER


## Builds a Battle from real war state. Each side draws ammo and bombs from its own SUPPLIES.
func make_battle(from_node: int, target_node: int) -> Battle:
	var b: Battle = Battle.new()
	b.from_node = from_node
	b.node = target_node
	b.attacker = bases[from_node].faction
	b.defender = bases[target_node].faction
	if bases[from_node].ledger == null:
		bases[from_node].ledger = Ledger.new()
	if bases[target_node].ledger == null:
		bases[target_node].ledger = Ledger.new()
	b.attacker_ledger = bases[from_node].ledger
	b.defender_ledger = bases[target_node].ledger
	var att_sup: float = maxf(bases[from_node].stock[Good.SUPPLIES], 0.0)
	var def_sup: float = maxf(bases[target_node].stock[Good.SUPPLIES], 0.0)
	b.attacker_ammo_mags = clampi(int(att_sup * 0.15), 0, 96)
	b.defender_ammo_mags = clampi(int(def_sup * 0.15), 0, 96)
	b.attacker_mortar_bombs = clampi(int(att_sup * 0.01), 0, 8)
	b.defender_mortar_bombs = clampi(int(def_sup * 0.01), 0, 8)
	bases[from_node].stock[Good.SUPPLIES] = maxf(
		att_sup - float(b.attacker_ammo_mags) * 0.05 - float(b.attacker_mortar_bombs) * 0.5, 0.0
	)
	bases[target_node].stock[Good.SUPPLIES] = maxf(
		def_sup - float(b.defender_ammo_mags) * 0.05 - float(b.defender_mortar_bombs) * 0.5, 0.0
	)
	b.convoy_coming = bases[from_node].inbound[Good.SUPPLIES] > 0.0
	return b


## Writes the outcome of a fought Battle back into the war, returning unused ammo to each base.
func apply_battle_result(
	battle: Battle, attacker_won: bool, att_mags_left: int = 0, def_mags_left: int = 0
) -> void:
	bases[battle.from_node].stock[Good.SUPPLIES] += float(maxi(att_mags_left, 0)) * 0.05
	bases[battle.node].stock[Good.SUPPLIES] += float(maxi(def_mags_left, 0)) * 0.05
	if attacker_won:
		capture(battle.node, battle.attacker, battle.from_node)
	elif battle.attacker_ledger != null:
		battle.attacker_ledger.recover_morale(2.0)
	sync_troops_stock(battle.from_node)
	sync_troops_stock(battle.node)


## Hands a base to a faction, moving surviving attackers in when `from_node` is provided.
## Defenders are accounted for as killed or prisoners, never silently vanished.
func capture(node: int, faction: int, from_node: int = -1, expedition_troops: int = 0) -> void:
	var base: Base = bases[node]
	_settle(base)
	if base.ledger != null and base.faction != -1 and base.faction != faction:
		var fit_def: int = base.ledger.fit_count()
		var killed_here: int = fit_def >> 1
		defeated_killed += killed_here
		defeated_prisoners += base.ledger.entries.size() - killed_here
		base.ledger = null
	var kept: float = SPOILS * mutations.scorched_multiplier(node)
	for good: int in Good.size():
		base.stock[good] *= 0.0 if good == Good.TROOPS else kept
	base.faction = faction
	if from_node >= 0 and bases[from_node].ledger != null:
		base.ledger = Ledger.new()
		bases[from_node].ledger.transfer_fit_to(
			base.ledger, maxi(bases[from_node].ledger.fit_count() >> 1, 1)
		)
	elif expedition_troops > 0:
		base.ledger = Ledger.create(expedition_troops, int(now) + node * 17, 7)
	elif base.ledger == null:
		base.ledger = Ledger.new()
	base.ordering = false
	base.busy = [0, 0, 0, 0]
	base.queue = [[], [], [], []]
	captures.append([now, node, faction])
	_routes.clear()
	_reorganise()
	for vehicle: Vehicle in vehicles:
		if vehicle.faction == faction or vehicle.state == State.LOST:
			continue
		if vehicle.at == node and vehicle.state not in [State.MOVING, State.ABOARD]:
			_lose(vehicle)
	for vehicle: Vehicle in vehicles:
		if vehicle.state == State.MOVING and not _may_go_on(vehicle):
			_divert(vehicle)
	captured.emit(node, faction)


## Where a vehicle is right now.
func where(vehicle: Vehicle) -> Vector2:
	if vehicle.state != State.MOVING:
		return net.nodes[vehicle.at].at
	var since: float = now - vehicle.left
	for trip: SupplyNet.Trip in vehicle.route:
		if since <= trip.seconds():
			return trip.where(since)
		since -= trip.seconds()
	return vehicle.route[-1].path[-1]


func is_landing(node: int) -> bool:
	return net.types[node] == -1


## Hours of fighting supply left in a base, by its scarcest good.
func hours_left(node: int) -> float:
	var base: Base = bases[node]
	_settle(base)
	var least: float = INF
	if is_landing(node):
		return least
	for good: int in [Good.SUPPLIES, Good.FUEL]:
		least = minf(least, base.stock[good] / maxf(base.use[good], 1e-9) / HOUR)
	return least


## Refills a landing zone's finite stock up to LANDING_CAP at LANDING_RATE tonnes/second.
func _refill_landing(node: int) -> void:
	var base: Base = bases[node]
	var since: float = maxf(now - base.landing_as_of, 0.0)
	base.landing_as_of = now
	if since <= 0.0:
		return
	for good: int in Good.size():
		base.stock[good] = minf(base.stock[good] + LANDING_RATE[good] * since, LANDING_CAP[good])


## Total living + downed + dead soldiers tracked across all base ledgers (conservation check).
func total_ledger_soldiers() -> int:
	var total: int = 0
	for base: Base in bases:
		if base.ledger != null:
			total += base.ledger.entries.size()
	return total


## The best way for a faction to send a vehicle between two nodes, or an empty array.
func route(faction: int, mode: Journey.Ride, from: int, to: int) -> Array[SupplyNet.Trip]:
	var found: Array[SupplyNet.Trip] = []
	var came: Dictionary = _routes_from(faction, mode, from)
	if from == to or not came.has(to):
		return found
	var node: int = to
	while node != from:
		var trip: SupplyNet.Trip = came[node]
		found.push_front(trip)
		node = trip.from
	return found


## Threat along a trip from every base held by someone else.
func threat(faction: int, trip: SupplyNet.Trip) -> float:
	var total: float = 0.0
	for node: int in trip.near:
		if _is_enemy(node, faction):
			total += trip.near[node]
	return total


func _is_enemy(node: int, faction: int) -> bool:
	return bases[node].faction != faction and bases[node].faction != -1


## Enemy forts close the passes they stand on. Everything else is only dangerous.
func _blocks(node: int, faction: int) -> bool:
	return net.types[node] == Theatre.Type.FORT and _is_enemy(node, faction)


## Cheapest trips to every node, counting danger as extra time.
func _routes_from(faction: int, mode: Journey.Ride, from: int) -> Dictionary:
	var key: Vector3i = Vector3i(faction, mode, from)
	if _routes.has(key):
		return _routes[key]
	var came: Dictionary[int, SupplyNet.Trip] = {}
	var cost: Dictionary[int, float] = {from: 0.0}
	var heap: MinHeap = MinHeap.new()
	heap.push(0.0, from)
	while not heap.is_empty():
		var node: int = heap.pop()
		if heap.key > cost[node] or (node != from and _blocks(node, faction)):
			continue
		for trip: SupplyNet.Trip in net.trips[mode][node]:
			if _blocks(trip.to, faction) or mutations.is_edge_closed(node, trip.to):
				continue
			if mode == Journey.Ride.PLANE and bases[trip.to].faction != faction:
				continue
			var risk: float = 1.0 + RISK_AVERSION * threat(faction, trip)
			var total: float = cost[node] + trip.seconds() * risk
			if total < cost.get(trip.to, INF):
				cost[trip.to] = total
				came[trip.to] = trip
				heap.push(total, trip.to)
	_routes[key] = came
	return came


static func _seconds(trips: Array[SupplyNet.Trip]) -> float:
	var total: float = 0.0
	for trip: SupplyNet.Trip in trips:
		total += trip.seconds()
	return total


static func _fuel(trips: Array[SupplyNet.Trip], mode: int) -> float:
	var total: float = 0.0
	for trip: SupplyNet.Trip in trips:
		total += trip.metres / 1000.0 * BURN[mode]
		if mode == Journey.Ride.TRUCK:
			total += trip.climb * BURN_CLIMB * PAYLOAD[mode]
	return total


func _bays(node: int, mode: int) -> int:
	return BAYS[net.types[node] + 1][mode]


## Decides who supplies whom, and so how much each base must pass on.
func _reorganise() -> void:
	for faction: int in Theatre.FACTIONS:
		var cost: Dictionary[int, float] = {faction: 0.0}
		var order: Array[int] = []
		var heap: MinHeap = MinHeap.new()
		heap.push(0.0, faction)
		while not heap.is_empty():
			var node: int = heap.pop()
			if node in order:
				continue
			order.append(node)
			if not _forwards(node):
				continue
			for other: int in bases.size():
				if bases[other].faction != faction or other in order:
					continue
				var hop: Vector2 = _hop(faction, node, other)
				if cost[node] + hop.x < cost.get(other, INF):
					cost[other] = cost[node] + hop.x
					bases[other].upstream = node
					bases[other].lead = hop.y
					heap.push(cost[other], other)
		for node: int in bases.size():
			if bases[node].faction == faction:
				_set_use(node)
				if node not in order:
					bases[node].upstream = -1
		for i: int in range(order.size() - 1, 0, -1):
			var base: Base = bases[order[i]]
			for good: int in Good.size():
				bases[base.upstream].demand[good] += base.demand[good]


## Cost and time of supplying one base from another by the best surface mode, or by air.
func _hop(faction: int, from: int, to: int) -> Vector2:
	var best: Vector2 = Vector2(INF, INF)
	for mode: int in PAYLOAD.size():
		if mode == Journey.Ride.PLANE and best.x < INF:
			break
		if _bays(from, mode) == 0 or _bays(to, mode) == 0:
			continue
		var trips: Array[SupplyNet.Trip] = route(faction, mode as Journey.Ride, from, to)
		if trips.is_empty():
			continue
		var time: float = _seconds(trips) + 2.0 * PAYLOAD[mode] / HANDLING[mode] * HOUR
		var cost: float = time + 2.0 * _fuel(trips, mode) / PAYLOAD[mode] * FUEL_WEIGHT
		if cost < best.x:
			best = Vector2(cost, time)
	return best


func _set_use(node: int) -> void:
	var base: Base = bases[node]
	_settle(base)
	var fighting: bool = false
	for trip: SupplyNet.Trip in net.trips[Journey.Ride.TRUCK][node]:
		fighting = fighting or _is_enemy(trip.to, base.faction)
	var upkeep: float = 1.0
	if base.faction >= 0 and base.faction < Faction.Id.size():
		upkeep = Faction.profile(base.faction as Faction.Id).upkeep_burn
	for good: int in Good.size():
		var daily: float = DAILY[good] * GARRISON[net.types[node] + 1]
		if good == Good.SUPPLIES:
			daily *= upkeep
		base.use[good] = daily / DAY * (FIGHTING[good] if fighting else 1.0)
		base.demand[good] = base.use[good]


## Takes what was used since the base was last looked at.
func _settle(base: Base) -> void:
	var since: float = now - base.as_of
	base.as_of = now
	if since <= 0.0 or base.faction == -1 or base.is_lz:
		return
	var short: float = 0.0
	for good: int in Good.size():
		if base.use[good] <= 0.0:
			continue
		var lasts: float = base.stock[good] / base.use[good]
		base.stock[good] = maxf(base.stock[good] - base.use[good] * since, 0.0)
		if good in [Good.SUPPLIES, Good.FUEL]:
			short = maxf(short, since - lasts)
	base.starved += short


func _review(faction: int) -> void:
	for node: int in bases.size():
		if bases[node].faction == faction and not is_landing(node):
			_settle(bases[node])
			_reorder(node)
	if expanding:
		_expand(faction)
	if attacks_enabled:
		_resolve_attacks(faction)


## Stage 5-9: Connects persistent ledgers, macro attrition, faction doctrine, and intel directly
## into the strategic war loop.
func _resolve_attacks(faction: int) -> void:
	var fa: Faction.Profile = Faction.profile(faction as Faction.Id)
	for node: int in bases.size():
		var base: Base = bases[node]
		if base.faction != faction or base.ledger == null or base.ledger.fit_count() < 6:
			continue
		for trip: SupplyNet.Trip in net.trips[Journey.Ride.TRUCK][node]:
			var enemy_node: int = trip.to
			if not _is_enemy(enemy_node, faction) or mutations.is_edge_closed(node, enemy_node):
				continue
			var enemy: Base = bases[enemy_node]
			if enemy.ledger == null:
				continue
			if use_intel:
				intel[faction].observe(
					enemy_node, enemy.faction, enemy.ledger.fit_count(), now, fa.recon_skill, _rng
				)
				var report: Intel.Report = intel[faction].get_report(enemy_node, now)
				if report != null and report.estimated_strength > base.ledger.fit_count() * 2:
					continue
			var fb: Faction.Profile = Faction.profile(enemy.faction as Faction.Id)
			var frontage: int = 8 if net.types[enemy_node] == Theatre.Type.FORT else 14
			var cfg: Attrition.Config = Attrition.Config.new()
			cfg.frontage_a = frontage
			cfg.frontage_b = frontage
			cfg.exposure_a = 0.42
			cfg.exposure_b = 0.26 if net.types[enemy_node] == Theatre.Type.FORT else 0.36
			cfg.break_loss_a = fa.break_loss_pct
			cfg.break_loss_b = fb.break_loss_pct
			cfg.fire_discipline_a = fa.fire_discipline
			cfg.fire_discipline_b = fb.fire_discipline
			var step: Attrition.StepResult = Attrition.step_hour(
				base.ledger, enemy.ledger, cfg, _rng
			)
			base.ledger.step_casualties(2.0, _rng)
			enemy.ledger.step_casualties(2.0, _rng)
			if base.stock[Good.SUPPLIES] > 1.0:
				var given: int = base.ledger.resupply_mags(
					int(minf(base.stock[Good.SUPPLIES], 20.0))
				)
				base.stock[Good.SUPPLIES] = maxf(
					base.stock[Good.SUPPLIES] - float(given) * 0.05, 0.0
				)
			if enemy.stock[Good.SUPPLIES] > 1.0:
				var def_given: int = enemy.ledger.resupply_mags(
					int(minf(enemy.stock[Good.SUPPLIES], 20.0))
				)
				enemy.stock[Good.SUPPLIES] = maxf(
					enemy.stock[Good.SUPPLIES] - float(def_given) * 0.05, 0.0
				)
			battles += 1
			if step.broken_b and not step.broken_a:
				capture(enemy_node, faction, node)
			elif step.broken_a and not step.broken_b:
				base.ledger.recover_morale(2.0)
			break


## Whether a base has the room to supply others and launch attacks.
func _forwards(node: int) -> bool:
	return net.types[node] in [-1, Theatre.Type.DEPOT, Theatre.Type.AIRFIELD]


## Troops a base must keep. Only those above it can be sent on.
func _kept(node: int, good: int) -> float:
	var garrison: float = GARRISON[net.types[node] + 1] * SOLDIER
	return garrison * 0.8 if good == Good.TROOPS else bases[node].use[good] * 12.0 * HOUR


## Reorders by the (s, S) rule: below demand x (lead time + margin), fill up to S.
func _reorder(node: int) -> void:
	var base: Base = bases[node]
	var want: PackedFloat64Array = [0.0, 0.0, 0.0, 0.0]
	var deadline: float = INF
	var refill: float = DEPOT_REFILL if _forwards(node) else REFILL
	for good: int in Good.size():
		var room: float = STORAGE[net.types[node] + 1]
		var base_level: float = 0.0
		if good == Good.TROOPS:
			room = GARRISON[net.types[node] + 1] * SOLDIER * 1.5
			base_level = _kept(node, good)
			if expanding and _forwards(node):
				base_level += RESERVE
		var low: float = base_level + base.demand[good] * (base.lead + MARGIN)
		low = minf(low, room * 0.7)
		var full: float = minf(room, low + base.demand[good] * refill)
		var coming: float = base.stock[good] + base.inbound[good]
		if coming < low:
			base.ordering = true
		want[good] = maxf(full - coming, 0.0)
		if good in [Good.SUPPLIES, Good.FUEL]:
			deadline = minf(deadline, coming / maxf(base.use[good], 1e-9))
	while base.ordering:
		var total: float = _sum(want)
		if total < 1.0:
			base.ordering = false
			return
		if not _dispatch(node, want, total, deadline):
			return


## Sends the cheapest vehicle that is worth filling and gets there in time. When none does and the
## base is running out, sends the fastest there is.
func _dispatch(node: int, want: PackedFloat64Array, total: float, deadline: float) -> bool:
	var fastest: Array = []
	var chosen: Array = []
	for mode: int in [Journey.Ride.SHIP, Journey.Ride.BOAT, Journey.Ride.TRUCK, Journey.Ride.PLANE]:
		if _bays(node, mode) == 0:
			continue
		for source: int in _sources(node, mode):
			var offer: Array = _offer(node, source, mode as Journey.Ride, want)
			if offer.is_empty():
				continue
			if fastest.is_empty() or offer[1] < fastest[1]:
				fastest = offer
			var worth: bool = _sum(offer[2]) >= PAYLOAD[mode] * WORTHWHILE[mode]
			# Flying is for emergencies, unless there is no other way in.
			if mode == Journey.Ride.PLANE and not chosen.is_empty():
				worth = false
			if worth and offer[1] < deadline and chosen.is_empty():
				chosen = offer
	if chosen.is_empty() and deadline < bases[node].lead + 0.5 * MARGIN:
		chosen = fastest
	if chosen.is_empty():
		return false
	var load: PackedFloat64Array = chosen[2]
	_send(chosen[0], chosen[3], node, load)
	for good: int in Good.size():
		want[good] -= load[good]
	return total > 0.0


func _sources(node: int, mode: int) -> Array[int]:
	var base: Base = bases[node]
	var found: Array[int] = []
	if mode == Journey.Ride.PLANE:
		for other: int in bases.size():
			if other != node and bases[other].faction == base.faction and net.is_airfield(other):
				found.append(other)
	else:
		if base.upstream != -1:
			found.append(base.upstream)
		if base.upstream != base.faction:
			found.append(base.faction)
	return found


## What one trip could bring: [vehicle, seconds until it is there, load, source].
func _offer(node: int, source: int, mode: Journey.Ride, want: PackedFloat64Array) -> Array:
	var faction: int = bases[node].faction
	if _bays(source, mode) == 0 or bases[source].faction != faction:
		return []
	var way: Array[SupplyNet.Trip] = route(faction, mode, source, node)
	if way.is_empty():
		return []
	var load: PackedFloat64Array = _load_for(source, want, PAYLOAD[mode])
	if _sum(load) < 1.0:
		return []
	var vehicle: Vehicle = _nearest_idle(faction, mode, source)
	if vehicle == null:
		return []
	var fuel: float = _fuel(way, mode) + _fuel(route(faction, mode, vehicle.at, source), mode)
	if not is_landing(source) and bases[source].stock[Good.FUEL] - load[Good.FUEL] < fuel:
		return []
	var time: float = _seconds(way) + _seconds(route(faction, mode, vehicle.at, source))
	time += 2.0 * _sum(load) / _rate(source, mode) * HOUR
	time += _wait(source, mode) + _wait(node, mode)
	return [vehicle, time, load, source]


## As much of what is wanted as the source can spare and the vehicle can hold, in proportion.
func _load_for(source: int, want: PackedFloat64Array, room: float) -> PackedFloat64Array:
	var load: PackedFloat64Array = want.duplicate()
	if is_landing(source):
		_refill_landing(source)
		for good: int in Good.size():
			load[good] = clampf(want[good], 0.0, maxf(bases[source].stock[good], 0.0))
	else:
		_settle(bases[source])
		for good: int in Good.size():
			var spare: float = bases[source].stock[good] - _kept(source, good)
			load[good] = clampf(want[good], 0.0, maxf(spare, 0.0))
	var total: float = _sum(load)
	if total > room:
		for good: int in Good.size():
			load[good] *= room / total
	return load


func _nearest_idle(faction: int, mode: Journey.Ride, source: int) -> Vehicle:
	var best: Vehicle = null
	var least: float = INF
	for vehicle: Vehicle in vehicles:
		if vehicle.faction != faction or vehicle.mode != mode or vehicle.state != State.IDLE:
			continue
		var away: float = 0.0
		if vehicle.at != source:
			var way: Array[SupplyNet.Trip] = route(faction, mode, vehicle.at, source)
			away = INF if way.is_empty() else _seconds(way)
		if away < least:
			least = away
			best = vehicle
	return best


## How long a new arrival would wait for a bay.
func _wait(node: int, mode: int) -> float:
	var base: Base = bases[node]
	var bays: int = maxi(_bays(node, mode), 1)
	var ahead: int = base.busy[mode] + base.queue[mode].size() - bays + 1
	return maxf(ahead, 0.0) * PAYLOAD[mode] / _rate(node, mode) * HOUR / bays


## Forts have no cranes.
func _rate(node: int, mode: int) -> float:
	return HANDLING[mode] * (0.5 if net.types[node] == Theatre.Type.FORT else 1.0)


## Sets a vehicle on its way: empty to the source, loaded to the target. The source pays the fuel.
func _send(vehicle: Vehicle, source: int, target: int, load: PackedFloat64Array) -> void:
	vehicle.source = source
	vehicle.target = target
	vehicle.cargo = load.duplicate()
	vehicle.loaded = false
	var there: Array[SupplyNet.Trip] = route(vehicle.faction, vehicle.mode, vehicle.at, source)
	var fuel: float = _fuel(there, vehicle.mode)
	fuel += _fuel(route(vehicle.faction, vehicle.mode, source, target), vehicle.mode)
	burnt[vehicle.faction] += fuel
	var base: Base = bases[source]
	if is_landing(source):
		for good: int in Good.size():
			base.stock[good] = maxf(base.stock[good] - load[good], 0.0)
		base.stock[Good.FUEL] = maxf(base.stock[Good.FUEL] - fuel, 0.0)
	else:
		for good: int in Good.size():
			base.stock[good] -= load[good]
		base.stock[Good.FUEL] = maxf(base.stock[Good.FUEL] - fuel, 0.0)
	for good: int in Good.size():
		bases[target].inbound[good] += 0.0 if vehicle.expedition else load[good]
	if vehicle.at == source:
		_join_queue(vehicle)
	else:
		_depart(vehicle, there)


func _depart(vehicle: Vehicle, way: Array[SupplyNet.Trip]) -> void:
	vehicle.route = way
	vehicle.state = State.MOVING
	vehicle.left = now
	vehicle.plan += 1
	var time: float = _seconds(way)
	_schedule(now + time, Event.ARRIVED, vehicle.id)
	var danger: float = 0.0
	for trip: SupplyNet.Trip in way:
		danger += threat(vehicle.faction, trip) * trip.seconds() / HOUR
	if danger > 0.0 and _rng.randf() < 1.0 - exp(-LOSS * danger):
		_schedule(now + time * _rng.randf(), Event.LOST, vehicle.id)


func _arrive(vehicle: Vehicle) -> void:
	vehicle.at = vehicle.route[-1].to
	var holder: int = bases[vehicle.at].faction
	if holder == vehicle.faction:
		_join_queue(vehicle)
	elif vehicle.expedition and vehicle.loaded and holder == -1:
		vehicle.state = State.HANDLING
		var rate: float = _rate(vehicle.at, vehicle.mode)
		if vehicle.mode == Journey.Ride.BOAT:
			rate /= BEACH
		_schedule(now + _sum(vehicle.cargo) / rate * HOUR, Event.HANDLED, vehicle.id)
	else:
		_divert(vehicle)


## Waits for a bay to load at the source or unload at the target.
func _join_queue(vehicle: Vehicle) -> void:
	var base: Base = bases[vehicle.at]
	vehicle.waiting = now
	vehicle.plan += 1
	if base.busy[vehicle.mode] < maxi(_bays(vehicle.at, vehicle.mode), 1):
		_handle(vehicle)
	else:
		vehicle.state = State.WAITING
		base.queue[vehicle.mode].append(vehicle)


func _handle(vehicle: Vehicle) -> void:
	bases[vehicle.at].busy[vehicle.mode] += 1
	vehicle.state = State.HANDLING
	longest_wait[vehicle.faction] = maxf(longest_wait[vehicle.faction], now - vehicle.waiting)
	var time: float = _sum(vehicle.cargo) / _rate(vehicle.at, vehicle.mode) * HOUR
	_schedule(now + maxf(time, 600.0), Event.HANDLED, vehicle.id)


func _finish_handling(vehicle: Vehicle) -> void:
	var base: Base = bases[vehicle.at]
	if vehicle.expedition and vehicle.loaded and base.faction != vehicle.faction:
		if base.faction != -1:
			_divert(vehicle)
			return
		var delivered_entries: int = maxi(int(round(vehicle.cargo[Good.TROOPS] / SOLDIER)), 0)
		# Move expedition troops into the ledger only; do not double-count in stock[TROOPS].
		vehicle.cargo[Good.TROOPS] = 0.0
		capture(vehicle.at, vehicle.faction, -1, delivered_entries)
		sync_troops_stock(vehicle.at)
		base.busy[vehicle.mode] += 1
	base.busy[vehicle.mode] = maxi(base.busy[vehicle.mode] - 1, 0)
	if not base.queue[vehicle.mode].is_empty():
		_handle(base.queue[vehicle.mode].pop_front())
	if vehicle.loaded:
		_unload(vehicle)
		return
	vehicle.loaded = true
	var way: Array[SupplyNet.Trip] = route(
		vehicle.faction, vehicle.mode, vehicle.at, vehicle.target
	)
	if way.is_empty() or not _welcome(vehicle, vehicle.target):
		_drop_order(vehicle)
		_unload(vehicle)
	else:
		_depart(vehicle, way)


func _unload(vehicle: Vehicle) -> void:
	var base: Base = bases[vehicle.at]
	_settle(base)
	for good: int in Good.size():
		if good == Good.TROOPS and vehicle.cargo[good] > 0.0:
			var arrived: int = int(round(vehicle.cargo[good] / SOLDIER))
			if base.ledger == null:
				base.ledger = Ledger.new()
			for i: int in arrived:
				var e: Ledger.Entry = Ledger.Entry.new()
				e.id = base.ledger.next_id
				base.ledger.next_id += 1
				e.temper = Nerve.draw_temper(_rng.randf())
				e.mags_left = 7
				e.morale = Nerve.NERVE[e.temper]
				base.ledger.entries.append(e)
			sync_troops_stock(vehicle.at)
		else:
			base.stock[good] += vehicle.cargo[good]
		if vehicle.at == vehicle.target:
			delivered[vehicle.faction][vehicle.mode] += vehicle.cargo[good]
	_drop_order(vehicle)
	if vehicle.ferried != null:
		vehicle.ferried.at = vehicle.at
		_rest(vehicle.ferried)
		vehicle.ferried = null
	_rest(vehicle)


## The target stops counting on this cargo.
func _drop_order(vehicle: Vehicle) -> void:
	if vehicle.target != -1 and not vehicle.expedition:
		var base: Base = bases[vehicle.target]
		for good: int in Good.size():
			base.inbound[good] = maxf(base.inbound[good] - vehicle.cargo[good], 0.0)
	vehicle.target = -1


func _rest(vehicle: Vehicle) -> void:
	vehicle.state = State.IDLE
	vehicle.expedition = false
	vehicle.loaded = false
	vehicle.source = -1
	vehicle.cargo = [0.0, 0.0, 0.0, 0.0]
	vehicle.plan += 1


func _lose(vehicle: Vehicle) -> void:
	_drop_order(vehicle)
	vehicle.state = State.LOST
	vehicle.plan += 1
	lost[vehicle.faction] += 1
	vehicle_lost.emit(vehicle)
	if vehicle.ferried != null:
		_lose(vehicle.ferried)
		vehicle.ferried = null


func _welcome(vehicle: Vehicle, node: int) -> bool:
	var holder: int = bases[node].faction
	return holder == vehicle.faction or (vehicle.expedition and holder == -1)


func _may_go_on(vehicle: Vehicle) -> bool:
	for trip: SupplyNet.Trip in vehicle.route:
		if _blocks(trip.to, vehicle.faction):
			return false
	return _welcome(vehicle, vehicle.route[-1].to)


## Planes make for the nearest friendly airfield; everything else turns back the way it came.
func _divert(vehicle: Vehicle) -> void:
	var here: Vector2 = where(vehicle)
	var way: Array[SupplyNet.Trip] = []
	if vehicle.mode == Journey.Ride.PLANE:
		for node: int in bases.size():
			if bases[node].faction == vehicle.faction and net.is_airfield(node):
				var flight: SupplyNet.Trip = SupplyNet.fly(here, net.nodes[node].at)
				flight.to = node
				if way.is_empty() or flight.metres < way[0].metres:
					way = [flight]
	else:
		way = _way_back(vehicle)
	_drop_order(vehicle)
	vehicle.expedition = false
	if way.is_empty():
		_lose(vehicle)
		return
	# What it carries goes to whoever takes it in. An empty one just stops there.
	vehicle.loaded = true
	burnt[vehicle.faction] += _fuel(way, vehicle.mode)
	_depart(vehicle, way)


func _way_back(vehicle: Vehicle) -> Array[SupplyNet.Trip]:
	var way: Array[SupplyNet.Trip] = []
	var since: float = now - vehicle.left
	var node: int = vehicle.at
	if vehicle.state == State.MOVING or vehicle.at == vehicle.route[-1].to:
		for trip: SupplyNet.Trip in vehicle.route:
			if since <= 0.0:
				break
			way.push_front(trip.back(since))
			since -= trip.seconds()
			node = vehicle.route[0].from
	if bases[node].faction == vehicle.faction:
		return way
	var best: Array[SupplyNet.Trip] = []
	for other: int in bases.size():
		if bases[other].faction == vehicle.faction:
			var onward: Array[SupplyNet.Trip] = route(vehicle.faction, vehicle.mode, node, other)
			if not onward.is_empty() and (best.is_empty() or _seconds(onward) < _seconds(best)):
				best = onward
	if best.is_empty():
		return best
	way.append_array(best)
	return way


## Sends troops to the empty base that can be reached soonest, by road or by landing craft.
func _expand(faction: int) -> void:
	var out: Dictionary[int, bool] = {}
	for vehicle: Vehicle in vehicles:
		if vehicle.faction == faction and vehicle.expedition and vehicle.state != State.LOST:
			out[vehicle.target] = true
	var most: int = EXPEDITIONS if net.has_road(faction) else SEA_EXPEDITIONS
	if out.size() >= most:
		return
	var best: Array = []
	var least: float = INF
	for mode: int in [Journey.Ride.TRUCK, Journey.Ride.BOAT]:
		var force: PackedFloat64Array = [0.65, 0.25, 0.1, 0.0]
		for good: int in Good.size():
			force[good] *= PAYLOAD[mode] - (CONVOY_WEIGHT if mode == Journey.Ride.BOAT else 0.0)
		for source: int in bases.size():
			if bases[source].faction != faction or _bays(source, mode) == 0:
				continue
			if _sum(_load_for(source, force, INF)) < _sum(force) * 0.9:
				continue
			var vehicle: Vehicle = _nearest_idle(faction, mode as Journey.Ride, source)
			if vehicle == null:
				continue
			for node: int in bases.size():
				if bases[node].faction != -1 or out.has(node):
					continue
				var way: Array[SupplyNet.Trip] = route(faction, mode as Journey.Ride, source, node)
				if way.is_empty():
					continue
				var time: float = _seconds(way)
				time += _seconds(route(faction, mode as Journey.Ride, vehicle.at, source))
				if mode == Journey.Ride.BOAT:
					time += PAYLOAD[mode] / HANDLING[mode] * BEACH * HOUR
				if time < least:
					least = time
					best = [vehicle, source, node, force]
	if not best.is_empty():
		var chosen: Vehicle = best[0]
		chosen.expedition = true
		if chosen.mode == Journey.Ride.BOAT:
			_take_aboard(chosen, best[1])
		_send(chosen, best[1], best[2], best[3])


## Puts an idle truck convoy on a landing craft, so there are trucks on the far shore.
func _take_aboard(craft: Vehicle, source: int) -> void:
	for vehicle: Vehicle in vehicles:
		if (
			vehicle.faction == craft.faction
			and vehicle.mode == Journey.Ride.TRUCK
			and vehicle.state == State.IDLE
			and vehicle.at == source
		):
			vehicle.state = State.ABOARD
			craft.ferried = vehicle
			return


func _schedule(time: float, kind: Event, subject: int) -> void:
	var plan: int = vehicles[subject].plan if kind != Event.REVIEW else 0
	_events.push(time, _details.size())
	_details.append([kind, subject, plan])


static func _sum(goods: PackedFloat64Array) -> float:
	return goods[0] + goods[1] + goods[2] + goods[3]
