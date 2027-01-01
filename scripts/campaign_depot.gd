class_name CampaignDepot
extends Skirmish
## Full-detail presentation of the active depot encounter.

var _campaign_live: bool = false


func focus_campaign(on: bool) -> void:
	if _campaign_live == on:
		return
	_campaign_live = on
	set_physics_process(on)
	if on:
		_form_squads()
	else:
		for bot: Bot in bots:
			var body: Soldier = bot.soldier
			remember_bot(bot)
			cover.release(body.soldier_id())
			remove_child(body)
			body.queue_free()
		bots.clear()


func remember_bot(bot: Bot) -> void:
	var entry: Ledger.Entry = bot.soldier.record
	entry.position = bot.soldier.position
	entry.facing = bot.soldier.rotation.y
	entry.has_pose = true
	entry.tactics = {
		"state": bot.state,
		"_path": bot._path,
		"_step": bot._step,
		"_timer": bot._timer,
		"_think": bot._think,
		"_reaction": bot._reaction,
		"_burst_left": bot._burst_left,
		"_pause": bot._pause,
		"_last_seen": bot._last_seen,
		"_age": bot._age,
		"_crouch": bot._crouch,
		"_stride": bot._stride,
		"_fired": bot._fired,
		"_peeks": bot._peeks,
	}
