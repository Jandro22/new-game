class_name RoadLife
extends Node3D
## What makes a drive more than a wait: convoys on the road, smoke and gun flashes from fights
## far off, and patrols detached from enemy garrisons.

const CONVOY_SIGHT: float = 2500.0
## Left of the road's middle, where the other traffic runs.
const ONCOMING: float = -2.2
const SMOKE_SIGHT: float = 20000.0
## Far things are drawn this near, shrunk to match.
const DRAWN_AT: float = 2800.0
const FRESH: float = 6.0 * War.HOUR
## Patrols are detected before they open fire.
const PATROL_SPOT: float = 800.0
const PATROL_CONTACT: float = 500.0
const AMBUSH_LASTS: float = 45.0

var _world: CampaignWorld
var _rng := RandomNumberGenerator.new()
var _convoys: Dictionary[int, Node3D] = {}
var _noticed_convoys: Dictionary[int, bool] = {}
var _plumes: Dictionary[int, Node3D] = {}
var _flash: MeshInstance3D
var _flash_wait: float = 2.0
var _slow: float = 0.0
var _active_patrol: RoadPatrol
var _spotted: Dictionary[int, bool] = {}
var _party: Array[Soldier] = []
var _guns: Array[Weapon] = []
var _reply: Dictionary[Soldier, Weapon] = {}
var _ambush_left: float = 0.0
var _warned: bool = false
var _flash_left: float = 0.0


func _init(world: CampaignWorld) -> void:
	_world = world
	name = "RoadLife"
	_rng.seed = 41


## Forgets what was happening, for a loaded game.
func clear() -> void:
	_end_ambush()
	for patrol: RoadPatrol in _world.war.road_patrols:
		patrol.engaged = false
	_spotted.clear()
	_noticed_convoys.clear()
	for node: Node3D in _convoys.values():
		node.queue_free()
	_convoys.clear()


func _physics_process(delta: float) -> void:
	if _world._asleep:
		return
	_convoys_step()
	_ambush_step(delta)
	_flashes(delta)
	_slow -= delta
	if _slow > 0.0:
		return
	_slow = 1.0
	_plumes_step()
	var anchor: Vector3 = _world.truck.position if _world.seat >= 0 else _world.player.position
	_patrols_near(anchor)


func _say(line: String) -> void:
	_world.hud.radio.notice(line, 5.0)


func _convoys_step() -> void:
	var war: War = _world.war
	var here: Vector2 = _world.map_position(_world.truck.position)
	var seen: Dictionary[int, bool] = {}
	for vehicle: War.Vehicle in war.vehicles:
		if vehicle.id == _world.passage.ignore_vehicle_id:
			continue
		if (
			vehicle.mode != Journey.Ride.TRUCK
			or (vehicle.state not in [War.State.MOVING, War.State.ASSAULT])
		):
			continue
		var globe: Vector2 = war.where(vehicle)
		if globe.distance_to(here) > CONVOY_SIGHT:
			continue
		_notice_convoy(vehicle, globe, here)
		seen[vehicle.id] = true
		var shown: Node3D = _convoys.get(vehicle.id)
		if shown == null:
			shown = _lorry(Theatre.COLORS[vehicle.faction])
			add_child(shown)
			_convoys[vehicle.id] = shown
		_place(shown, globe - _world.map_position(Vector3.ZERO))
	for id: int in _convoys.keys():
		if not seen.has(id):
			_convoys[id].queue_free()
			_convoys.erase(id)


func _notice_convoy(vehicle: War.Vehicle, globe: Vector2, here: Vector2) -> void:
	if _world._asleep or _world.seat < 0 or _world.hud.choosing or _noticed_convoys.has(vehicle.id):
		return
	var away: Vector2 = globe - here
	var forward := Vector2(-_world.truck.global_basis.z.x, -_world.truck.global_basis.z.z)
	if away.length() > 700.0 or away.dot(forward) <= 0.0:
		return
	_noticed_convoys[vehicle.id] = true
	if vehicle.faction != 0:
		_say("Enemy column ahead.")
		_world.hud.choose_road()
	else:
		_say("Friendly convoy ahead.")


## Puts a convoy on the ground, on the drawn road if it is near it.
func _place(shown: Node3D, local: Vector2) -> void:
	var at := Vector3(local.x, 0.0, local.y)
	var line: PackedVector3Array = _world.driver.line
	var best: int = -1
	var least: float = 80.0
	var projected: Vector2 = local
	for i: int in range(line.size() - 1):
		var a := Vector2(line[i].x, line[i].z)
		var b := Vector2(line[i + 1].x, line[i + 1].z)
		var point: Vector2 = Geometry2D.get_closest_point_to_segment(local, a, b)
		var away: float = point.distance_to(local)
		if away < least:
			least = away
			best = i
			projected = point
	if best >= 0:
		var along: Vector3 = (line[best + 1] - line[best]).normalized()
		var a := Vector2(line[best].x, line[best].z)
		var b := Vector2(line[best + 1].x, line[best + 1].z)
		var share: float = clampf(
			a.distance_to(projected) / maxf(a.distance_to(b), 0.001), 0.0, 1.0
		)
		at = Vector3(projected.x, lerpf(line[best].y, line[best + 1].y, share), projected.y)
		at += along.cross(Vector3.UP) * ONCOMING
	else:
		var ray := PhysicsRayQueryParameters3D.create(
			at + Vector3.UP * 400.0, at + Vector3.DOWN * 400.0, 1
		)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
		shown.visible = not hit.is_empty()
		if hit.is_empty():
			return
		at = hit.position
	shown.visible = true
	var moved: Vector3 = at - shown.position
	moved.y = 0.0
	if moved.length() > 0.02 and moved.length() < 50.0:
		shown.rotation.y = atan2(-moved.x, -moved.z)
	shown.position = at


func _lorry(colour: Color) -> Node3D:
	var lorry := Node3D.new()
	var paint: Color = Color(0.24, 0.28, 0.2).lerp(colour, 0.15)
	_block(lorry, Vector3(2.4, 1.6, 1.8), Vector3(0.0, 2.1, -2.2), paint)
	_block(lorry, Vector3(2.5, 1.3, 4.4), Vector3(0.0, 2.0, 1.4), paint.darkened(0.2))
	for axle: float in Truck.AXLES:
		_block(lorry, Vector3(2.4, 1.0, 1.0), Vector3(0.0, 0.55, axle), Color(0.05, 0.05, 0.05))
	return lorry


static func _block(parent: Node3D, size: Vector3, at: Vector3, colour: Color) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = colour
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = at
	parent.add_child(visual)


## Bases being fought over, or lately taken.
func _burning() -> Array[int]:
	var war: War = _world.war
	var nodes: Array[int] = []
	for operation: Battle in war.operations.values():
		if operation.node not in nodes:
			nodes.append(operation.node)
	for taken: Array in war.captures:
		if war.now - taken[0] < FRESH and taken[1] not in nodes:
			nodes.append(taken[1])
	return nodes


## Where to draw something that stands at a node, and how much smaller; zero if out of sight.
func _far_off(node: int) -> Vector4:
	var eye: Vector3 = _world.player.global_position
	var away: Vector2 = _world.war.net.nodes[node].at - _world.map_position(eye)
	var distance: float = away.length()
	if distance < 500.0 or distance > SMOKE_SIGHT:
		return Vector4.ZERO
	var drawn: float = minf(distance, DRAWN_AT)
	var direction: Vector2 = away / distance
	var at: Vector3 = eye + Vector3(direction.x, 0.0, direction.y) * drawn
	return Vector4(at.x, at.y, at.z, drawn / distance)


func _plumes_step() -> void:
	var burning: Array[int] = _burning()
	var shown: Dictionary[int, bool] = {}
	for node: int in burning:
		var place: Vector4 = _far_off(node)
		if place.w == 0.0:
			continue
		shown[node] = true
		var plume: Node3D = _plumes.get(node)
		if plume == null:
			plume = _plume()
			add_child(plume)
			_plumes[node] = plume
		plume.position = Vector3(place.x, place.y, place.z)
		# Never so small that it cannot be made out.
		plume.scale = Vector3.ONE * maxf(place.w, 0.35)
	for node: int in _plumes.keys():
		if not shown.has(node):
			_plumes[node].queue_free()
			_plumes.erase(node)


func _plume() -> Node3D:
	var plume := Node3D.new()
	var picture: GradientTexture2D = WeatherFx._blob()
	for i: int in 7:
		var size: float = 40.0 + i * 18.0
		var quad: QuadMesh = WeatherFx._sheet(
			Vector2.ONE * size, Color(0.09, 0.09, 0.09, 0.75 - i * 0.08), picture, true
		)
		(quad.material as StandardMaterial3D).billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		var puff := MeshInstance3D.new()
		puff.mesh = quad
		puff.position = Vector3(i * i * 2.0, 20.0 + i * 34.0, 0.0)
		plume.add_child(puff)
	return plume


## Guns seen firing beyond the horizon, where a battle is on.
func _flashes(delta: float) -> void:
	_flash_left -= delta
	if _flash != null and _flash_left <= 0.0:
		_flash.queue_free()
		_flash = null
	_flash_wait -= delta
	if _flash_wait > 0.0:
		return
	_flash_wait = _rng.randf_range(0.6, 4.0)
	var operations: Array = _world.war.operations.values()
	if operations.is_empty():
		return
	var battle: Battle = operations[_rng.randi() % operations.size()]
	var place: Vector4 = _far_off(battle.node)
	if place.w == 0.0:
		return
	var glow := SphereMesh.new()
	glow.radius = maxf(60.0 * place.w, 7.0)
	glow.height = glow.radius
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(1.0, 0.75, 0.4)
	material.disable_fog = true
	glow.material = material
	_flash_left = 0.15
	_flash = MeshInstance3D.new()
	_flash.mesh = glow
	_flash.position = Vector3(place.x + _rng.randf_range(-40.0, 40.0), place.y + 6.0, place.z)
	add_child(_flash)


## Patrols exist on the war map before the player reaches them.
func _patrols_near(anchor: Vector3) -> void:
	if not _party.is_empty():
		return
	var here: Vector2 = _world.map_position(anchor)
	for patrol: RoadPatrol in _world.war.road_patrols:
		if patrol.faction == 0 or patrol.engaged or patrol.roster.fit_count() == 0:
			continue
		var distance: float = here.distance_to(patrol.at)
		if distance < PATROL_SPOT and not _spotted.has(patrol.get_instance_id()):
			_spotted[patrol.get_instance_id()] = true
			_say("Movement near the road. Enemy patrol spotted.")
			if _world.seat >= 0:
				_world.hud.choose_road()
		if distance < PATROL_CONTACT:
			_materialize_patrol(patrol)
			return


## Place the actual detached records at their strategic location, not new random soldiers.
func _materialize_patrol(patrol: RoadPatrol) -> void:
	if patrol == null or patrol.engaged or not _party.is_empty():
		return
	var origin: Vector2 = patrol.at - _world.map_position(Vector3.ZERO)
	var driver: TruckDriver = _world.driver
	if driver.line.size() < 2:
		return
	var closest: int = 0
	var place := Vector3(origin.x, 0.0, origin.y)
	for i: int in driver.line.size():
		var gap: Vector2 = Vector2(driver.line[i].x - place.x, driver.line[i].z - place.z)
		var best: Vector2 = Vector2(
			driver.line[closest].x - place.x, driver.line[closest].z - place.z
		)
		if gap.length_squared() < best.length_squared():
			closest = i
	var next: int = mini(closest + 1, driver.line.size() - 1)
	var previous: int = maxi(closest - 1, 0)
	place.y = driver.line[closest].y
	var along: Vector3 = (driver.line[next] - driver.line[previous]).normalized()
	var side: Vector3 = along.cross(Vector3.UP)
	for entry: Ledger.Entry in patrol.roster.entries:
		if not entry.is_fit():
			continue
		var at: Vector3 = place + side * (35.0 + float(entry.id % 4) * 4.0)
		at += along * float(_party.size()) * 5.0
		var ray := PhysicsRayQueryParameters3D.create(
			at + Vector3.UP * 400.0, at + Vector3.DOWN * 400.0, 1
		)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(ray)
		if hit.is_empty():
			continue
		var soldier := Soldier.new()
		soldier.record = entry
		soldier.tint = Theatre.COLORS[patrol.faction]
		soldier.team = 1
		soldier.armed = true
		soldier.can_go_down = true
		soldier.position = hit.position
		soldier.carried = entry.weapon.kind
		add_child(soldier)
		_party.append(soldier)
		_guns.append(entry.weapon)
	if _party.is_empty():
		return
	_active_patrol = patrol
	patrol.engaged = true
	_ambush_left = AMBUSH_LASTS
	_warned = false


func _ambush_step(delta: float) -> void:
	if _party.is_empty():
		return
	var truck: Truck = _world.truck
	var fighting: int = 0
	var nearest: float = INF
	for i: int in _party.size():
		var soldier: Soldier = _party[i]
		if not soldier.is_fit():
			continue
		var aim_at: Vector3 = truck.global_position + Vector3.UP * 1.9
		if (
			_world.seat < 0
			and _world.player.is_alive()
			and (
				soldier.position.distance_to(_world.player.global_position)
				< soldier.position.distance_to(truck.global_position)
			)
		):
			aim_at = _world.player.global_position + Vector3.UP * 1.2
		var away: float = soldier.position.distance_to(aim_at)
		fighting += 1
		nearest = minf(nearest, away)
		var line: Vector3 = aim_at - soldier.position
		soldier.rotation.y = atan2(line.x, line.z)
		var gun: Weapon = _guns[i]
		# They hold their fire until the truck is well in.
		var muzzle: Vector3 = soldier.position + Vector3.UP * 1.6 + soldier.basis.z * 0.6
		if not gun.tick(delta, away < 180.0 and _rng.randf() < 0.35):
			continue
		var aim: Vector3 = muzzle.direction_to(aim_at)
		var across: Vector3 = aim.cross(Vector3.UP).normalized()
		var wobble: Vector2 = Vector2.from_angle(_rng.randf() * TAU) * _rng.randf() * 0.03
		aim = (aim + across * wobble.x + across.cross(aim) * wobble.y).normalized()
		aim = aim.rotated(across, gun.zero_angle())
		_world.projectiles.fire(muzzle, aim * gun.muzzle_velocity, gun, RID(), 1)
		if not _warned:
			_warned = true
			_say("Ambush! Get us out of here or get out and fight!")
	_return_fire(delta)
	if nearest < 180.0:
		_ambush_left -= delta
	if fighting == 0 or _ambush_left <= 0.0 or nearest > PATROL_SPOT:
		_end_ambush()


## Those riding in the back shoot over the side at whoever is nearest.
func _return_fire(delta: float) -> void:
	for rider: Soldier in _world.riders():
		if not rider.is_fit() or not rider.is_inside_tree():
			continue
		var muzzle: Vector3 = rider.global_position + Vector3.UP * 1.9
		var foe: Soldier = null
		for soldier: Soldier in _party:
			if not soldier.is_fit():
				continue
			var away: float = soldier.position.distance_squared_to(muzzle)
			if foe == null or away < foe.position.distance_squared_to(muzzle):
				foe = soldier
		if foe == null:
			return
		if not _warned:
			continue
		var assigned: Weapon = (
			rider.record.weapon if rider.record != null else Weapon.make(Weapon.Kind.RIFLE, true)
		)
		var gun: Weapon = _reply.get_or_add(rider, assigned)
		if not gun.tick(delta, _rng.randf() < 0.3):
			continue
		var aim: Vector3 = muzzle.direction_to(foe.position + Vector3.UP * 1.1)
		var across: Vector3 = aim.cross(Vector3.UP).normalized()
		var wobble: Vector2 = Vector2.from_angle(_rng.randf() * TAU) * _rng.randf() * 0.045
		aim = (aim + across * wobble.x + across.cross(aim) * wobble.y).normalized()
		aim = aim.rotated(across, gun.zero_angle())
		_world.projectiles.fire(muzzle + aim * 0.8, aim * gun.muzzle_velocity, gun, RID(), 0)


func _end_ambush() -> void:
	_reply.clear()
	for soldier: Soldier in _party:
		soldier.queue_free()
	_party.clear()
	_guns.clear()
	if _active_patrol != null:
		_active_patrol.engaged = false
		if _active_patrol in _world.war.road_patrols:
			_active_patrol.release(_world.war)
		_active_patrol = null
