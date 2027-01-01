extends SceneTree
## godot --headless --path . -s res://tools/tournament.gd -- [wars] [days]


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var wars: int = maxi(args[0].to_int(), 1) if args.size() > 0 else 3
	var days: int = maxi(args[1].to_int(), 1) if args.size() > 1 else 14
	var net: SupplyNet = SupplyNet.build(Continent.open())
	for mode: int in Tournament.Mode.size():
		var result: Tournament.Summary = Tournament.run(
			mode as Tournament.Mode, wars, 17, days, net
		)
		print(
			(
				JSON
				. stringify(
					{
						"mode": Tournament.Mode.keys()[mode],
						"wars": wars,
						"days": days,
						"wins": result.wins,
						"win_rate_ceiling": float(result.wins.values().max()) / float(wars),
						"draws": result.draws,
						"ever_held_share": result.base_utilization,
						"starved_capture_share":
						result.starved_capture_share if result.contested_captures > 0 else null,
						"post_day_5_lead_change_share": result.lead_change_share,
						"scorched_bases": result.scorched_bases,
						"contested_captures": result.contested_captures,
						"combat_hours": result.combat_hours,
						"average_casualties": result.avg_casualties,
					}
				)
			)
		)
	quit()
