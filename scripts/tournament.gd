class_name Tournament
extends RefCounted
## Stage 7: Recurring automated tournament harness.
## Run identically after Stage 7 (perfect info), Stage 8 (fog of war), and Stage 9 (map mutations)
## to measure how each layer shifts Red/Blue/Black win rates, duration, and casualties.

enum Mode { BASELINE_S7, FOG_OF_WAR_S8, MAP_MUTATION_S9 }


class Summary:
	extends RefCounted
	var mode: Mode
	var matches_per_pair: int = 0
	var wins: Dictionary[int, int] = {}
	var draws: int = 0
	var avg_hours: float = 0.0
	var avg_casualties: float = 0.0


static func run(mode: Mode, matches_per_pair: int = 12, seed_value: int = 1) -> Summary:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var cal: Calibration.Result = Calibration.run_regime(
		Calibration.Regime.DUG_IN_DEFENSE, 16, seed_value
	)
	var summary: Summary = Summary.new()
	summary.mode = mode
	summary.matches_per_pair = matches_per_pair
	summary.wins = {Faction.Id.BLUE: 0, Faction.Id.RED: 0, Faction.Id.BLACK: 0}

	var pairs: Array[Array] = [
		[Faction.Id.BLUE, Faction.Id.RED],
		[Faction.Id.BLUE, Faction.Id.BLACK],
		[Faction.Id.RED, Faction.Id.BLACK],
	]
	var total_hours: float = 0.0
	var total_casualties: float = 0.0
	var total_matches: int = 0

	for pair: Array in pairs:
		for m: int in matches_per_pair:
			var swap: bool = (m % 2) == 1
			var fa: Faction.Profile = Faction.profile(pair[1] if swap else pair[0])
			var fb: Faction.Profile = Faction.profile(pair[0] if swap else pair[1])
			var a: Ledger = Ledger.create(24, seed_value + total_matches * 7, 7)
			var b: Ledger = Ledger.create(24, seed_value + total_matches * 13 + 3, 7)
			var frontage_a: int = 12
			var frontage_b: int = 10
			var exposure_a: float = 0.42
			var exposure_b: float = 0.36
			if mode == Mode.FOG_OF_WAR_S8:
				# Better recon gives an ambush/surprise exposure edge on opening contact.
				exposure_b *= clampf(fa.recon_skill / fb.recon_skill, 0.85, 1.2)
				exposure_a *= clampf(fb.recon_skill / fa.recon_skill, 0.85, 1.2)
			elif mode == Mode.MAP_MUTATION_S9:
				# Demolitions and pack trails tighten frontage for the opposing force.
				frontage_a = maxi(int(round(float(frontage_a) / fb.demolition_skill)), 6)
				frontage_b = maxi(int(round(float(frontage_b) / fa.demolition_skill)), 6)

			var hours: int = 0
			var winner: int = -1
			var cfg: Attrition.Config = Attrition.Config.new()
			cfg.frontage_a = frontage_a
			cfg.frontage_b = frontage_b
			cfg.exposure_a = exposure_a
			cfg.exposure_b = exposure_b
			cfg.p0 = cal.fitted_p0
			cfg.beta = cal.fitted_beta
			cfg.break_loss_a = fa.break_loss_pct
			cfg.break_loss_b = fb.break_loss_pct
			cfg.fire_discipline_a = fa.fire_discipline
			cfg.fire_discipline_b = fb.fire_discipline
			cfg.rounds_per_casualty = maxf(cal.rounds_per_casualty, 40.0)
			while hours < 72:
				hours += 1
				var step: Attrition.StepResult = Attrition.step_hour(a, b, cfg, rng)
				if step.broken_a and not step.broken_b:
					winner = fb.id
					break
				if step.broken_b and not step.broken_a:
					winner = fa.id
					break
				if step.broken_a and step.broken_b:
					if a.fit_count() > b.fit_count():
						winner = fa.id
					elif b.fit_count() > a.fit_count():
						winner = fb.id
					break
			if winner >= 0:
				summary.wins[winner] = summary.wins.get(winner, 0) + 1
			else:
				summary.draws += 1
			total_hours += float(hours)
			total_casualties += float((24 - a.fit_count()) + (24 - b.fit_count()))
			total_matches += 1

	summary.avg_hours = total_hours / float(maxi(total_matches, 1))
	summary.avg_casualties = total_casualties / float(maxi(total_matches, 1))
	return summary
