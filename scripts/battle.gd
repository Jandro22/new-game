class_name Battle
extends RefCounted
## A battle produced by War for the player to fight in the depot.
## Both sides draw ammunition and mortar bombs from their own base SUPPLIES stock;
## unused stock is returned when the battle finishes.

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


static func advance_approach(war: War, source: int, trip: SupplyNet.Trip) -> void:
	var pair: Vector2i = Vector2i(source, trip.to)
	if not war.approaches.has(pair):
		war.approaches[pair] = war.now + trip.seconds()
		return
	if war.now >= war.approaches[pair] and resolve_contact(war, source, trip.to):
		war.approaches.erase(pair)


static func resolve_contact(war: War, node: int, enemy_node: int) -> bool:
	var base: War.Base = war.bases[node]
	var enemy: War.Base = war.bases[enemy_node]
	if base.ledger == null or enemy.ledger == null or base.faction == enemy.faction:
		return true
	var faction: int = base.faction
	var fa: Faction.Profile = Faction.profile(faction as Faction.Id)
	var fb: Faction.Profile = Faction.profile(enemy.faction as Faction.Id)
	var frontage: int = 8 if war.net.types[enemy_node] == Theatre.Type.FORT else 14
	var cfg: Attrition.Config = Attrition.Config.new()
	cfg.frontage_a = frontage
	cfg.frontage_b = frontage
	cfg.exposure_a = 0.42
	cfg.exposure_b = 0.26 if war.net.types[enemy_node] == Theatre.Type.FORT else 0.36
	cfg.break_loss_a = fa.break_loss_pct
	cfg.break_loss_b = fb.break_loss_pct
	cfg.fire_discipline_a = fa.fire_discipline
	cfg.fire_discipline_b = fb.fire_discipline
	var step: Attrition.StepResult = Attrition.step_hour(base.ledger, enemy.ledger, cfg, war._rng)
	base.ledger.step_casualties(2.0, war._rng)
	enemy.ledger.step_casualties(2.0, war._rng)
	if base.stock[War.Good.SUPPLIES] > 1.0:
		var given: int = base.ledger.resupply_mags(int(minf(base.stock[War.Good.SUPPLIES], 20.0)))
		base.stock[War.Good.SUPPLIES] = maxf(
			base.stock[War.Good.SUPPLIES] - float(given) * 0.05, 0.0
		)
	if enemy.stock[War.Good.SUPPLIES] > 1.0:
		var def_given: int = enemy.ledger.resupply_mags(
			int(minf(enemy.stock[War.Good.SUPPLIES], 20.0))
		)
		enemy.stock[War.Good.SUPPLIES] = maxf(
			enemy.stock[War.Good.SUPPLIES] - float(def_given) * 0.05, 0.0
		)
	war.battles += 1
	if step.broken_b and not step.broken_a:
		war.capture(enemy_node, faction, node)
	elif step.broken_a:
		base.ledger.recover_morale(2.0)
	war.sync_troops_stock(node)
	war.sync_troops_stock(enemy_node)
	return step.broken_a or step.broken_b
