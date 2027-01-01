class_name Comms
extends RefCounted
## Word of a sighting takes time to travel: longer across a spread team, from indoors and for
## poorly drilled sides. It goes beyond the fire team only while the platoon still has its radio,
## and enemies close by hear the shout.

## Extra seconds for each metre the team is spread, and for shouting out of a building.
const PER_METRE: float = 0.03
const INDOORS: float = 0.8
const RADIO_DELAY: float = 3.0
## Seconds between one soldier's radio reports.
const RADIO_EVERY: float = 2.0
const OVERHEARD: float = 18.0
const NEARBY: float = 40.0


static func report(battle: Skirmish, bot: Bot, enemy_at: Vector3) -> void:
	var id: int = bot.soldier.soldier_id()
	var team: SquadOrders.FireTeam = battle.orders.team_of(id)
	if team == null or battle.elapsed_time < bot.report_after:
		return
	bot.report_after = battle.elapsed_time + RADIO_EVERY * 0.25
	var at: Vector3 = bot.soldier.position
	var spread: float = 0.0
	# Only those close by are looked at, so this stays cheap in a big fight.
	var near: PackedInt32Array = battle._neighbours.slots_at(at, NEARBY, battle.bots.size())
	for slot: int in near:
		var other: Bot = battle.bots[slot]
		if team.member_ids.has(other.soldier.soldier_id()):
			spread = maxf(spread, other.soldier.position.distance_to(at))
	var delay: float = SquadOrders.CONTACT_DELAY + spread * PER_METRE
	if not battle.clear_line(at + Vector3.UP * 1.7, at + Vector3.UP * 8.0):
		delay += INDOORS
	var faction: int = clampi(battle.faction_of(bot.soldier.team), 0, Faction.Id.size() - 1)
	delay /= maxf(Faction.profile(faction as Faction.Id).recon_skill, 0.25)
	battle.orders.report_contact(id, enemy_at, delay)
	if battle.elapsed_time >= bot.radio_after:
		bot.radio_after = battle.elapsed_time + RADIO_EVERY
		battle.orders.relay_contact(team, enemy_at, delay + RADIO_DELAY)
	# The shout gives the shouter away.
	for slot: int in near:
		var body: Soldier = battle.bots[slot].soldier
		if (
			body.team != bot.soldier.team
			and body.is_fit()
			and body.position.distance_to(at) < OVERHEARD
		):
			battle.orders.report_contact(body.soldier_id(), at, SquadOrders.CONTACT_DELAY)
			break
