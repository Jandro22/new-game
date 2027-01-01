extends GdUnitTestSuite


class TestSite:
	extends RefCounted
	var blocked: bool = false

	func clear_line(_from: Vector3, _to: Vector3) -> bool:
		return not blocked


func test_fragments_hit_both_sides_but_not_through_walls() -> void:
	var site: TestSite = TestSite.new()
	var encounter: DistantEncounter = DistantEncounter.new()
	var roster: Array[Ledger.Entry] = [Ledger.Entry.new(), Ledger.Entry.new()]
	roster[0].position = Vector3(1, 0, 0)
	roster[1].position = Vector3(-1, 0, 0)
	var hits: PackedInt32Array = [0, 0]
	encounter._fragments(site.clear_line, roster, Vector3.ZERO, 4.0, hits)
	assert_int(hits[0]).is_greater(0)
	assert_int(hits[1]).is_greater(0)
	site.blocked = true
	hits = [0, 0]
	encounter._fragments(site.clear_line, roster, Vector3.ZERO, 4.0, hits)
	assert_int(hits[0]).is_equal(0)
	assert_int(hits[1]).is_equal(0)
	assert_float(roster[0].nerve.suppression()).is_greater(0.0)


func test_mortar_uses_active_roster_random_stream() -> void:
	var site: TestSite = TestSite.new()
	var encounter: DistantEncounter = DistantEncounter.new()
	encounter._time = DistantEncounter.MORTAR_PERIOD
	var roster: Array[Ledger.Entry] = []
	var sides: PackedInt32Array = []
	var hits: PackedInt32Array = []
	for index: int in 6:
		var entry: Ledger.Entry = Ledger.Entry.new()
		entry.bot_rng = RandomNumberGenerator.new()
		entry.bot_rng.seed = index + 1
		roster.append(entry)
		sides.append(0 if index < 5 else 1)
		hits.append(0)
	encounter._mortars(site.clear_line, roster, sides, hits)
	assert_float(roster[5].nerve.suppression()).is_greater(0.0)


func test_broken_side_withdraws_without_annihilation() -> void:
	var encounter: DistantEncounter = DistantEncounter.new()
	var ledger: Ledger = Ledger.create(2)
	for entry: Ledger.Entry in ledger.entries:
		entry.nerve.broken = true
	for tick: int in int(Skirmish.WITHDRAWN_TIME / DistantEncounter.STEP) - 1:
		assert_bool(encounter._side_beaten(0, ledger)).is_false()
	ledger.entries[0].nerve.broken = false
	assert_bool(encounter._side_beaten(0, ledger)).is_false()
	ledger.entries[0].nerve.broken = true
	var beaten: bool = false
	for tick: int in ceili(Skirmish.WITHDRAWN_TIME / DistantEncounter.STEP) + 1:
		beaten = encounter._side_beaten(0, ledger)
	assert_bool(beaten).is_true()
	assert_int(ledger.fit_count()).is_equal(2)
