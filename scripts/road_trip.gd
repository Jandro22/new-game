class_name RoadTrip
extends Arena
## The trip to the front: a truck on the real continent, on the war's own clock. Ride in the back,
## take the wheel, get out and walk, or sleep until you are woken.

signal staging_ready

## The war has been going this long when you deploy.
const BEGUN: float = 5.0 * War.DAY
const FADE: float = 1.2
## Roads ahead that the driver knows, in stretches between grid points.
const KNOWN: int = 3
## The scene's zero point moves with the truck once it is this far away.
const DRIFT: float = 4000.0
const BOARD_REACH: float = 5.0

var continent: Continent
var war: War
## True when main.gd provides a shared War already advanced to campaign time.
var shared_war: bool = false
var target_override: int = -1
var passage: Passage
var truck: Truck = Truck.new()
var driver: TruckDriver = TruckDriver.new()
var landscape: Landscape = Landscape.new()
var hud: RideHud = RideHud.new()
## 0 is the wheel, the rest are in the back, and -1 is on foot.
var seat: int = 1

var _stretch: int = 0
## Points of the driver's line at which each known stretch ends.
var _ends: PackedInt32Array = PackedInt32Array()
var _settled: bool = false
var _asleep: bool = false
var _told: bool = false
var _road_dismount_pending: bool = false
var _riders: Array[Soldier] = []


func _build() -> void:
	if continent == null:
		continent = Continent.open()
	if war == null:
		war = War.start(SupplyNet.build(continent))
	if not shared_war:
		war.advance(BEGUN)
	var dest: int = target_override if target_override >= 0 else _pick_target()
	passage = Passage.plan(war, continent, 0, 0, dest)
	landscape.name = "Landscape"
	landscape.roads = RoadNet.on(continent)
	add_child(landscape)
	truck.name = "Truck"
	truck.passengers = Truck.SEATS
	truck.freeze = true
	add_child(truck)
	hud.name = "RideHud"
	hud.sleep_chosen.connect(_sleep)
	hud.road_choice.connect(_road_decision)
	add_child(hud)
	player.ready.connect(_take_seat.bind(seat), CONNECT_ONE_SHOT)
	_go_to_passage()
	_spawn_squad_riders()
	_spawn_roadside_detail()


func _build_environment() -> void:
	super()
	var world: WorldEnvironment = get_node("World")
	# Short-range occlusion seats tufts, stones and ditches on the ground.
	world.environment.ssao_enabled = true
	world.environment.ssao_radius = 1.4
	world.environment.ssao_intensity = 2.5
	world.environment.fog_aerial_perspective = 0.65
	world.environment.fog_enabled = true
	world.environment.fog_light_color = Color(0.84, 0.80, 0.72)
	world.environment.fog_density = 0.00009
	world.environment.fog_sky_affect = 0.12
	var sun: DirectionalLight3D = get_node("Sun") as DirectionalLight3D
	sun.light_color = Color(1.0, 0.93, 0.80)
	sun.light_energy = 3.6
	sun.directional_shadow_max_distance = 260.0


## Spawns real soldiers from the attacker ledger into the truck bed seats.
func _spawn_squad_riders() -> void:
	var ledger: Ledger = war.bases[0].ledger
	if ledger == null:
		return
	var riders: int = 0
	for entry: Ledger.Entry in ledger.entries:
		if not entry.is_fit() or riders >= 6:
			continue
		var s: Soldier = Soldier.new()
		s.team = 0
		s.tint = Color(0.18, 0.32, 0.62)
		s.armed = true
		var side: float = -0.68 if (riders % 2) == 0 else 0.68
		var row: float = -0.3 - float(riders / 2) * 1.15
		s.position = Vector3(side, 1.05, row)
		s.rotation.y = PI * 0.5 if side < 0.0 else -PI * 0.5
		s.set_motion(0.85, 0.0, 0.0)
		truck.add_child(s)
		_riders.append(s)
		riders += 1


## Dismounts the squad beside the stopped truck tailgate, facing the approach ahead.
func _dismount_squad() -> void:
	var rear: Vector3 = truck.global_position + truck.global_basis.z * 3.8
	for i: int in _riders.size():
		var s: Soldier = _riders[i]
		if not is_instance_valid(s):
			continue
		var side: float = (float(i % 3) - 1.0) * 2.1
		var back: float = float(i / 3) * 2.0
		s.reparent(self)
		s.global_position = rear + truck.global_basis.x * side + truck.global_basis.z * back
		s.rotation.y = truck.rotation.y + PI
		s.set_motion(0.25, 0.0, 0.0)
	_riders.clear()


## Adds simple warm-lit roadside trees, rocks, grass patches, and staging sheds near the route.
func _spawn_roadside_detail() -> void:
	var group: Node3D = Node3D.new()
	group.name = "RoadsideDetail"
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 42
	var rock_mat: StandardMaterial3D = _mat(Color(0.46, 0.44, 0.40))
	var trunk_mat: StandardMaterial3D = _mat(Color(0.32, 0.22, 0.14))
	var leaf_mat: StandardMaterial3D = _mat(Color(0.24, 0.38, 0.19))
	var grass_mat: StandardMaterial3D = _mat(Color(0.33, 0.45, 0.21))
	var shed_mat: StandardMaterial3D = _mat(Color(0.58, 0.55, 0.48))
	var origin: Vector3 = truck.position
	for i: int in 28:
		var side: float = -1.0 if (i % 2) == 0 else 1.0
		var along: float = float(i) * 12.0 - 40.0
		var lateral: float = side * rng.randf_range(9.0, 34.0)
		var pos: Vector3 = origin + Vector3(lateral, 0.0, -along)
		if i % 3 == 0:
			var trunk: MeshInstance3D = _box_mesh(Vector3(0.4, 3.2, 0.4), trunk_mat)
			trunk.position = pos + Vector3(0.0, 1.6, 0.0)
			group.add_child(trunk)
			var crown: MeshInstance3D = _box_mesh(Vector3(2.8, 3.0, 2.8), leaf_mat)
			crown.position = pos + Vector3(0.0, 4.2, 0.0)
			group.add_child(crown)
		elif i % 3 == 1:
			var rock: MeshInstance3D = _box_mesh(
				Vector3(
					rng.randf_range(1.2, 2.8), rng.randf_range(0.6, 1.4), rng.randf_range(1.0, 2.4)
				),
				rock_mat
			)
			rock.position = pos + Vector3(0.0, 0.4, 0.0)
			group.add_child(rock)
		else:
			var grass: MeshInstance3D = _box_mesh(Vector3(3.2, 0.25, 3.2), grass_mat)
			grass.position = pos + Vector3(0.0, 0.12, 0.0)
			group.add_child(grass)
	# Two small staging sheds near departure/arrival.
	for j: int in 2:
		var shed: MeshInstance3D = _box_mesh(Vector3(6.0, 3.4, 4.2), shed_mat)
		shed.position = origin + Vector3(-13.0 if j == 0 else 13.0, 1.7, -22.0 - float(j) * 36.0)
		group.add_child(shed)
	add_child(group)


static func _mat(color: Color) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.85
	return m


static func _box_mesh(size: Vector3, mat: StandardMaterial3D) -> MeshInstance3D:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = size
	mesh.material = mat
	var node: MeshInstance3D = MeshInstance3D.new()
	node.mesh = mesh
	return node


## The friendly base that takes longest to reach by road within a day's drive.
func _pick_target() -> int:
	var best: int = -1
	var longest: float = 0.0
	for node: int in range(Theatre.FACTIONS, war.bases.size()):
		if war.bases[node].faction != 0:
			continue
		var time: float = 0.0
		for trip: SupplyNet.Trip in war.route(0, Journey.Ride.TRUCK, 0, node):
			time += trip.seconds()
		if time > longest and time < 8.0 * War.HOUR:
			longest = time
			best = node
	return best


func _physics_process(delta: float) -> void:
	if _asleep or not _settled:
		return
	war.advance(war.now + delta)
	if hud.choosing and hud.road_decision:
		truck.throttle = 0.0
		truck.hand_brake = true
		return
	if _road_dismount_pending:
		_finish_road_dismount()
		return
	if seat == 0:
		_steer_by_hand()
	else:
		driver.drive(truck)
	_track()
	if passage.has_arrived() and not _told:
		_told = true
		truck.throttle = 0.0
		truck.hand_brake = true
		_dismount_squad()
		if seat >= 0:
			_get_out()
		hud.radio.say("staging")
		staging_ready.emit()


func _process(_delta: float) -> void:
	landscape.follow(truck.global_position if seat >= 0 else player.global_position)
	if not _settled and landscape.is_ready(truck.global_position):
		_settled = true
		truck.freeze = false
	_show_status()


func _unhandled_input(event: InputEvent) -> void:
	if _asleep or hud.choosing or not _settled:
		return
	if event.is_action_pressed(&"board"):
		if seat >= 0:
			_get_out()
		elif player.global_position.distance_to(truck.global_position) < BOARD_REACH:
			_take_seat(1)
	elif event.is_action_pressed(&"change_seat") and seat >= 0:
		_take_seat(1 if seat == 0 else 0)
	elif event.is_action_pressed(&"sleep") and seat >= 0 and not passage.has_arrived():
		hud.choose_sleep()


func _steer_by_hand() -> void:
	if hud.choosing:
		driver.drive(truck)
		return
	truck.throttle = Input.get_axis(&"move_back", &"move_forward")
	truck.steering = Input.get_axis(&"move_right", &"move_left")
	truck.hand_brake = Input.is_action_pressed(&"jump")
	# The driver's place on the line is kept up for the clock, and for whoever takes over.
	driver.follow(truck.global_position)


func _take_seat(number: int) -> void:
	seat = number
	player.sit(truck.seats()[number], number > 0)


func _get_out() -> void:
	if truck.linear_velocity.length() > 3.0:
		hud.radio.say("too_fast")
		return
	seat = -1
	player.stand_up(truck.to_global(Vector3(0.0, 1.0, 5.5)))


## Keeps the journey, the driver's line and the scene's zero point up with the truck.
func _track() -> void:
	if passage.has_arrived():
		return
	var known: int = 0
	while known < _ends.size() - 1 and driver.reached >= _ends[known]:
		known += 1
	var start: int = 0 if known == 0 else _ends[known - 1]
	var share: float = float(driver.reached - start) / maxi(_ends[known] - start, 1)
	if known == _ends.size() - 1 and driver.metres_left() < 25.0:
		share = 1.0
	passage.move_to(_stretch + known, share)
	if known > 0 and _stretch + _ends.size() < passage.chain.size() - 1:
		_draw_line(_stretch + known)
	if truck.global_position.length() > DRIFT + truck.global_position.y:
		_recentre()


func _recentre() -> void:
	var by: Vector3 = Vector3(truck.global_position.x, 0.0, truck.global_position.z)
	by = (by / Landscape.CHUNK).floor() * Landscape.CHUNK
	landscape.shift(by)
	for body: Node3D in [truck, player]:
		body.global_position -= by
		body.reset_physics_interpolation()
	for i: int in driver.line.size():
		driver.line[i] -= by


## Gives the driver the road from a stretch of the journey onward.
func _draw_line(stretch: int) -> void:
	_stretch = stretch
	_ends = PackedInt32Array()
	var last: int = mini(stretch + KNOWN, passage.chain.size() - 1)
	var line: PackedVector3Array = PackedVector3Array()
	for i: int in range(stretch, last):
		var part: PackedVector3Array = landscape.roads.line(
			passage.chain.slice(i, i + 2), landscape.origin
		)
		if not line.is_empty():
			part.remove_at(0)
		line.append_array(part)
		_ends.append(line.size() - 1)
	driver.set_line(line, truck.global_position)
	# Shape the next road before anyone needs it.
	if last < passage.chain.size() - 1:
		landscape.prepare(passage.chain[last], passage.chain[last + 1])


## Puts the truck where the journey says it is, facing along the road.
func _go_to_passage() -> void:
	_settled = false
	truck.freeze = true
	var at: Vector2 = passage.place()
	var stretch: int = int(at.x)
	_set_land_origin(stretch)
	_draw_line(stretch)
	var i: int = clampi(roundi(_ends[0] * at.y), 2, driver.line.size() - 4)
	if i > _ends[0] - 4 and _ends.size() == 1:
		i = _ends[0] - 4
	var along: Vector3 = (driver.line[i + 1] - driver.line[i]).normalized()
	var spot: Vector3 = driver.line[i] + along.cross(Vector3.UP) * TruckDriver.LANE
	truck.transform = Transform3D(Basis.looking_at(along), spot + Vector3.UP * 0.35)
	truck.linear_velocity = Vector3.ZERO
	truck.angular_velocity = Vector3.ZERO
	for wheel: Truck.Wheel in truck.wheels:
		wheel.spin = 0.0
	truck.reset_physics_interpolation()
	driver.set_line(driver.line, truck.position)


func _set_land_origin(stretch: int) -> void:
	landscape.move_to(landscape.roads.place(passage.chain[stretch]))


## Someone else drives while you sleep.
func _sleep(seconds: float) -> void:
	if seat == 0:
		_take_seat(1)
	_asleep = true
	await _fade(1.0)
	var why: Passage.Wake = passage.sleep(seconds)
	_go_to_passage()
	while not landscape.is_ready(truck.global_position):
		await get_tree().process_frame
	_asleep = false
	_take_seat(seat)
	_told = why == Passage.Wake.ARRIVED
	if why <= Passage.Wake.ROAD_CLOSED:
		hud.radio.say("wake_" + str(Passage.Wake.find_key(why)).to_lower(), true)
	else:
		hud.radio.notice(Passage.WAKE_TEXT[why], 6.0)
	_passage_woke(why)
	await _fade(0.0)
	if why == Passage.Wake.ARRIVED:
		truck.throttle = 0.0
		truck.hand_brake = true
		_dismount_squad()
		if seat >= 0:
			_get_out()
		staging_ready.emit()


func _passage_woke(_why: Passage.Wake) -> void:
	if _why in [Passage.Wake.CONVOY_HALTED, Passage.Wake.ENEMY_COLUMN]:
		hud.choose_road()


func _road_decision(choice: int) -> void:
	if choice == 1:
		_take_seat(0)
		hud.radio.notice("You have the wheel. Turn back when the road is clear.", 5.0)
	elif choice == 2:
		_road_dismount_pending = true


func _finish_road_dismount() -> void:
	truck.throttle = 0.0
	truck.hand_brake = true
	if truck.linear_velocity.length() <= 0.5:
		_get_out()
		if seat < 0:
			_road_dismount_pending = false


func _fade(to: float) -> void:
	var tween: Tween = create_tween()
	tween.tween_method(hud.set_dark, 1.0 - to, to, FADE)
	await tween.finished


func _show_status() -> void:
	var road: String = (
		"Arrived"
		if passage.has_arrived()
		else "About %s left" % Journey.clock(passage.seconds_left())
	)
	var lines: PackedStringArray = [
		passage.clock(), "To %s" % war.net.name_of(passage.target), road
	]
	if seat >= 0:
		var gear: String = "R" if truck.gear == -1 else str(truck.gear + 1)
		var kmh: float = absf(truck.speed()) * 3.6
		lines.append("%.0f km/h   gear %s   %.0f rpm" % [kmh, gear, truck.rpm])
	if not _settled:
		lines.append("Loading the road")
	hud.show_status("\n".join(lines), seat >= 0)
