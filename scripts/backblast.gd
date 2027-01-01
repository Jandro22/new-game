class_name Backblast
extends RefCounted
## The gas thrown out behind a launcher. Standing in it wounds.

const RANGE: float = 9.0
## Nearer than this is the firer.
const CLEAR: float = 1.1
const HALF_ANGLE: float = deg_to_rad(32.0)
## Damage right behind the tube, falling to nothing at RANGE.
const WORST: float = 70.0


## How much a body at `at` takes from a launcher at `muzzle` pointing along `ahead`.
static func damage(muzzle: Vector3, ahead: Vector3, at: Vector3) -> float:
	var offset: Vector3 = at - muzzle
	var away: float = offset.length()
	if away < CLEAR or away >= RANGE or offset.angle_to(-ahead) > HALF_ANGLE:
		return 0.0
	return WORST * (1.0 - away / RANGE)


static func fire(world: ProjectileWorld, muzzle: Vector3, ahead: Vector3) -> void:
	if not world.is_inside_tree():
		return
	world.weather.puff(muzzle - ahead * 1.6, 2.0)
	var battle: Skirmish = world.active_battle
	if not is_instance_valid(battle):
		return
	for bot: Bot in battle.bots:
		var soldier: Soldier = bot.soldier
		if not soldier.is_alive():
			continue
		var chest: SoldierPart = soldier.part("Chest")
		var amount: float = damage(muzzle, ahead, chest.global_position)
		if amount > 0.0 and _open(world, muzzle, chest.global_position):
			soldier.hurt(chest, amount, -ahead * 60.0, chest.global_position)
	var player: Player = battle.player
	if player.is_inside_tree() and player.is_alive():
		var chest_at: Vector3 = player.chest_marker.global_position
		var hurt: float = damage(muzzle, ahead, chest_at)
		if hurt > 0.0 and _open(world, muzzle, chest_at):
			player.hurt_at(hurt, chest_at)


## No wall between.
static func _open(world: ProjectileWorld, from: Vector3, to: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
	return hit.is_empty() or hit.collider is Player
