class_name Blast
extends RefCounted
## One fragmentation model for shells, grenades and rockets: every exposed part of every body is
## traced, splinters are thrown at each on its own, and what stands nearby is broken.

const PARTS: Array[String] = [
	"Head",
	"Chest",
	"Hips",
	"UpperArmL",
	"UpperArmR",
	"ForearmL",
	"ForearmR",
	"ThighL",
	"ThighR",
	"ShinL",
	"ShinR",
]
const RADIUS: Array[float] = [35.0, 55.0, 14.0, 20.0]
## Blast overpressure reaches this far through whatever is not behind a wall.
const CONCUSSION: Array[float] = [3.0, 5.0, 1.6, 2.2]
const MOST_HITS_A_PART: int = 2
## Metres across of the earth thrown up.
const PUFF: Array[float] = [3.2, 5.5, 1.4, 2.4]


## Returns how many soldiers were wounded.
static func detonate(
	world: ProjectileWorld,
	at: Vector3,
	kind: Ordnance.Kind,
	azimuth: float = 0.0,
	rng: RandomNumberGenerator = null
) -> int:
	var battle: Skirmish = world.active_battle if is_instance_valid(world.active_battle) else null
	var dice: RandomNumberGenerator = rng
	if dice == null:
		dice = battle.rng if battle != null else world.rng
	var origin: Vector3 = at + Vector3.UP * Ordnance.BURST_HEIGHT
	var angle: float = Ordnance.IMPACT_ANGLE[kind]
	var axis: Vector3 = (
		Vector3(cos(angle) * cos(azimuth), -sin(angle), cos(angle) * sin(azimuth)).normalized()
	)
	world.audio.burst(at)
	var wounded: int = 0
	if battle != null:
		battle._spawn_flash(at)
		for bot: Bot in battle.bots:
			if bot.soldier.is_alive():
				wounded += int(_soldier(battle, bot, origin, axis, kind, dice))
	_player(world, origin, axis, kind, dice)
	Destruction.blast(world, origin, kind)
	_vehicles(world, origin, kind, dice)
	SiteSkin.scorch(world, at)
	Scars.crater(world, at, kind)
	world.weather.puff(at, PUFF[kind])
	return wounded


static func _vehicles(
	world: ProjectileWorld, at: Vector3, kind: Ordnance.Kind, dice: RandomNumberGenerator
) -> void:
	if not world.is_inside_tree():
		return
	for node: Node in world.get_tree().get_nodes_in_group(Truck.GROUP):
		var truck: Truck = node as Truck
		var amount: float = truck.blast_damage(at, kind)
		if amount < 1.0:
			continue
		truck.damage(amount)
		truck.harm.blast(truck, truck.to_local(at), amount)
		# What gets through the body finds those inside.
		for child: Node in truck.get_children():
			var rider: Soldier = child as Soldier
			if rider != null and rider.is_alive() and dice.randf() < amount / 120.0:
				var chest: SoldierPart = rider.part("Chest")
				rider.hurt(chest, amount * 0.7, Vector3.ZERO, chest.global_position)
		var player: Player = world.audio.listener
		if is_instance_valid(player) and player.seat != null and player.seat.get_parent() == truck:
			player.hurt_at(amount * 0.35, player.chest_marker.global_position)


static func _soldier(
	battle: Skirmish,
	bot: Bot,
	origin: Vector3,
	axis: Vector3,
	kind: Ordnance.Kind,
	dice: RandomNumberGenerator
) -> bool:
	var body: Soldier = bot.soldier
	var distance: float = body.position.distance_to(origin)
	if distance > RADIUS[kind]:
		return false
	var energy: float = Ordnance.fragment_energy(kind, distance)
	# Even splinters that miss, or hit cover, press a soldier down.
	bot.nerve.near_miss(minf(distance * 0.15, Nerve.RADIUS - 0.1), maxf(energy, 60.0))
	var hurt: bool = false
	var id: int = body.soldier_id()
	for part_name: String in PARTS:
		var part: SoldierPart = body.part(part_name)
		var offset: Vector3 = part.global_position - origin
		var range_to: float = maxf(offset.length(), 0.5)
		var strength: float = Ordnance.fragment_energy(kind, range_to)
		var close: bool = range_to < CONCUSSION[kind]
		if strength < Ordnance.GRAZE_ENERGY and not close:
			continue
		if not battle.clear_line(origin, part.global_position):
			continue
		var damage: float = 0.0
		if close and part_name == "Chest":
			damage = 90.0 * (1.0 - range_to / CONCUSSION[kind])
		for i: int in _hits(kind, offset, part.size, axis, dice):
			damage += part.take_fragment(strength, -offset.normalized())
		if damage <= 0.0:
			continue
		hurt = true
		battle._last_hit_by_mortar[id] = true
		body.hurt(part, damage, offset.normalized() * 3.0, part.global_position)
		battle._last_hit_by_mortar.erase(id)
		if not body.is_alive():
			break
	return hurt


## Splinters striking an area at a range: a Poisson draw about the expected number.
static func _hits(
	kind: Ordnance.Kind, offset: Vector3, size: Vector3, axis: Vector3, dice: RandomNumberGenerator
) -> int:
	var distance: float = maxf(offset.length(), 0.5)
	var area: float = size.x * size.y
	var expected: float = (
		Ordnance.FRAG_COUNT[kind]
		* area
		/ maxf(2.0 * PI * distance * distance, 1.0)
		* Ordnance.spray_factor(kind, offset, axis)
	)
	var limit: float = exp(-minf(expected, 12.0))
	var product: float = dice.randf()
	var count: int = 0
	while product > limit and count < MOST_HITS_A_PART:
		product *= dice.randf()
		count += 1
	return count


static func _player(
	world: ProjectileWorld,
	origin: Vector3,
	axis: Vector3,
	kind: Ordnance.Kind,
	dice: RandomNumberGenerator
) -> void:
	var player: Player = world.audio.listener
	if not is_instance_valid(player) or not player.is_alive() or not player.is_inside_tree():
		return
	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	var feet: Vector3 = player.global_position
	var head: Vector3 = player.head_marker.global_position
	var chest: Vector3 = player.chest_marker.global_position
	var spots: Array[Vector3] = [head, chest, feet.lerp(chest, 0.6), feet.lerp(chest, 0.25)]
	var sizes: Array[Vector3] = [
		Vector3(0.22, 0.24, 0.24),
		Vector3(0.62, 0.46, 0.24),
		Vector3(0.36, 0.3, 0.22),
		Vector3(0.36, 0.8, 0.17),
	]
	player.suppress(clampf(1.0 - feet.distance_to(origin) / RADIUS[kind], 0.0, 0.8))
	for i: int in spots.size():
		var offset: Vector3 = spots[i] - origin
		var strength: float = Ordnance.fragment_energy(kind, offset.length())
		var close: bool = offset.length() < CONCUSSION[kind]
		if strength < Ordnance.GRAZE_ENERGY and not close:
			continue
		var ray := PhysicsRayQueryParameters3D.create(origin, spots[i], 1, [player.get_rid()])
		if not space.intersect_ray(ray).is_empty():
			continue
		if close and i == 1:
			player.hurt_at(90.0 * (1.0 - offset.length() / CONCUSSION[kind]), spots[i])
		for hit: int in _hits(kind, offset, sizes[i], axis, dice):
			player.take_fragment(strength, spots[i], -offset.normalized())
