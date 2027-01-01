class_name Ledger
extends RefCounted
## Stage 5: Persistent soldier ledger for airtight macro <-> micro handoffs.
## Nothing is rolled twice: every unit carries its exact surviving soldiers, their temper,
## health state, remaining magazines, and morale across distant hourly ticks and live skirmishes.

enum HealthState { FIT, WOUNDED, DOWN, DEAD, CAPTURED }


class Entry:
	extends RefCounted
	var id: int
	var temper: Nerve.Temper = Nerve.Temper.FOLLOWER
	var health_state: HealthState = HealthState.FIT
	var health: float = 100.0
	var weapon: Weapon = Weapon.new()
	var nerve: Nerve = Nerve.new()
	var condition: InfantryCondition = InfantryCondition.new()
	var bot_rng: RandomNumberGenerator
	var bleeding: float = 0.0
	var has_pose: bool = false
	var pose_site: int = -1
	var position: Vector3
	var facing: float
	var tactics: Dictionary = {}
	var mags_left: int:
		get:
			return weapon.spares + int(weapon.ammo > 0)
		set(value):
			var count: int = maxi(value, 0)
			if count == 0:
				weapon.ammo = 0
				weapon.spares = 0
			elif weapon.ammo == 0 and weapon.spares <= 0:
				weapon.ammo = weapon.magazine_size
				weapon.spares = count - 1
			else:
				weapon.spares = count - int(weapon.ammo > 0)
	var morale: float = 0.6

	func _init() -> void:
		weapon.spares = 6

	func is_fit() -> bool:
		return health_state == HealthState.FIT or health_state == HealthState.WOUNDED

	func is_alive() -> bool:
		return health_state != HealthState.DEAD

	## Hit weight by nerve: aggressive fighters peek more often, so grinding fights deplete them first.
	func peek_weight() -> float:
		match temper:
			Nerve.Temper.FIGHTER:
				return 1.5
			Nerve.Temper.FOLLOWER:
				return 1.0
			_:
				return 0.45


var entries: Array[Entry] = []
var next_id: int = 1


static func embark(war: War, vehicle: War.Vehicle, source: int) -> void:
	var count: int = floori(vehicle.cargo[War.Good.TROOPS] / War.SOLDIER)
	if count <= 0:
		vehicle.cargo[War.Good.TROOPS] = 0.0
		return
	if war.is_landing(source):
		vehicle.roster = Ledger.create(count, war._rng.randi())
		war.register_ledger(vehicle.roster)
	elif war.bases[source].ledger != null:
		war.bases[source].ledger.transfer_fit_to(vehicle.roster, count)
	vehicle.cargo[War.Good.TROOPS] = float(vehicle.roster.entries.size()) * War.SOLDIER


static func create(count: int, seed_value: int = 1, start_mags: int = 7) -> Ledger:
	var ledger: Ledger = Ledger.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	for i: int in count:
		var e: Entry = Entry.new()
		e.id = ledger.next_id
		ledger.next_id += 1
		e.temper = Nerve.draw_temper(rng.randf())
		e.mags_left = start_mags
		e.morale = Nerve.NERVE[e.temper]
		ledger.entries.append(e)
	return ledger


func fit_count() -> int:
	var n: int = 0
	for e: Entry in entries:
		if e.is_fit():
			n += 1
	return n


func down_count() -> int:
	var n: int = 0
	for e: Entry in entries:
		if e.health_state == HealthState.DOWN:
			n += 1
	return n


func dead_count() -> int:
	var n: int = 0
	for e: Entry in entries:
		if e.health_state == HealthState.DEAD:
			n += 1
	return n


func total_mags() -> int:
	var total: int = 0
	for e: Entry in entries:
		if e.is_alive():
			total += e.mags_left
	return total


func mean_morale() -> float:
	var total: float = 0.0
	var count: int = 0
	for e: Entry in entries:
		if e.is_fit():
			total += e.morale
			count += 1
	return total / float(count) if count > 0 else 0.0


## Samples one fit soldier weighted by peek_weight() (fighters more exposed than shirkers).
func pick_fit_weighted(rng: RandomNumberGenerator) -> Entry:
	var total_weight: float = 0.0
	for e: Entry in entries:
		if e.is_fit():
			total_weight += e.peek_weight()
	if total_weight <= 0.0:
		return null
	var roll: float = rng.randf() * total_weight
	var acc: float = 0.0
	for e: Entry in entries:
		if e.is_fit():
			acc += e.peek_weight()
			if roll <= acc:
				return e
	return null


## Applies a casualty to a specific ledger entry and drops squad morale realistically.
func inflict_casualty(entry: Entry, lethal: bool) -> void:
	if entry == null or not entry.is_fit():
		return
	var fit_before: int = maxi(fit_count(), 1)
	if lethal:
		entry.health_state = HealthState.DEAD
		entry.health = 0.0
	else:
		entry.health_state = HealthState.DOWN
		entry.health = 45.0
	var loss_shock: float = maxf(1.2 / float(fit_before), 0.08)
	for e: Entry in entries:
		if e.is_fit():
			e.morale = clampf(e.morale - loss_shock, -1.0, 1.0)


## Gradually recovers fit soldiers' morale toward their baseline temper nerve during quiet hours.
func recover_morale(hours: float) -> void:
	var rate: float = 1.0 - exp(-0.12 * maxf(hours, 0.0))
	for e: Entry in entries:
		if e.is_fit():
			var base: float = Nerve.NERVE[e.temper]
			e.morale = lerpf(e.morale, base, rate)


## Spends magazines across fit soldiers, redistributing from casualties when needed.
func expend_mags(amount: int) -> int:
	var spent: int = 0
	for e: Entry in entries:
		if spent >= amount:
			break
		if e.is_fit() and e.mags_left > 0:
			var take: int = mini(e.mags_left, amount - spent)
			e.mags_left -= take
			spent += take
	if spent < amount:
		for e: Entry in entries:
			if spent >= amount:
				break
			if e.health_state == HealthState.DOWN and e.mags_left > 0:
				var take: int = mini(e.mags_left, amount - spent)
				e.mags_left -= take
				spent += take
	return spent


## Folds live skirmish soldier states back into the ledger by id.
func absorb(id: int, health: float, down: bool, mags_left: int, morale: float) -> void:
	for e: Entry in entries:
		if e.id == id:
			e.health = clampf(health, 0.0, 100.0)
			if e.health <= 0.0:
				e.health_state = HealthState.DEAD
			elif down:
				e.health_state = HealthState.DOWN
			elif e.health < 99.0:
				e.health_state = HealthState.WOUNDED
			else:
				e.health_state = HealthState.FIT
			e.mags_left = maxi(mags_left, 0)
			e.morale = clampf(morale, -1.0, 1.0)
			return


## Moves up to `count` fit soldiers into `dest` so captures never create soldiers from nothing.
func transfer_fit_to(dest: Ledger, count: int) -> int:
	var moved: int = 0
	var remaining: Array[Entry] = []
	for e: Entry in entries:
		if moved < count and e.is_fit():
			dest.entries.append(e)
			moved += 1
		else:
			remaining.append(e)
	entries = remaining
	return moved


## Replenishes magazines on fit soldiers up to `max_per_soldier` from real base supply.
func resupply_mags(available: int, max_per_soldier: int = 7) -> int:
	var used: int = 0
	for e: Entry in entries:
		if used >= available:
			break
		if e.is_fit() and e.mags_left < max_per_soldier:
			var give: int = mini(max_per_soldier - e.mags_left, available - used)
			e.mags_left += give
			used += give
	return used


## Advances downed soldiers over time: some recover to wounded, some die without evacuation.
func step_casualties(hours: float, rng: RandomNumberGenerator) -> void:
	var p_die: float = 1.0 - exp(-0.04 * maxf(hours, 0.0))
	var p_recover: float = 1.0 - exp(-0.02 * maxf(hours, 0.0))
	for e: Entry in entries:
		if e.health_state != HealthState.DOWN:
			continue
		var roll: float = rng.randf()
		if roll < p_die:
			e.health_state = HealthState.DEAD
			e.health = 0.0
		elif roll < p_die + p_recover:
			e.health_state = HealthState.WOUNDED
			e.health = 70.0
