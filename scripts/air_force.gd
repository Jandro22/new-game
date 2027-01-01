class_name AirForce
extends RefCounted
## Each faction's air wing: where every airframe is based and where its sortie has taken it.
## No scene nodes. Aircraft do not fight yet; their flights follow the war's battles.

## Where the runway lies in a settlement that has one: metres from its middle, before turning.
const RUNWAY_X: float = -122.0
const RUNWAY_HALF: float = 125.0
## A wing will fly this far to circle over a battle.
const REACH: float = 60000.0
const TURNAROUND: Vector2 = Vector2(900.0, 3600.0)
## A takeoff this overdue means time was skipped; space them out again.
const STALE: float = 60.0
## Ground covered while climbing from, or letting down to, a runway.
const CLIMB: float = 1500.0


class Airframe:
	extends RefCounted
	var id: int
	var kind: Aircraft.Kind
	var faction: int
	var home: int
	var airborne: bool = false
	var since: float = 0.0
	## Seconds the sortie lasts, or when parked, the time of the next takeoff.
	var until: float = 0.0
	## The way flown as (x, z, height above ground) with the time each point is passed.
	var points: PackedVector3Array = []
	var times: PackedFloat32Array = []
	## The circle flown between the two legs: centre, radius and when it starts and ends.
	var over: Vector2
	var radius: float = 0.0
	var circle: Vector2


var frames: Array[Airframe] = []
var _war: War
var _rng := RandomNumberGenerator.new()


func _init(war: War, seed_value: int = 1) -> void:
	_war = war
	_rng.seed = seed_value
	var homes: Array[Array] = []
	for faction: int in Theatre.FACTIONS:
		homes.append(fields(faction))
	var id: int = 0
	for faction: int in Theatre.FACTIONS:
		for kind: int in Aircraft.WING.size():
			for i: int in Aircraft.WING[kind]:
				id += 1
				if homes[faction].is_empty():
					continue
				var frame := Airframe.new()
				frame.id = id
				frame.kind = kind as Aircraft.Kind
				frame.faction = faction
				frame.home = homes[faction][id % homes[faction].size()]
				frame.until = war.now + _rng.randf_range(0.0, TURNAROUND.y)
				frames.append(frame)


## The airfields and landing zones a faction holds.
func fields(faction: int) -> Array[int]:
	var found: Array[int] = []
	for node: int in _war.bases.size():
		if _war.bases[node].faction == faction and _war.net.is_airfield(node):
			found.append(node)
	return found


## Quarter turns of a site, so that its attacked side faces the road from Blue's landing zone.
static func site_turn(net: SupplyNet, node: int) -> int:
	var from: Vector2 = net.nodes[0].at - net.nodes[node].at
	return posmod(roundi(atan2(from.x, from.y) / (PI * 0.5)), 4)


## Both ends of a site's runway on the map, takeoff end first.
func runway(node: int) -> Array[Vector2]:
	var turn := Basis(Vector3.UP, site_turn(_war.net, node) * PI * 0.5)
	var ends: Array[Vector2] = []
	for z: float in [RUNWAY_HALF, -RUNWAY_HALF]:
		var at: Vector3 = turn * Vector3(RUNWAY_X, 0.0, z)
		ends.append(_war.net.nodes[node].at + Vector2(at.x, at.z))
	return ends


## Lands what is due and sends out what is ready.
func step() -> void:
	for frame: Airframe in frames:
		if frame.airborne:
			if _war.now - frame.since >= frame.until:
				frame.airborne = false
				frame.until = _war.now + _rng.randf_range(TURNAROUND.x, TURNAROUND.y)
		elif _war.now - frame.until > STALE:
			frame.until = _war.now + _rng.randf_range(0.0, TURNAROUND.y)
		elif _war.now >= frame.until:
			_launch(frame)


func _launch(frame: Airframe) -> void:
	var from: int = frame.home
	var target: Vector2 = _war.net.nodes[from].at
	var circles: bool = true
	if _war.bases[from].faction != frame.faction:
		# The field is lost: fly out to one still held, or stay on the ground.
		var held: Array[int] = fields(frame.faction)
		if held.is_empty():
			frame.until = _war.now + TURNAROUND.y
			return
		frame.home = held[frame.id % held.size()]
		circles = false
	else:
		var nearest: float = REACH
		for battle: Battle in _war.operations.values():
			if battle.phase != Battle.Phase.FIGHT:
				continue
			var ours: bool = (
				battle.attacker == frame.faction or _war.bases[battle.node].faction == frame.faction
			)
			var away: float = target.distance_to(_war.net.nodes[battle.node].at)
			if ours and away < nearest:
				nearest = away
				target = _war.net.nodes[battle.node].at
		if target == _war.net.nodes[from].at:
			var other: int = _thinnest(frame)
			if other != from:
				# Nothing to fight: move over and even out the fields.
				frame.home = other
				target = _war.net.nodes[other].at
				circles = false
	_plan(frame, from, target, circles)
	frame.airborne = true
	frame.since = _war.now


## The field with the fewest of this kind, if it is short by two or more; otherwise home.
func _thinnest(frame: Airframe) -> int:
	var count: Dictionary[int, int] = {}
	for node: int in fields(frame.faction):
		count[node] = 0
	for other: Airframe in frames:
		if other.faction == frame.faction and other.kind == frame.kind and count.has(other.home):
			count[other.home] += 1
	var best: int = frame.home
	for node: int in count:
		if count[node] < count[best]:
			best = node
	return best if count[frame.home] - count[best] >= 2 else frame.home


## Takeoff, the leg out, a circle over the target, the leg back and landing.
func _plan(frame: Airframe, from: int, target: Vector2, circles: bool) -> void:
	var kind: Aircraft.Kind = frame.kind
	var high: float = Aircraft.HEIGHT[kind]
	var speed: float = Aircraft.SPEED[kind]
	frame.points = []
	frame.times = []
	frame.over = target
	frame.radius = Aircraft.ORBIT[kind] if circles else 0.0
	var entry: Vector2 = target + Vector2.RIGHT * frame.radius
	var loiter: float = Aircraft.LOITER[kind] if circles else 0.0
	var out: Array[Vector3] = _departure(from, kind, high)
	for point: Vector3 in out:
		_pass(frame, point, speed)
	_pass(frame, Vector3(entry.x, entry.y, high), speed)
	var arrived: float = frame.times[frame.times.size() - 1]
	frame.circle = Vector2(arrived, arrived + loiter)
	_add_point(frame, Vector3(entry.x, entry.y, high), arrived + loiter)
	var back: Array[Vector3] = _departure(frame.home, kind, high)
	back.reverse()
	# Landing runs the same way as takeoff, so come in from the other end.
	if not Aircraft.rotary(kind):
		var ends: Array[Vector2] = runway(frame.home)
		var along: Vector2 = (ends[1] - ends[0]).normalized()
		var short: Vector2 = ends[0] - along * CLIMB
		back = [
			Vector3(short.x, short.y, high * 0.6),
			Vector3(ends[0].x, ends[0].y, 0.0),
			Vector3(ends[1].x, ends[1].y, 0.0),
		]
	for point: Vector3 in back:
		_pass(frame, point, speed)
	frame.until = frame.times[frame.times.size() - 1]


func _departure(node: int, kind: Aircraft.Kind, high: float) -> Array[Vector3]:
	var ends: Array[Vector2] = runway(node)
	if Aircraft.rotary(kind):
		# Straight up off its pad, which stands opposite the runway.
		var pad: Vector2 = _war.net.nodes[node].at * 2.0 - (ends[0] + ends[1]) * 0.5
		return [Vector3(pad.x, pad.y, 0.0), Vector3(pad.x, pad.y, high)]
	var along: Vector2 = (ends[1] - ends[0]).normalized()
	var away: Vector2 = ends[1] + along * CLIMB
	return [
		Vector3(ends[0].x, ends[0].y, 0.0),
		Vector3(ends[1].x, ends[1].y, 0.0),
		Vector3(away.x, away.y, high * 0.6),
	]


func _pass(frame: Airframe, point: Vector3, speed: float) -> void:
	var count: int = frame.points.size()
	if count == 0:
		_add_point(frame, point, 0.0)
		return
	var last: Vector3 = frame.points[count - 1]
	var over: float = Vector2(point.x - last.x, point.y - last.y).length()
	# Runway rolls and vertical climbs are slow.
	var slow: bool = point.z == 0.0 and last.z == 0.0 or over < 1.0
	var pace: float = speed * 0.4 if slow else speed
	var travel: float = maxf(over, absf(point.z - last.z) * 3.0) / pace
	_add_point(frame, point, frame.times[count - 1] + travel)


static func _add_point(frame: Airframe, point: Vector3, time: float) -> void:
	frame.points.append(point)
	frame.times.append(time)


## Where an airborne frame is `age` seconds into its sortie: x, z and height above ground.
static func place(frame: Airframe, age: float) -> Vector3:
	var high: float = Aircraft.HEIGHT[frame.kind]
	if age >= frame.circle.x and age < frame.circle.y and frame.radius > 0.0:
		var angle: float = (age - frame.circle.x) * Aircraft.SPEED[frame.kind] / frame.radius
		var at: Vector2 = frame.over + Vector2.from_angle(angle) * frame.radius
		return Vector3(at.x, at.y, high)
	for i: int in range(1, frame.times.size()):
		if age <= frame.times[i]:
			var span: float = maxf(frame.times[i] - frame.times[i - 1], 0.001)
			var share: float = (age - frame.times[i - 1]) / span
			return frame.points[i - 1].lerp(frame.points[i], clampf(share, 0.0, 1.0))
	return frame.points[frame.points.size() - 1]
