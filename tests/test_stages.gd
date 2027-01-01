extends GdUnitTestSuite
## End-to-end verification for Stages 3 through 9.


func test_stage3_ordnance_physics() -> void:
	var v_mortar: float = Ordnance.gurney_velocity(Ordnance.Kind.MORTAR_81)
	var v_howitzer: float = Ordnance.gurney_velocity(Ordnance.Kind.HOWITZER_105)
	assert_float(v_mortar).is_greater(1000.0)
	assert_float(v_howitzer).is_greater(800.0)
	# Exponential drag reduces energy with distance.
	var e_close: float = Ordnance.fragment_energy(Ordnance.Kind.MORTAR_81, 2.0)
	var e_far: float = Ordnance.fragment_energy(Ordnance.Kind.MORTAR_81, 60.0)
	assert_float(e_far).is_less(e_close * 0.25)
	# Subsonic mortar gives acoustic warning; supersonic howitzer does not.
	assert_float(Ordnance.warning_seconds(Ordnance.Kind.MORTAR_81, 1500.0)).is_greater(1.0)
	assert_float(Ordnance.warning_seconds(Ordnance.Kind.HOWITZER_105, 1500.0)).is_equal(0.0)
	# Posture matters: standing > prone > trench.
	var hit_stand: Dictionary = Ordnance.evaluate_hit(
		Ordnance.Kind.MORTAR_81,
		Vector3.ZERO,
		Vector3(6.0, 0.0, 0.0),
		Ordnance.Posture.STANDING,
		true
	)
	var hit_prone: Dictionary = Ordnance.evaluate_hit(
		Ordnance.Kind.MORTAR_81, Vector3.ZERO, Vector3(6.0, 0.0, 0.0), Ordnance.Posture.PRONE, true
	)
	var hit_trench: Dictionary = Ordnance.evaluate_hit(
		Ordnance.Kind.MORTAR_81, Vector3.ZERO, Vector3(6.0, 0.0, 0.0), Ordnance.Posture.TRENCH, true
	)
	assert_float(hit_stand["hits"]).is_greater(hit_prone["hits"])
	assert_float(hit_prone["hits"]).is_greater(hit_trench["hits"])


func test_stage4_calibration_regimes() -> void:
	var results: Array[Calibration.Result] = Calibration.run_all(12, 42)
	assert_int(results.size()).is_equal(3)
	for res: Calibration.Result in results:
		assert_float(res.rounds_per_casualty).is_greater(0.0)
		assert_float(res.fitted_p0).is_between(0.35, 0.90)
		assert_float(res.fitted_beta).is_between(0.8, 3.2)


func test_stage5_ledger_and_attrition() -> void:
	var a: Ledger = Ledger.create(20, 7, 7)
	var b: Ledger = Ledger.create(20, 11, 7)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 99
	var mags_before: int = a.total_mags()
	var cfg: Attrition.Config = Attrition.Config.new()
	cfg.frontage_a = 10
	cfg.frontage_b = 8
	cfg.exposure_a = 0.45
	cfg.exposure_b = 0.25
	var step: Attrition.StepResult = Attrition.step_hour(a, b, cfg, rng)
	assert_int(step.mags_spent_a).is_greater(0)
	assert_int(a.total_mags()).is_equal(mags_before - step.mags_spent_a)
	# Suppression feedback reduces firing count as incoming density rises.
	var low_sup: float = Attrition.effective_firing(20, 10, 0.65, 1.4, 0.0)
	var high_sup: float = Attrition.effective_firing(20, 10, 0.65, 1.4, 2.0)
	assert_float(high_sup).is_less(low_sup)


func test_stage6_factions_separate_food_and_ammo() -> void:
	var blue: Faction.Profile = Faction.profile(Faction.Id.BLUE)
	var black: Faction.Profile = Faction.profile(Faction.Id.BLACK)
	assert_float(black.upkeep_burn).is_less(blue.upkeep_burn)
	assert_float(black.break_loss_pct).is_greater(blue.break_loss_pct)
	assert_float(black.fire_discipline).is_less(blue.fire_discipline)


func test_stage8_intel_decay() -> void:
	var intel: Intel = Intel.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5
	intel.observe(3, Faction.Id.RED, 200, 0.0, 1.2, rng)
	assert_bool(intel.knows(3, 3600.0)).is_true()
	assert_bool(intel.knows(3, 3600.0 * 100.0)).is_false()


func test_stage9_map_mutations() -> void:
	var m: MapMutation = MapMutation.new()
	m.demolish_edge(1, 2, Faction.Id.BLACK, 10.0)
	assert_bool(m.is_edge_closed(1, 2)).is_true()
	assert_float(m.edge_capacity(1, 2)).is_equal(0.0)
	m.add_pack_trail(1, 2, Faction.Id.BLACK, 20.0, 0.25)
	assert_float(m.edge_capacity(1, 2)).is_equal(0.25)
	m.scorch_base(4, Faction.Id.BLACK, 30.0, 0.2)
	assert_float(m.scorched_multiplier(4)).is_equal(0.2)
	m.open_beachhead(5, Faction.Id.RED, 40.0)
	assert_bool(m.has_beachhead(5)).is_true()


func test_stage7_tournament_reruns() -> void:
	var net: SupplyNet = SupplyNet.build(Continent.open())
	for mode: int in [
		Tournament.Mode.BASELINE_S7, Tournament.Mode.FOG_OF_WAR_S8, Tournament.Mode.MAP_MUTATION_S9
	]:
		var s: Tournament.Summary = Tournament.run(mode as Tournament.Mode, 1, 17, 2, net)
		var total_outcomes: int = (
			s.wins[Faction.Id.BLUE] + s.wins[Faction.Id.RED] + s.wins[Faction.Id.BLACK] + s.draws
		)
		assert_int(total_outcomes).is_equal(1)
		assert_float(s.avg_hours).is_greater(0.0)


func test_tournament_applies_scorching_before_capture() -> void:
	var war: War = War.start(SupplyNet.build(Continent.open()))
	var node: int = 3
	war.bases[node].faction = Faction.Id.BLACK
	war.bases[node].stock[War.Good.SUPPLIES] = 100.0
	var audit: Dictionary = {"contested": 0, "starved": 0, "scorched": 0}
	war.before_capture = func(current: War, target: int, faction: int) -> void:
		Tournament._record_capture(audit, Tournament.Mode.MAP_MUTATION_S9, current, target, faction)
	war.capture(node, Faction.Id.BLUE)
	assert_int(audit["contested"]).is_equal(1)
	assert_int(audit["scorched"]).is_equal(1)
	assert_float(war.bases[node].stock[War.Good.SUPPLIES]).is_equal_approx(12.5, 0.001)
