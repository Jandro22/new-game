class_name Battle
extends RefCounted
## A battle produced by War for the player to fight in the depot.
## Both sides draw ammunition and mortar bombs from their own base SUPPLIES stock;
## unused stock is returned when the battle finishes.

enum Phase { APPROACH, FIGHT, RETURN }

static var _macro_calibration: Calibration.Result

var node: int = -1
var from_node: int = -1
var attacker: int = 0
var defender: int = 1
var attacker_ledger: Ledger = null
var defender_ledger: Ledger = null
var attacker_ammo_mags: int = 24
var defender_ammo_mags: int = 24
var attacker_mortar_bombs: int = 4
var defender_mortar_bombs: int = 4
var convoy_coming: bool = false
var id: int = -1
var phase: Phase = Phase.APPROACH
var vehicle: War.Vehicle
var trip: SupplyNet.Trip
var arrives: float
var runtime: Dictionary = {}
var distant_remainder: float = 0.0


static func from_war(war: War, from_node: int, target_node: int) -> Battle:
	var b: Battle = Battle.new()
	b.from_node = from_node
	b.node = target_node
	b.attacker = war.bases[from_node].faction
	b.defender = war.bases[target_node].faction
	if war.bases[from_node].ledger == null:
		war.bases[from_node].ledger = Ledger.new()
	if war.bases[target_node].ledger == null:
		war.bases[target_node].ledger = Ledger.new()
	b.attacker_ledger = war.bases[from_node].ledger
	b.defender_ledger = war.bases[target_node].ledger
	var att_sup: float = maxf(war.bases[from_node].stock[War.Good.SUPPLIES], 0.0)
	var def_sup: float = maxf(war.bases[target_node].stock[War.Good.SUPPLIES], 0.0)
	b.attacker_ammo_mags = clampi(int(att_sup * 0.15), 0, 96)
	b.defender_ammo_mags = clampi(int(def_sup * 0.15), 0, 96)
	b.attacker_mortar_bombs = clampi(int(att_sup * 0.01), 0, 8)
	b.defender_mortar_bombs = clampi(int(def_sup * 0.01), 0, 8)
	war.bases[from_node].stock[War.Good.SUPPLIES] = maxf(
		att_sup - float(b.attacker_ammo_mags) * 0.05 - float(b.attacker_mortar_bombs) * 0.5, 0.0
	)
	war.bases[target_node].stock[War.Good.SUPPLIES] = maxf(
		def_sup - float(b.defender_ammo_mags) * 0.05 - float(b.defender_mortar_bombs) * 0.5, 0.0
	)
	b.convoy_coming = war.bases[from_node].inbound[War.Good.SUPPLIES] > 0.0
	return b


static func apply_to_war(
	war: War, battle: Battle, attacker_won: bool, att_mags_left: int = 0, def_mags_left: int = 0
) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = int(war.now) + maxi(battle.node, 1) * 31
	war.bases[battle.from_node].stock[War.Good.SUPPLIES] += float(maxi(att_mags_left, 0)) * 0.05
	war.bases[battle.node].stock[War.Good.SUPPLIES] += float(maxi(def_mags_left, 0)) * 0.05
	if battle.attacker_ledger != null:
		battle.attacker_ledger.step_casualties(2.0, rng)
		battle.attacker_ledger.recover_morale(2.0 if attacker_won else 0.75)
	if battle.defender_ledger != null:
		battle.defender_ledger.step_casualties(2.0, rng)
		if not attacker_won:
			battle.defender_ledger.recover_morale(2.0)
	if attacker_won:
		war.capture(battle.node, battle.attacker, battle.from_node)
	war.sync_troops_stock(battle.from_node)
	war.sync_troops_stock(battle.node)


static func resolve_contact(war: War, node: int, enemy_node: int) -> bool:
	var base: War.Base = war.bases[node]
	var enemy: War.Base = war.bases[enemy_node]
	if base.ledger == null or enemy.ledger == null or base.faction == enemy.faction:
		return true
	var outcome: Vector2i = _attrition(war, base.ledger, enemy.ledger, node, enemy_node)
	if outcome.y > outcome.x:
		war.capture(enemy_node, base.faction, node)
	elif outcome.x:
		base.ledger.recover_morale(2.0)
	war.sync_troops_stock(node)
	war.sync_troops_stock(enemy_node)
	return outcome != Vector2i.ZERO


static func _config(attacker: int, defender: int, site_type: int) -> Attrition.Config:
	var fa: Faction.Profile = Faction.profile(attacker as Faction.Id)
	var fb: Faction.Profile = Faction.profile(defender as Faction.Id)
	var frontage: int = 8 if site_type == Theatre.Type.FORT else 14
	var cfg: Attrition.Config = Attrition.Config.new()
	cfg.frontage_a = frontage
	cfg.frontage_b = frontage
	cfg.exposure_a = 0.42
	cfg.exposure_b = 0.26 if site_type == Theatre.Type.FORT else 0.36
	if _macro_calibration == null:
		_macro_calibration = Calibration.run_regime(Calibration.Regime.DUG_IN_DEFENSE, 16, 17)
	# The proxy's casualty rate already includes the sampled cover. Normalize to this
	# encounter's mean exposure because Attrition applies each side's exposure separately.
	cfg.rounds_per_casualty = maxf(
		1.0, _macro_calibration.rounds_per_casualty * (cfg.exposure_a + cfg.exposure_b) * 0.5
	)
	cfg.p0 = _macro_calibration.fitted_p0
	cfg.beta = _macro_calibration.fitted_beta
	var ratio: float = _macro_calibration.wounded_to_killed
	cfg.wounded_share = ratio / (1.0 + ratio)
	cfg.break_loss_a = fa.break_loss_pct
	cfg.break_loss_b = fb.break_loss_pct
	cfg.fire_discipline_a = fa.fire_discipline
	cfg.fire_discipline_b = fb.fire_discipline
	cfg.engagement_range_a = fa.engagement_range
	cfg.engagement_range_b = fb.engagement_range
	return cfg


static func _attrition(war: War, a: Ledger, b: Ledger, source: int, target: int) -> Vector2i:
	var base: War.Base = war.bases[source]
	var enemy: War.Base = war.bases[target]
	var cfg: Attrition.Config = _config(base.faction, enemy.faction, war.net.types[target])
	if a.fit_count() == 0 or b.fit_count() == 0:
		return Vector2i(int(a.fit_count() == 0), int(b.fit_count() == 0))
	if base.stock[War.Good.SUPPLIES] <= 0.05:
		cfg.fire_discipline_a *= 0.7
		cfg.break_loss_a *= 0.75
	if enemy.stock[War.Good.SUPPLIES] <= 0.05:
		cfg.fire_discipline_b *= 0.7
		cfg.break_loss_b *= 0.75
	for side: int in 2:
		var stock: War.Base = base if side == 0 else enemy
		var roster: Ledger = a if side == 0 else b
		var given: int = roster.resupply_mags(
			int(minf(stock.stock[War.Good.SUPPLIES] / 0.05, 20.0))
		)
		stock.stock[War.Good.SUPPLIES] = maxf(stock.stock[War.Good.SUPPLIES] - given * 0.05, 0.0)
	var step: Attrition.StepResult = Attrition.step_hour(a, b, cfg, war._rng)
	a.step_casualties(1.0, war._rng)
	b.step_casualties(1.0, war._rng)
	war.battles += 1
	return Vector2i(int(step.broken_a), int(step.broken_b))


## Launch at most one assault per faction review. A real transport and roster remain committed.
static func plan_front(war: War, faction: int) -> void:
	var reserved: Dictionary[int, bool] = {}
	for operation: Battle in war.operations.values():
		reserved[operation.from_node] = true
		if operation.phase != Phase.RETURN:
			reserved[operation.node] = true
	var best: SupplyNet.Trip
	var carrier: War.Vehicle
	var best_score: float = INF
	var doctrine: Faction.Profile = Faction.profile(faction as Faction.Id)
	var available: Dictionary[Vector2i, War.Vehicle] = {}
	for transport: War.Vehicle in war.vehicles:
		if transport.faction == faction and transport.state == War.State.IDLE:
			available[Vector2i(transport.at, transport.mode)] = transport
	for source: int in war.bases.size():
		var base: War.Base = war.bases[source]
		if base.faction != faction or reserved.has(source) or base.ledger == null:
			continue
		var fit: int = (
			floori(base.stock[War.Good.TROOPS] / War.SOLDIER)
			if war.is_landing(source)
			else base.ledger.fit_count()
		)
		if fit < 12 or base.stock[War.Good.SUPPLIES] < 1.0:
			continue
		for mode: int in [Journey.Ride.TRUCK, Journey.Ride.BOAT, Journey.Ride.SHIP]:
			var transport: War.Vehicle = available.get(Vector2i(source, mode))
			if transport == null:
				continue
			for route: SupplyNet.Trip in war.net.trips[mode][source]:
				var target: int = route.to
				var enemy: War.Base = war.bases[target]
				if (
					reserved.has(target)
					or not war._is_enemy(target, faction)
					or enemy.ledger == null
				):
					continue
				if war.mutations.is_edge_closed(source, target):
					continue
				var strength: int = enemy.ledger.fit_count()
				if war.use_intel:
					war.intel[faction].observe(
						target, enemy.faction, strength, war.now, doctrine.recon_skill, war._rng
					)
					var report: Intel.Report = war.intel[faction].get_report(target, war.now)
					if report != null:
						strength = report.estimated_strength
				var fuel: float = 2.0 * War._fuel([route], mode)
				if fuel > base.stock[War.Good.FUEL]:
					continue
				var score: float = (route.seconds() + War.HOUR) * (1.0 + float(strength) / fit)
				if score < best_score:
					best_score = score
					best = route
					carrier = transport
	if best != null:
		launch(war, best, carrier)


static func launch(war: War, route: SupplyNet.Trip, carrier: War.Vehicle) -> Battle:
	var base: War.Base = war.bases[route.from]
	var enemy: War.Base = war.bases[route.to]
	var operation: Battle = Battle.new()
	operation.id = war.next_operation
	war.next_operation += 1
	operation.from_node = route.from
	operation.node = route.to
	operation.attacker = base.faction
	operation.defender = enemy.faction
	operation.attacker_ledger = Ledger.new()
	operation.defender_ledger = enemy.ledger
	if war.is_landing(route.from):
		war._refill_landing(route.from)
		var available: int = floori(base.stock[War.Good.TROOPS] / War.SOLDIER)
		var count: int = mini(48, available >> 1)
		operation.attacker_ledger = Ledger.create(count, war._rng.randi())
		war.register_ledger(operation.attacker_ledger)
		base.stock[War.Good.TROOPS] = maxf(0.0, base.stock[War.Good.TROOPS] - count * War.SOLDIER)
	else:
		base.ledger.transfer_fit_to(
			operation.attacker_ledger, mini(48, base.ledger.fit_count() >> 1)
		)
	operation.vehicle = carrier
	operation.trip = route
	operation.arrives = war.now + route.seconds()
	carrier.state = War.State.ASSAULT
	carrier.source = route.from
	carrier.target = route.to
	carrier.left = war.now
	carrier.route = [route]
	carrier.roster = operation.attacker_ledger
	var fuel: float = 2.0 * War._fuel([route], carrier.mode)
	base.stock[War.Good.FUEL] = maxf(0.0, base.stock[War.Good.FUEL] - fuel)
	war.burnt[carrier.faction] += fuel
	war.sync_troops_stock(route.from)
	war.operations[operation.id] = operation
	war._schedule(operation.arrives, War.Event.FRONT, operation.id)
	return operation


static func step_operation(war: War, id: int) -> void:
	var operation: Battle = war.operations.get(id)
	if operation == null:
		return
	if operation.phase == Phase.RETURN:
		if war.now >= operation.arrives:
			operation._complete_return(war)
		return
	if (
		war.bases[operation.from_node].faction != operation.attacker
		or war.bases[operation.node].faction != operation.defender
		or war.mutations.is_edge_closed(operation.from_node, operation.node)
	):
		operation.finish(war, false)
		return
	if operation.phase == Phase.APPROACH:
		operation.phase = Phase.FIGHT
		operation.vehicle.at = operation.node
		operation.vehicle.route.clear()
	elif war.local_engagement.y != operation.node:
		var result: Vector2i = _attrition(
			war,
			operation.attacker_ledger,
			operation.defender_ledger,
			operation.from_node,
			operation.node
		)
		war.sync_troops_stock(operation.node)
		if result != Vector2i.ZERO:
			operation.finish(war, result.y > result.x)
			return
	war._schedule(war.now + War.HOUR, War.Event.FRONT, id)


func finish(war: War, attacker_won: bool) -> void:
	if phase == Phase.RETURN:
		return
	if attacker_won and war.bases[node].faction == defender:
		war.capture(node, attacker)
		war.bases[node].ledger.entries.append_array(attacker_ledger.entries)
		attacker_ledger.entries.clear()
		war.sync_troops_stock(node)
	elif not attacker_won:
		for entry: Ledger.Entry in attacker_ledger.entries:
			if entry.is_alive() and entry.nerve.surrendered:
				entry.health_state = Ledger.HealthState.CAPTURED
	phase = Phase.RETURN
	vehicle.left = war.now
	vehicle.route = [trip.back(trip.seconds())]
	arrives = war.now + trip.seconds()
	if war.local_engagement.y == node:
		war.local_engagement = Vector2i(-1, -1)
	war._schedule(arrives, War.Event.FRONT, id)


func _complete_return(war: War) -> void:
	var base: War.Base = war.bases[from_node]
	if base.faction == attacker:
		base.ledger.entries.append_array(attacker_ledger.entries)
		attacker_ledger.entries.clear()
		vehicle.at = from_node
		vehicle.target = -1
		war._rest(vehicle)
		war.sync_troops_stock(from_node)
	else:
		war._lose(vehicle)
	war.operations.erase(id)
