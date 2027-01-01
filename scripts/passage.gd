class_name Passage
extends RefCounted
## A soldier's ride to a base, on the same clock as the war. Awake, the truck moves as far as it
## really drives. Asleep, the ride goes on at the convoy's usual pace and the war runs with it.
## Nothing is skipped: whatever happens meanwhile has happened by the time you wake.

enum Wake { ARRIVED, RESTED, BASE_LOST, ROAD_CLOSED }

const WAKE_TEXT: Dictionary[Wake, String] = {
	Wake.ARRIVED: '"Wake up. We\'re here."',
	Wake.RESTED: "You wake up.",
	Wake.BASE_LOST: '"Wake up! The base has fallen. We\'re stopping."',
	Wake.ROAD_CLOSED: '"Wake up! They\'ve taken the pass ahead."',
}
## While asleep, the war is looked in on this often.
const GLANCE: float = 300.0

var war: War
var faction: int
var target: int
## Owner of `target` when the ride began; BASE_LOST wakes only when ownership changes.
var start_owner: int = -1
## Every grid point on the road, and the usual seconds from the start to each.
var chain: PackedInt32Array = PackedInt32Array()
var times: PackedFloat32Array = PackedFloat32Array()
## Position, in those same seconds.
var progress: float = 0.0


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
			made.times.append(gone + trip.times[i])
		gone += trip.seconds()
	# End rides toward enemy bases at a staging point short of the objective.
	if made.start_owner != who and made.start_owner != -1 and made.times.size() > 1:
		made.progress = maxf(made.times[-1] - 240.0, 0.0)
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
func sleep(seconds: float) -> Wake:
	var wake_at: float = war.now + seconds
	while true:
		var step: float = minf(minf(GLANCE, wake_at - war.now), seconds_left())
		war.advance(war.now + step)
		progress += step
		if war.bases[target].faction != start_owner:
			return Wake.BASE_LOST
		if seconds_left() < 1.0:
			progress = times[-1]
			return Wake.ARRIVED
		if war.route(faction, Journey.Ride.TRUCK, faction, target).is_empty():
			return Wake.ROAD_CLOSED
		if war.now >= wake_at - 0.5:
			break
	return Wake.RESTED


## Day and time of the war's clock.
func clock() -> String:
	var minutes: int = int(war.now / 60.0) + 6 * 60
	@warning_ignore("integer_division")
	return "Day %d  %02d:%02d" % [minutes / 1440 + 1, minutes / 60 % 24, minutes % 60]
