extends SceneTree
## Runs two weeks of supply on a continent and reports whether the three factions are on even terms.
## godot --headless --path . -s res://tools/audit_war.gd [-- seed]

const DAYS: int = 14


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var seed_value: int = args[0].to_int() if not args.is_empty() else Continent.SEED
	var net: SupplyNet = SupplyNet.build(Continent.open(seed_value))
	var war: War = War.start(net)
	war.advance(DAYS * War.DAY)
	var audit: WarAudit = WarAudit.of(net)
	var names: Array[String] = []
	for node: int in audit.centre:
		names.append(net.name_of(node))
	print("middle of the map: ", ", ".join(names))
	for faction: int in Theatre.FACTIONS:
		_report(war, audit, faction)
	quit()


func _report(war: War, audit: WarAudit, faction: int) -> void:
	print("\n", war.net.name_of(faction))
	var taken: Array = war.captures.filter(func(row: Array) -> bool: return row[2] == faction)
	var times: Array[String] = []
	for row: Array in taken.slice(0, 3):
		times.append("%s at %s" % [war.net.name_of(row[1]), Journey.clock(row[0])])
	print("  first bases: ", ", ".join(times))
	var starved: float = 0.0
	for base: War.Base in war.bases:
		if base.faction == faction:
			starved += base.starved / War.HOUR
	print(
		"  %d bases after %d days, %.0f base-hours short of supply" % [taken.size(), DAYS, starved]
	)
	var carried: PackedFloat64Array = war.delivered[faction]
	print("  tonnes by truck %.0f, barge %.0f, ship %.0f, plane %.0f" % Array(carried))
	print(
		(
			"  fuel burnt %.0f t, vehicles lost %d, longest wait for a bay %s"
			% [war.burnt[faction], war.lost[faction], Journey.clock(war.longest_wait[faction])]
		)
	)
	print("  can sustain %.0f t/h to the middle" % audit.sustained(faction))
	print("  80%% cut by: %s" % ", ".join(audit.cuts(faction)))
	var worth: Dictionary[int, float] = audit.airfield_worth(faction)
	var lines: Array[String] = []
	for node: int in worth:
		lines.append("%d x%.2f" % [node, worth[node]])
	print("  delivery time without each airfield: ", ", ".join(lines))
