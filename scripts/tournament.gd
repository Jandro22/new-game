class_name Tournament
extends RefCounted
## Three-way continental War runs. A winner holds the most bases at the time limit.

enum Mode { BASELINE_S7, FOG_OF_WAR_S8, MAP_MUTATION_S9 }


class Summary:
	extends RefCounted
	var mode: Mode
	var matches_per_pair: int = 0  # Retained for callers; this is now the number of wars.
	var matches: int = 0
	var wins: Dictionary[int, int] = {}
	var draws: int = 0
	var avg_hours: float = 0.0
	var avg_casualties: float = 0.0
	var base_utilization: float = 0.0
	var starved_capture_share: float = 0.0
	var lead_change_share: float = 0.0
	var scorched_bases: int = 0
	var contested_captures: int = 0
	var combat_hours: int = 0


static func run(
	mode: Mode, matches: int = 12, seed_value: int = 1, days: int = 14, net: SupplyNet = null
) -> Summary:
	var summary: Summary = Summary.new()
	summary.mode = mode
	summary.matches_per_pair = matches
	summary.matches = matches
	summary.wins = {Faction.Id.BLUE: 0, Faction.Id.RED: 0, Faction.Id.BLACK: 0}
	if net == null:
		net = SupplyNet.build(Continent.open())
	var used_total: float = 0.0
	var contested: int = 0
	var starved: int = 0
	var lead_changes: int = 0
	var casualties: int = 0
	for match_index: int in matches:
		var war: War = War.start(net, seed_value + match_index)
		war.attacks_enabled = true
		war.use_intel = mode != Mode.BASELINE_S7
		var audit: Dictionary = {"contested": 0, "starved": 0, "scorched": 0}
		war.before_capture = func(current: War, node: int, faction: int) -> void:
			_record_capture(audit, mode, current, node, faction)
		var visited: Dictionary[int, bool] = {}
		var previous: int = -1
		var changed: bool = false
		for day: int in range(1, maxi(days, 1) + 1):
			war.advance(day * War.DAY)
			for capture: Array in war.captures:
				if capture[1] >= Theatre.FACTIONS:
					visited[capture[1]] = true
			if day >= 5:
				var leader: int = _leader(war)
				if previous >= 0 and leader >= 0 and leader != previous:
					changed = true
				if leader >= 0:
					previous = leader
		var winner: int = _leader(war)
		if winner < 0:
			summary.draws += 1
		else:
			summary.wins[winner] += 1
		used_total += float(visited.size()) / float(maxi(net.nodes.size() - Theatre.FACTIONS, 1))
		contested += audit["contested"]
		summary.contested_captures += audit["contested"]
		summary.combat_hours += war.battles
		starved += audit["starved"]
		summary.scorched_bases += audit["scorched"]
		lead_changes += int(changed)
		for entry: Ledger.Entry in war.soldiers.values():
			if (
				entry.health_state
				in [Ledger.HealthState.DOWN, Ledger.HealthState.DEAD, Ledger.HealthState.CAPTURED]
			):
				casualties += 1
	var divisor: float = float(maxi(matches, 1))
	summary.avg_hours = float(maxi(days, 1)) * 24.0
	summary.avg_casualties = float(casualties) / divisor
	summary.base_utilization = used_total / divisor
	summary.starved_capture_share = float(starved) / float(contested) if contested > 0 else 0.0
	summary.lead_change_share = float(lead_changes) / divisor
	return summary


static func _record_capture(
	audit: Dictionary, mode: Mode, war: War, node: int, faction: int
) -> void:
	var base: War.Base = war.bases[node]
	if base.faction < 0 or base.faction == faction:
		return
	audit["contested"] += 1
	if base.stock[War.Good.SUPPLIES] <= 0.05:
		audit["starved"] += 1
	if mode == Mode.MAP_MUTATION_S9 and base.faction == Faction.Id.BLACK:
		war.mutations.scorch_base(node, base.faction, war.now)
		audit["scorched"] += 1


static func _leader(war: War) -> int:
	var counts: PackedInt32Array = [0, 0, 0]
	for node: int in range(Theatre.FACTIONS, war.bases.size()):
		var faction: int = war.bases[node].faction
		if faction >= 0 and faction < counts.size():
			counts[faction] += 1
	var best: int = maxi(counts[0], maxi(counts[1], counts[2]))
	var winner: int = -1
	for faction: int in counts.size():
		if counts[faction] == best:
			if winner >= 0:
				return -1
			winner = faction
	return winner
