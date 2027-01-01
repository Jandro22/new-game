class_name Calibration
extends RefCounted
## Stage 4 (abstract proxy): Headless empirical calibration across three tactical regimes:
##   - Meeting Engagement
##   - Dug-In Defense
##   - Prepared Assault
## NOTE: This runs a fast standalone dice proxy, not the live 3D Skirmish scene.
## Exports fitted coefficients for Stage 5 macro attrition.

enum Regime { MEETING, DUG_IN_DEFENSE, PREPARED_ASSAULT }

## Per-regime exposure and representative range. Hit odds come from the measured 3D fit;
## suppression and casualty conversion below remain an approximate fast proxy.
const EXPOSURE_A: Array[float] = [0.45, 0.55, 0.70]
const EXPOSURE_B: Array[float] = [0.45, 0.16, 0.18]
const REGIME_RANGE: Array[float] = [30.0, 45.0, 70.0]
## Minimum target certainty before a bot spends ammunition (below dug-in exposure 0.16-0.18).
const CERTAINTY_GATE: float = 0.10
const MAG_ROUNDS: int = 30
const START_MAGS: int = 7
const DT: float = 0.5
const MAX_SECONDS: float = 1200.0
const SQUAD_SIZE: int = 8


class Result:
	extends RefCounted
	var regime: Regime
	var runs: int = 0
	var rounds_per_casualty: float = 0.0
	var pinned_fraction: float = 0.0
	var break_casualty_pct: float = 0.0
	var wounded_to_killed: float = 0.0
	var quiet_fraction: float = 0.0
	var fitted_p0: float = 0.65
	var fitted_beta: float = 1.4


class _SimUnit:
	extends RefCounted
	var nerves: Array[Nerve] = []
	var alive: Array[bool] = []
	var down: Array[bool] = []
	var mags: Array[int] = []
	var health: Array[float] = []
	var exposure: float = 0.45

	func fit_count() -> int:
		var count: int = 0
		for i: int in nerves.size():
			if alive[i] and not down[i]:
				count += 1
		return count

	func broken_count() -> int:
		var count: int = 0
		for i: int in nerves.size():
			if alive[i] and not down[i] and nerves[i].broken:
				count += 1
		return count

	func pinned_count() -> int:
		var count: int = 0
		for i: int in nerves.size():
			if alive[i] and not down[i] and nerves[i].is_pinned():
				count += 1
		return count

	func casualty_count() -> int:
		var count: int = 0
		for i: int in nerves.size():
			if not alive[i] or down[i]:
				count += 1
		return count

	func share_ammo() -> void:
		var donor: int = -1
		var max_mags: int = 1
		for i: int in nerves.size():
			if (
				mags[i] > max_mags
				and (not alive[i] or down[i] or nerves[i].temper == Nerve.Temper.SHIRKER)
			):
				max_mags = mags[i]
				donor = i
		if donor < 0:
			return
		for i: int in nerves.size():
			if alive[i] and not down[i] and mags[i] == 0:
				mags[i] += 1
				mags[donor] -= 1
				return


static func run_regime(regime: Regime, runs: int = 40, seed_value: int = 1) -> Result:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var total_rounds: float = 0.0
	var total_casualties: float = 0.0
	var total_wounded: float = 0.0
	var total_killed: float = 0.0
	var total_pinned_time: float = 0.0
	var total_active_time: float = 0.0
	var total_quiet_time: float = 0.0
	var total_sim_time: float = 0.0
	var break_pcts: Array[float] = []

	for r: int in runs:
		var a: _SimUnit = _make_unit(rng, EXPOSURE_A[regime])
		var b: _SimUnit = _make_unit(rng, EXPOSURE_B[regime])
		var t: float = 0.0
		var broken_recorded: bool = false
		while t < MAX_SECONDS:
			t += DT
			var shots_this_tick: int = 0
			var odds: float = DistantRifleFit.probability(REGIME_RANGE[regime])
			var a_fire: int = _step_side(a, b, odds, rng, DT)
			var b_fire: int = _step_side(b, a, odds, rng, DT)
			shots_this_tick = a_fire + b_fire
			total_rounds += shots_this_tick
			if shots_this_tick == 0:
				total_quiet_time += DT
			total_sim_time += DT
			total_pinned_time += float(a.pinned_count() + b.pinned_count()) * DT
			total_active_time += float(a.fit_count() + b.fit_count()) * DT
			var a_fit: int = a.fit_count()
			var b_fit: int = b.fit_count()
			if not broken_recorded:
				if a_fit > 0 and a.broken_count() >= maxi(int(ceil(a_fit * 0.6)), 1):
					break_pcts.append(float(a.casualty_count()) / float(SQUAD_SIZE))
					broken_recorded = true
				elif b_fit > 0 and b.broken_count() >= maxi(int(ceil(b_fit * 0.6)), 1):
					break_pcts.append(float(b.casualty_count()) / float(SQUAD_SIZE))
					broken_recorded = true
			if a_fit == 0 or b_fit == 0 or broken_recorded:
				break
		for u: _SimUnit in [a, b]:
			for i: int in SQUAD_SIZE:
				if not u.alive[i]:
					total_killed += 1.0
					total_casualties += 1.0
				elif u.down[i]:
					total_wounded += 1.0
					total_casualties += 1.0

	var res: Result = Result.new()
	res.regime = regime
	res.runs = runs
	res.rounds_per_casualty = total_rounds / maxf(total_casualties, 1.0)
	res.pinned_fraction = total_pinned_time / maxf(total_active_time, 1.0)
	res.quiet_fraction = total_quiet_time / maxf(total_sim_time, 1.0)
	res.wounded_to_killed = total_wounded / maxf(total_killed, 1.0)
	var sum_break: float = 0.0
	for p: float in break_pcts:
		sum_break += p
	res.break_casualty_pct = (
		sum_break / float(break_pcts.size()) if not break_pcts.is_empty() else 0.35
	)
	res.fitted_p0 = clampf(1.0 - res.pinned_fraction * 0.55, 0.35, 0.90)
	res.fitted_beta = clampf(0.8 + res.pinned_fraction * 2.2, 0.8, 3.2)
	return res


static func run_all(runs_per_regime: int = 30, seed_value: int = 1) -> Array[Result]:
	var results: Array[Result] = []
	for regime: int in Regime.size():
		results.append(run_regime(regime as Regime, runs_per_regime, seed_value + regime * 100))
	return results


static func _make_unit(rng: RandomNumberGenerator, exposure: float) -> _SimUnit:
	var u: _SimUnit = _SimUnit.new()
	u.exposure = exposure
	for i: int in SQUAD_SIZE:
		var n: Nerve = Nerve.new()
		n.temper = Nerve.draw_temper(rng.randf())
		u.nerves.append(n)
		u.alive.append(true)
		u.down.append(false)
		u.mags.append(START_MAGS)
		u.health.append(100.0)
	return u


static func _step_side(
	attacker: _SimUnit,
	defender: _SimUnit,
	base_hit_prob: float,
	rng: RandomNumberGenerator,
	delta: float
) -> int:
	var shots: int = 0
	var active_fighters: int = 0
	for i: int in attacker.nerves.size():
		var is_fighter: bool = (
			attacker.alive[i]
			and not attacker.down[i]
			and attacker.nerves[i].temper == Nerve.Temper.FIGHTER
			and not attacker.nerves[i].is_pinned()
		)
		if is_fighter:
			active_fighters += 1
	var heart_lift: float = 0.25 if active_fighters > 0 else 0.0
	var def_fit: int = defender.fit_count()
	if def_fit == 0:
		return 0
	for i: int in attacker.nerves.size():
		if not attacker.alive[i] or attacker.down[i]:
			continue
		var n: Nerve = attacker.nerves[i]
		n.tick(delta)
		n.heart = heart_lift if n.temper == Nerve.Temper.FOLLOWER else 0.0
		if n.breaks(rng, delta):
			continue
		if n.broken or n.is_pinned():
			continue
		if attacker.mags[i] <= 0:
			attacker.share_ammo()
			if attacker.mags[i] <= 0:
				continue
		# Target-certainty ammo gate: stop mag-dumping into empty cover.
		var certainty: float = defender.exposure * (1.0 - n.suppression() * 0.6)
		if certainty < CERTAINTY_GATE or rng.randf() >= n.eagerness():
			continue
		var fired: int = 1 if rng.randf() < 0.7 else 2
		shots += fired
		if rng.randf() < float(fired) / float(MAG_ROUNDS):
			attacker.mags[i] = maxi(attacker.mags[i] - 1, 0)
		var target_idx: int = _pick_target(defender, rng)
		if target_idx < 0:
			break
		var tn: Nerve = defender.nerves[target_idx]
		tn.near_miss(rng.randf_range(0.4, 2.2), Nerve.ROUND_ENERGY)
		# The measured odds already include cover. Exposure still gates whether a target is seen.
		var p_hit: float = 1.0 - pow(1.0 - base_hit_prob, float(fired))
		if rng.randf() < p_hit:
			defender.health[target_idx] -= 38.0
			if defender.health[target_idx] < Soldier.DOWN_BELOW:
				if rng.randf() < 0.35:
					defender.alive[target_idx] = false
				else:
					defender.down[target_idx] = true
			if not defender.alive[target_idx] or defender.down[target_idx]:
				for j: int in defender.nerves.size():
					if j != target_idx and defender.alive[j] and not defender.down[j]:
						defender.nerves[j].casualty(1.0 / float(SQUAD_SIZE))
	return shots


static func _pick_target(unit: _SimUnit, rng: RandomNumberGenerator) -> int:
	var candidates: Array[int] = []
	for i: int in unit.nerves.size():
		if unit.alive[i] and not unit.down[i]:
			candidates.append(i)
	if candidates.is_empty():
		return -1
	return candidates[rng.randi_range(0, candidates.size() - 1)]
