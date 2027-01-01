class_name SquadOrders
extends RefCounted
## Plain tactical coordinator for fire teams of 4 (no scene nodes).
## Assigns distinct route lanes, loose formation offsets (4.5 m spacing), bounding overwatch
## pairs, defender holds with a reserve, delayed team-only contact sharing, and flanking.

enum Role { ATTACK, DEFEND, RESERVE, FLANK }

const TEAM_SIZE: int = 4
const PLATOON_TEAMS: int = 4
const COMPANY_PLATOONS: int = 3
const SPACING: float = 4.6
const BOUND_INTERVAL: float = 6.0
const CONTACT_DELAY: float = 1.5
const CONTACT_TTL: float = 12.0


class FireTeam:
	extends RefCounted
	var id: int
	var faction: int
	var role: Role = Role.ATTACK
	var objective: String = ""
	var lane_index: int = 0
	var waypoints: Array[Vector3] = []
	var wp_index: int = 0
	var leader_id: int = -1
	var member_ids: Array[int] = []
	var bound_phase: int = 0
	var bound_timer: float = 0.0
	var pinned: bool = false
	## Shared team-only contact queue: [{ pos, ready_at, expires_at }]
	var contacts: Array[Dictionary] = []


var platoons: Array[Dictionary] = []
var companies: Array[Dictionary] = []
var route_offset: Vector3
var teams: Array[FireTeam] = []
var _member_team: Dictionary[int, FireTeam] = {}
var _member_slot: Dictionary[int, int] = {}
var _now: float = 0.0


func restore_progress(previous: SquadOrders) -> void:
	_now = previous._now
	for team: FireTeam in teams:
		var old: FireTeam = previous.team_of(team.member_ids[0])
		if old != null and old.member_ids == team.member_ids:
			team.leader_id = old.leader_id
			team.role = old.role
			team.objective = old.objective
			team.waypoints = old.waypoints.duplicate()
			team.wp_index = old.wp_index
			team.bound_phase = old.bound_phase
			team.bound_timer = old.bound_timer
			team.contacts = old.contacts.duplicate(true)


func set_pinning(bots: Array[Bot]) -> void:
	var counts: Dictionary[int, Vector2i] = {}
	var available: Dictionary[int, bool] = {}
	for bot: Bot in bots:
		if not bot.soldier.is_fit():
			continue
		if not bot.nerve.surrendered and not bot.nerve.broken and not bot.support_post:
			available[bot.soldier.soldier_id()] = true
		var team: FireTeam = team_of(bot.soldier.soldier_id())
		if team != null:
			counts[team.id] = (
				counts.get(team.id, Vector2i.ZERO) + Vector2i(1, int(bot.nerve.is_pinned()))
			)
	for team: FireTeam in teams:
		var count: Vector2i = counts.get(team.id, Vector2i.ZERO)
		team.pinned = count.x > 0 and count.y * 2 >= count.x
		if not available.has(team.leader_id):
			team.leader_id = -1
			for id: int in team.member_ids:
				if available.has(id):
					team.leader_id = id
					break
	for platoon: Dictionary in platoons:
		platoon.leader = -1
		for index: int in platoon.teams:
			if teams[index].leader_id >= 0:
				platoon.leader = teams[index].leader_id
				break
	for company: Dictionary in companies:
		company.leader = -1
		for index: int in company.platoons:
			if platoons[index].leader >= 0:
				company.leader = platoons[index].leader
				break


## Forms fire teams of 4 for `faction`, assigning distinct route lanes from `layout_routes`.
func form_teams(
	faction: int,
	member_ids: Array[int],
	layout_routes: Dictionary[String, Array],
	objectives: Array[Layout.Objective],
	is_defender: bool
) -> void:
	var team_name: String = Layout.TEAMS[faction] if faction < Layout.TEAMS.size() else "blue"
	var lanes_by_obj: Array[Dictionary] = _collect_lanes(layout_routes, team_name, objectives)
	var team_count: int = ceili(float(member_ids.size()) / float(TEAM_SIZE))
	var first: int = teams.size()
	for t: int in team_count:
		var ft: FireTeam = FireTeam.new()
		ft.id = teams.size()
		ft.faction = faction
		ft.lane_index = t
		var start: int = t * TEAM_SIZE
		var stop: int = mini(start + TEAM_SIZE, member_ids.size())
		for i: int in range(start, stop):
			ft.member_ids.append(member_ids[i])
			_member_team[member_ids[i]] = ft
			_member_slot[member_ids[i]] = i - start
		ft.leader_id = ft.member_ids[0]
		if is_defender:
			ft.role = Role.RESERVE if (t == team_count - 1 and team_count > 1) else Role.DEFEND
		else:
			ft.role = Role.ATTACK
		if not lanes_by_obj.is_empty():
			var choice: Dictionary = lanes_by_obj[t % lanes_by_obj.size()]
			ft.objective = String(choice["objective"])
			ft.waypoints.assign(choice["points"])
		elif not objectives.is_empty():
			var obj: Layout.Objective = objectives[t % objectives.size()]
			ft.objective = obj.name.to_lower()
			ft.waypoints = [obj.at]
		teams.append(ft)
	_form_command(first, teams.size(), faction)


func ensure_command() -> void:
	if not platoons.is_empty() or teams.is_empty():
		return
	var first: int = 0
	for stop: int in range(1, teams.size()):
		if teams[stop].faction != teams[first].faction:
			_form_command(first, stop, teams[first].faction)
			first = stop
	_form_command(first, teams.size(), teams[first].faction)


func _form_command(first: int, stop: int, faction: int) -> void:
	var first_platoon: int = platoons.size()
	for start: int in range(first, stop, PLATOON_TEAMS):
		var indices: Array = range(start, mini(start + PLATOON_TEAMS, stop))
		platoons.append({"faction": faction, "teams": indices, "leader": teams[start].leader_id})
	for start: int in range(first_platoon, platoons.size(), COMPANY_PLATOONS):
		var indices: Array = range(start, mini(start + COMPANY_PLATOONS, platoons.size()))
		(
			companies
			. append(
				{
					"faction": faction,
					"platoons": indices,
					"leader": platoons[start].leader,
				}
			)
		)


func team_of(member_id: int) -> FireTeam:
	return _member_team.get(member_id, null)


func slot_of(member_id: int) -> int:
	return _member_slot.get(member_id, 0)


## Advances bounding timers, expires stale contacts, and triggers flanking when a team is pinned.
func tick(delta: float, contested_objective: String = "") -> void:
	_now += delta
	for ft: FireTeam in teams:
		ft.bound_timer += delta
		if ft.bound_timer >= BOUND_INTERVAL:
			ft.bound_timer = 0.0
			ft.bound_phase = 1 - ft.bound_phase
		var kept: Array[Dictionary] = []
		for c: Dictionary in ft.contacts:
			if float(c["expires_at"]) > _now:
				kept.append(c)
		ft.contacts = kept
		if ft.role == Role.RESERVE and contested_objective != "" and _has_command(ft):
			ft.role = Role.ATTACK
			ft.objective = contested_objective
	# Flanking: if an attacking team is pinned on its lane, an unpinned peer shifts role to FLANK.
	for faction: int in 2:
		var pinned_lane: int = -1
		for ft: FireTeam in teams:
			if ft.faction == faction and ft.role == Role.ATTACK and ft.pinned:
				pinned_lane = ft.lane_index
				break
		if pinned_lane < 0:
			continue
		for ft: FireTeam in teams:
			if (
				ft.faction == faction
				and ft.role == Role.ATTACK
				and not ft.pinned
				and ft.lane_index != pinned_lane
			):
				ft.role = Role.FLANK
				break


## Teams move on from ground already taken. On a `push` the attackers all close on the front.
func follow_front(
	front: String, at: Vector3, taken: Array[String], attacker: int, push: bool
) -> void:
	for team: FireTeam in teams:
		if team.objective == front and not push:
			continue
		if team.objective in taken or (push and team.faction == attacker):
			team.objective = front
			team.waypoints = [at]
			team.wp_index = 0


func _has_command(team: FireTeam) -> bool:
	for company: Dictionary in companies:
		if company.faction != team.faction or company.leader < 0:
			continue
		for index: int in company.platoons:
			var platoon: Dictionary = platoons[index]
			if platoon.leader >= 0 and team.id in platoon.teams:
				return true
	return false


## Shares an enemy sighting with the reporter's fire team after CONTACT_DELAY seconds.
func report_contact(member_id: int, enemy_pos: Vector3, delay: float = CONTACT_DELAY) -> void:
	var ft: FireTeam = team_of(member_id)
	if ft != null:
		_queue(ft, enemy_pos, delay)


## Passes a sighting to the other teams of the platoon, if it still has someone to lead and
## carry its radio.
func relay_contact(from: FireTeam, enemy_pos: Vector3, delay: float) -> void:
	for platoon: Dictionary in platoons:
		if from.id in platoon.teams and platoon.leader >= 0:
			for index: int in platoon.teams:
				if index != from.id:
					_queue(teams[index], enemy_pos, delay)


func _queue(ft: FireTeam, enemy_pos: Vector3, delay: float) -> void:
	(
		ft
		. contacts
		. append(
			{
				"pos": enemy_pos,
				"ready_at": _now + delay,
				"expires_at": _now + delay + CONTACT_TTL,
			}
		)
	)


## Latest contact already relayed to the member's fire team, or Vector3.INF if none.
func shared_contact(member_id: int) -> Vector3:
	var ft: FireTeam = team_of(member_id)
	if ft == null:
		return Vector3.INF
	for i: int in range(ft.contacts.size() - 1, -1, -1):
		var c: Dictionary = ft.contacts[i]
		if float(c["ready_at"]) <= _now:
			return c["pos"]
	return Vector3.INF


## Loose diamond/wedge offset (4.6 m spacing) so a fire team never walks in single file.
func formation_offset(member_id: int, forward: Vector3) -> Vector3:
	var slot: int = slot_of(member_id)
	var fwd: Vector3 = Vector3(forward.x, 0.0, forward.z)
	if fwd.length() < 0.01:
		fwd = Vector3.FORWARD
	else:
		fwd = fwd.normalized()
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	match slot:
		0:
			return Vector3.ZERO
		1:
			return right * SPACING - fwd * (SPACING * 0.45)
		2:
			return -right * SPACING - fwd * (SPACING * 0.45)
		_:
			return right * (SPACING * 0.35) - fwd * (SPACING * 1.15)


## True if this soldier belongs to the moving pair in the current bounding overwatch phase.
func is_bounding(member_id: int) -> bool:
	var ft: FireTeam = team_of(member_id)
	if ft == null or ft.role == Role.DEFEND:
		return false
	var pair: int = slot_of(member_id) / 2
	return pair == ft.bound_phase


## Returns the ordered goal point for this soldier, accounting for role, lane, and loose formation.
func goal_for(member_id: int, current_pos: Vector3, objective_pos: Vector3) -> Vector3:
	var ft: FireTeam = team_of(member_id)
	if ft == null:
		return objective_pos
	var base: Vector3 = objective_pos
	var forward: Vector3 = objective_pos - current_pos
	if ft.role == Role.DEFEND:
		# Defenders hold a loose arc around their objective instead of charging enemy spawn.
		base = objective_pos
		forward = Vector3.BACK if ft.faction == 1 else Vector3.FORWARD
	elif not ft.waypoints.is_empty():
		while ft.wp_index < ft.waypoints.size() - 1:
			if current_pos.distance_to(ft.waypoints[ft.wp_index]) < 6.0:
				ft.wp_index += 1
			else:
				break
		base = ft.waypoints[ft.wp_index]
		forward = base - current_pos
	return base + formation_offset(member_id, forward)


func _collect_lanes(
	layout_routes: Dictionary[String, Array], team_name: String, objectives: Array[Layout.Objective]
) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for key: String in layout_routes:
		if not key.ends_with(" " + team_name):
			continue
		var obj_name: String = key.get_slice(" ", 0)
		var lanes: Array = layout_routes[key]
		for lane: Variant in lanes:
			var turns: Array = lane as Array
			var pts: Array[Vector3] = []
			for i: int in range(0, turns.size() - 1, 2):
				pts.append(route_offset + Vector3(float(turns[i]), 0.0, float(turns[i + 1])))
			if not pts.is_empty():
				found.append({"objective": obj_name, "points": pts})
	if found.is_empty():
		for obj: Layout.Objective in objectives:
			found.append({"objective": obj.name.to_lower(), "points": [obj.at]})
	return found
