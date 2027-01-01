class_name Passage
extends RefCounted
## A soldier's ride to a base, on the same clock as the war. Awake, the truck moves as far as it
## really drives. Asleep, the ride goes on at the convoy's usual pace and the war runs with it.
## Nothing is skipped: whatever happens meanwhile has happened by the time you wake.

enum Wake {
	ARRIVED,
	RESTED,
	BASE_LOST,
	ROAD_CLOSED,
	AMBUSH_CONTACT,
	CONVOY_HALTED,
	FRIENDLY_SPOTTED,
	ENEMY_COLUMN
}

const WAKE_TEXT: Dictionary[Wake, String] = {
	Wake.ARRIVED: '"Wake up. We\'re here."',
	Wake.RESTED: "You wake up.",
	Wake.BASE_LOST: '"Wake up! The base has fallen. We\'re stopping."',
	Wake.ROAD_CLOSED: '"Wake up! They\'ve taken the pass ahead."',
	Wake.AMBUSH_CONTACT: '"Wake up! Enemy patrol on the road!"',
	Wake.CONVOY_HALTED: '"Wake up! Traffic is stopped ahead."',
	Wake.FRIENDLY_SPOTTED: '"Friendly convoy ahead."',
	Wake.ENEMY_COLUMN: '"Enemy column ahead!"',
}
## While asleep, the war is looked in on this often.
const GLANCE: float = 15.0
const CONTACT_DISTANCE: float = 180.0
const VEHICLE_DISTANCE: float = 100.0

var war: War
var faction: int
var target: int
## Owner of `target` when the ride began; BASE_LOST wakes only when ownership changes.
var start_owner: int = -1
## Every grid point on the road, and the usual seconds from the start to each.
var chain: PackedInt32Array = PackedInt32Array()
var times: PackedFloat32Array = PackedFloat32Array()
var points: PackedVector2Array = PackedVector2Array()
var observe_contacts: bool = true
var contact_patrol: RoadPatrol
var contact_vehicle_id: int = -1
var ignore_vehicle_id: int = -1
## Position, in those same seconds.
var progress: float = 0.0
var _noticed: Dictionary[int, bool] = {}


## Plans a ride by road for a faction, or returns null if there is no way.
static func plan(on: War, continent: Continent, who: int, from: int, to: int) -> Passage:
	var trips: Array[SupplyNet.Trip] = on.route(who, Journey.Ride.TRUCK, from, to)
	if trips.is_empty():
		return null
	var made: Passage = Passage.new()
	made.war = on
	made.faction = who
	made.target = to
	made.start_owner = on.bases[to].faction
	var gone: float = 0.0
	for trip: SupplyNet.Trip in trips:
		for i: int in range(0 if made.chain.is_empty() else 1, trip.path.size()):
			made.chain.append(continent.land.point_at(trip.path[i]))
			made.points.append(trip.path[i])
			made.times.append(gone + trip.times[i])
		gone += trip.seconds()
	return made


func seconds_left() -> float:
	return maxf(times[-1] - progress, 0.0)


func has_arrived() -> bool:
	return seconds_left() < 1.0


## Which stretch of road it is on, and how far along it from 0 to 1.
func place() -> Vector2:
	var i: int = clampi(times.bsearch(progress, false) - 1, 0, times.size() - 2)
	return Vector2(i, clampf(inverse_lerp(times[i], times[i + 1], progress), 0.0, 1.0))


func move_to(stretch: int, share: float) -> void:
	progress = lerpf(times[stretch], times[stretch + 1], clampf(share, 0.0, 1.0))


## Sleeps for a while, or until arrival if that comes first. Returns why you woke.
# gdlint: disable=max-returns
func sleep(seconds: float) -> Wake:
	var wake_at: float = war.now + seconds
	contact_patrol = null
	contact_vehicle_id = -1
	if _own_transport_halted():
		return Wake.CONVOY_HALTED
	while true:
		var before: Vector2 = position()
		var step: float = minf(minf(GLANCE, wake_at - war.now), seconds_left())
		war.advance(war.now + step)
		progress += step
		if war.bases[target].faction != start_owner:
			return Wake.BASE_LOST
		if _own_transport_halted():
			return Wake.CONVOY_HALTED
		if seconds_left() < 1.0:
			progress = times[-1]
			return Wake.ARRIVED
		if war.route(faction, Journey.Ride.TRUCK, faction, target).is_empty():
			return Wake.ROAD_CLOSED
		if observe_contacts and points.size() == times.size():
			var contact: int = _contact(before, position())
			if contact >= 0:
				return contact as Wake
		if war.now >= wake_at - 0.5:
			break
	return Wake.RESTED


# gdlint: enable=max-returns


func _own_transport_halted() -> bool:
	return (
		ignore_vehicle_id >= 0
		and ignore_vehicle_id < war.vehicles.size()
		and war.vehicles[ignore_vehicle_id].state in [War.State.LOST, War.State.REPAIR]
	)


## The road position at the current progress, in the same map coordinates as War.where().
func position() -> Vector2:
	if points.size() != times.size() or points.is_empty():
		return Vector2.INF
	var where: Vector2 = place()
	return points[int(where.x)].lerp(points[int(where.x) + 1], where.y)


func _contact(from: Vector2, to: Vector2) -> int:
	for patrol: RoadPatrol in war.road_patrols:
		if patrol.faction == faction or patrol.engaged or patrol.roster.fit_count() == 0:
			continue
		var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(patrol.at, from, to)
		if nearest.distance_to(patrol.at) <= CONTACT_DISTANCE:
			contact_patrol = patrol
			return Wake.AMBUSH_CONTACT
	for vehicle: War.Vehicle in war.vehicles:
		if (
			vehicle.mode != Journey.Ride.TRUCK
			or vehicle.id == ignore_vehicle_id
			or _noticed.has(vehicle.id)
		):
			continue
		if vehicle.state not in [War.State.MOVING, War.State.ASSAULT]:
			continue
		var at: Vector2 = war.where(vehicle)
		var nearest: Vector2 = Geometry2D.get_closest_point_to_segment(at, from, to)
		if nearest.distance_to(at) > VEHICLE_DISTANCE:
			continue
		_noticed[vehicle.id] = true
		contact_vehicle_id = vehicle.id
		if vehicle.faction != faction:
			return Wake.ENEMY_COLUMN
		return Wake.FRIENDLY_SPOTTED
	return -1


## Day and time of the war's clock.
func clock() -> String:
	var minutes: int = int(war.now / 60.0) + 6 * 60
	@warning_ignore("integer_division")
	return "Day %d  %02d:%02d" % [minutes / 1440 + 1, minutes / 60 % 24, minutes % 60]
