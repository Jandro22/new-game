class_name RoleTactics
extends RefCounted
## How each weapon changes where a soldier wants to be and whom they shoot.

## Cover is chosen to sit about this far from the threat.
const RANGES: Dictionary[Weapon.Kind, float] = {
	Weapon.Kind.RIFLE: 16.0,
	Weapon.Kind.LMG: 40.0,
	Weapon.Kind.DMR: 75.0,
	Weapon.Kind.SMG: 7.0,
	Weapon.Kind.PISTOL: 10.0,
	Weapon.Kind.LAUNCHER: 45.0,
}
## Rounds a marksman fires from one place before moving.
const SHOTS_A_SPOT: int = 4
## An SMG goes after anyone farther off than this.
const SMG_CLOSES_TO: float = 12.0
## How long a machine gun keeps working over where someone was, and how wide.
const SUPPRESS_FOR: float = 16.0
const SWEEP: float = 2.5
const PRIZE_RANGE: float = 110.0
const PRIZE_CHECKS: int = 4
const ARMOUR_RANGE: float = 140.0


## The value of standing higher than the threat, for choosing cover.
static func height_weight(kind: Weapon.Kind) -> float:
	var high_ground: bool = kind in [Weapon.Kind.LMG, Weapon.Kind.DMR]
	return CoverField.HEIGHT_VALUE * (2.5 if high_ground else 1.0)


## An enemy machine gunner, marksman, launcher or leader that a marksman can see, or null.
static func prize(bot: Bot, battle: Skirmish) -> SoldierPart:
	var eye: Vector3 = bot.soldier.position + Vector3.UP * Bot.STAND_EYE
	var found: Array[Soldier] = []
	for other: Bot in battle.bots:
		var body: Soldier = other.soldier
		if body.team == bot.soldier.team or not body.is_fit() or body.surrendered:
			continue
		var valued: bool = (
			other.weapon.kind in [Weapon.Kind.LMG, Weapon.Kind.DMR, Weapon.Kind.LAUNCHER]
		)
		if not valued:
			var team: SquadOrders.FireTeam = battle.orders.team_of(body.soldier_id())
			valued = team != null and team.leader_id == body.soldier_id()
		if valued and body.position.distance_to(bot.soldier.position) < PRIZE_RANGE:
			found.append(body)
	found.sort_custom(
		func(a: Soldier, b: Soldier) -> bool:
			return a.position.distance_squared_to(eye) < b.position.distance_squared_to(eye)
	)
	for i: int in mini(found.size(), PRIZE_CHECKS):
		var chest: SoldierPart = found[i].part("Chest")
		var at: Vector3 = chest.global_position
		if battle.clear_line(eye, at) and battle.projectiles.atmosphere.can_see(eye, at):
			return chest
	return null


## An enemy truck a launcher can hit from here, or null.
static func armour(bot: Bot, battle: Skirmish) -> Truck:
	var eye: Vector3 = bot.soldier.position + Vector3.UP * Bot.STAND_EYE
	for truck: Truck in Truck.all:
		if truck.team == bot.soldier.team or truck.knocked_out():
			continue
		var at: Vector3 = truck.global_position + Vector3.UP * 2.0
		var away: float = at.distance_to(eye)
		if away < Loadout.LAUNCH_NEAR or away > ARMOUR_RANGE:
			continue
		var ray := PhysicsRayQueryParameters3D.create(eye, at, 1)
		var hit: Dictionary = battle.get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty() or hit.collider == truck:
			return truck
	return null


## Enemies bunched closely enough about a point to be worth a rocket.
static func crowd(bot: Bot, battle: Skirmish, at: Vector3) -> int:
	var count: int = 0
	for other: Bot in battle.bots:
		var body: Soldier = other.soldier
		if body.team != bot.soldier.team and body.is_fit() and body.position.distance_to(at) < 8.0:
			count += 1
	return count
