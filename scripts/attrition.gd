class_name Attrition
extends RefCounted
## Stage 5: Macro hourly attrition equation fitted from Stage 4 calibration.
## Uses:
##   1. Terrain Frontage Cap: N_eff = min(N, N_frontage)
##   2. Suppression Feedback Loop: N_firing = (N_eff * p0) / (1 + beta * I_in)
##   3. Macro Break & Ammo Exhaustion ticking persistent Ledger objects directly.

const BASE_FIRE_RATE_MAGS_PER_HR: float = 0.6


class Config:
	extends RefCounted
	var frontage_a: int = 10
	var frontage_b: int = 10
	var exposure_a: float = 0.42
	var exposure_b: float = 0.36
	var p0: float = 0.65
	var beta: float = 1.4
	var break_loss_a: float = 0.30
	var break_loss_b: float = 0.30
	var fire_discipline_a: float = 1.0
	var fire_discipline_b: float = 1.0
	var engagement_range_a: float = 1.0
	var engagement_range_b: float = 1.0
	var rounds_per_casualty: float = 120.0
	var wounded_share: float = 0.65


class StepResult:
	extends RefCounted
	var casualties_a: int = 0
	var casualties_b: int = 0
	var mags_spent_a: int = 0
	var mags_spent_b: int = 0
	var broken_a: bool = false
	var broken_b: bool = false


## Computes effective firing soldiers under frontage cap and suppression feedback.
static func effective_firing(
	fit_count: int, frontage_cap: int, p0: float, beta: float, incoming_density: float
) -> float:
	var n_eff: float = float(mini(fit_count, frontage_cap))
	return (n_eff * p0) / (1.0 + beta * maxf(incoming_density, 0.0))


## Advances one macro hour of combat between two persistent ledgers.
static func step_hour(a: Ledger, b: Ledger, cfg: Config, rng: RandomNumberGenerator) -> StepResult:
	var res: StepResult = StepResult.new()
	var fit_a: int = a.fit_count()
	var fit_b: int = b.fit_count()
	if fit_a == 0 or fit_b == 0:
		return res

	var raw_a: float = float(mini(fit_a, cfg.frontage_a)) / float(maxi(cfg.frontage_b, 1))
	var raw_b: float = float(mini(fit_b, cfg.frontage_b)) / float(maxi(cfg.frontage_a, 1))
	var firing_a: float = effective_firing(
		fit_a, cfg.frontage_a, cfg.p0, cfg.beta, raw_b * cfg.fire_discipline_b
	)
	var firing_b: float = effective_firing(
		fit_b, cfg.frontage_b, cfg.p0, cfg.beta, raw_a * cfg.fire_discipline_a
	)

	# Cap expenditure by available magazines.
	var want_mags_a: int = int(ceil(firing_a * BASE_FIRE_RATE_MAGS_PER_HR * cfg.fire_discipline_a))
	var want_mags_b: int = int(ceil(firing_b * BASE_FIRE_RATE_MAGS_PER_HR * cfg.fire_discipline_b))
	res.mags_spent_a = a.expend_mags(want_mags_a)
	res.mags_spent_b = b.expend_mags(want_mags_b)

	var rounds_a: float = float(res.mags_spent_a * 30)
	var rounds_b: float = float(res.mags_spent_b * 30)
	var expected_losses_b: float = (
		(rounds_a / maxf(cfg.rounds_per_casualty, 1.0))
		* cfg.exposure_b
		/ maxf(cfg.engagement_range_a, 0.1)
	)
	var expected_losses_a: float = (
		(rounds_b / maxf(cfg.rounds_per_casualty, 1.0))
		* cfg.exposure_a
		/ maxf(cfg.engagement_range_b, 0.1)
	)

	res.casualties_b = _apply_losses(b, expected_losses_b, cfg.wounded_share, rng)
	res.casualties_a = _apply_losses(a, expected_losses_a, cfg.wounded_share, rng)

	res.broken_a = (
		a.mean_morale() <= (0.25 - cfg.break_loss_a * 0.5)
		or a.total_mags() == 0
		or a.fit_count() == 0
	)
	res.broken_b = (
		b.mean_morale() <= (0.25 - cfg.break_loss_b * 0.5)
		or b.total_mags() == 0
		or b.fit_count() == 0
	)
	return res


static func _apply_losses(
	ledger: Ledger, expected: float, wounded_share: float, rng: RandomNumberGenerator
) -> int:
	var count: int = int(floor(expected))
	if rng.randf() < (expected - float(count)):
		count += 1
	var inflicted: int = 0
	for i: int in count:
		var victim: Ledger.Entry = ledger.pick_fit_weighted(rng)
		if victim == null:
			break
		var lethal: bool = rng.randf() >= wounded_share
		ledger.inflict_casualty(victim, lethal)
		inflicted += 1
	return inflicted
