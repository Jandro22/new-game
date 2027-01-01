class_name CampaignDepot
extends Skirmish
## Full-detail presentation of the active depot encounter.

var _campaign_live: bool = false
var _guards: Array[Soldier] = []
var _guard_owner: int = -1


func focus_campaign(on: bool) -> void:
	if _campaign_live == on:
		return
	_campaign_live = on
	set_physics_process(on)
	world_queries.invalidate()
	if on:
		projectiles.active_battle = self
	elif projectiles.active_battle == self:
		projectiles.active_battle = null
	if on:
		_form_squads()
	else:
		fire_support.clear()
		_facts_label.get_parent().get_parent().get_parent().hide()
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
	entry.pose_site = battle.node
	entry.tactics = {
		"state": bot.state,
		"reserve_until": bot.reserve_until,
		"grenades": bot.grenades,
		"_grenade_after": bot._grenade_after,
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


func encounter_state() -> Dictionary:
	return {
		"rng": rng,
		"orders": orders,
		"elapsed": elapsed_time,
		"owners": objective_owner.duplicate(),
		"progress": objective_progress.duplicate(),
		"withdrawn": _withdrawn.duplicate(),
		"stall": assault.snapshot(),
		"support": fire_support.snapshot(),
		"claims": cover._claims.duplicate(),
	}


func restore_encounter(state: Dictionary) -> void:
	if state.is_empty():
		elapsed_time = 0.0
		_withdrawn = [0.0, 0.0]
		assault.reset()
		cover._claims.clear()
		objective_owner.fill(defender_team)
		objective_progress.fill(0.0)
	else:
		rng = state["rng"]
		elapsed_time = state["elapsed"]
		objective_owner.assign(state["owners"])
		objective_progress.assign(state["progress"])
		_withdrawn.assign(state["withdrawn"])
		assault.restore(state.get("stall", []))
		cover._claims.assign(state["claims"])
	for i: int in objective_owner.size():
		_update_objective_marker(i)


func clear_shells() -> void:
	for shell: Dictionary in _incoming_shells:
		var mesh: Node = shell.get("mesh")
		if is_instance_valid(mesh):
			mesh.queue_free()
	_incoming_shells.clear()


func show_garrison(base: War.Base, nearby: bool) -> void:
	if not nearby or base.ledger == null or base.faction < 0:
		clear_garrison()
		return
	if _guard_owner == base.faction:
		return
	clear_garrison()
	_guard_owner = base.faction
	var fit: Array[Ledger.Entry] = []
	for entry: Ledger.Entry in base.ledger.entries:
		if entry.is_fit():
			fit.append(entry)
			if fit.size() == 6:
				break
	for i: int in fit.size():
		var guard: Soldier = Soldier.new()
		guard.record = fit[i]
		guard.tint = Theatre.COLORS[base.faction]
		guard.armed = true
		guard.can_go_down = true
		guard.position = spawn_of(RED) + Vector3((i % 3 - 1) * 2.0, 0, floorf(i / 3.0) * 2.0)
		add_child(guard)
		_guards.append(guard)


func clear_garrison() -> void:
	for guard: Soldier in _guards:
		remove_child(guard)
		guard.queue_free()
	_guards.clear()
	_guard_owner = -1


func _spawn_reserves(blue_ids: Array[int], red_ids: Array[int]) -> void:
	var left: Dictionary = {BLUE: _att_wave_queue, RED: _def_wave_queue}
	for team: int in [BLUE, RED]:
		var waiting: Array = left[team]
		for index: int in mini(waiting.size(), 8):
			var record: Ledger.Entry = waiting[index]
			_spawn(team, 2 + index)
			var bot: Bot = bots[-1]
			bot.soldier.position.z += 8.0 if team == BLUE else -8.0
			_apply_entry(bot, record)
			(blue_ids if team == BLUE else red_ids).append(bot.soldier.soldier_id())
			bot.reserve_until = float(
				record.tactics.get("reserve_until", elapsed_time + 12.0 + index * 1.5)
			)
		# The group starts physically on the field. Losses never summon another soldier.
		waiting.clear()
