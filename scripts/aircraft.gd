class_name Aircraft
extends RefCounted
## The types the air force flies. Speeds in m/s, heights and sizes in metres.

## TRANSPORT is the war's cargo plane (War.vehicles); the rest are the air wing (AirForce).
enum Kind { TRANSPORT, FIGHTER, ATTACK, BOMBER, LIFT_HELI, GUNSHIP, DRONE }

const NAMES: Array[String] = [
	"Transport", "Fighter", "Attack jet", "Bomber", "Lift helicopter", "Gunship", "Recon drone"
]
## How many each faction has. Transports are counted by the war itself.
const WING: Array[int] = [0, 6, 6, 3, 6, 4, 6]
const SPEED: Array[float] = [150.0, 230.0, 160.0, 190.0, 65.0, 72.0, 42.0]
const HEIGHT: Array[float] = [320.0, 380.0, 180.0, 450.0, 70.0, 55.0, 260.0]
## Radius and time spent circling over a target.
const ORBIT: Array[float] = [600.0, 650.0, 420.0, 700.0, 160.0, 220.0, 350.0]
const LOITER: Array[float] = [0.0, 420.0, 360.0, 240.0, 180.0, 300.0, 1800.0]
## Width, height and length of the solid part when parked.
const BODY: Array[Vector3] = [
	Vector3(4.0, 5.0, 26.0),
	Vector3(2.4, 3.0, 15.0),
	Vector3(2.4, 3.2, 14.0),
	Vector3(3.6, 4.0, 24.0),
	Vector3(3.0, 3.8, 13.0),
	Vector3(1.8, 3.4, 12.0),
	Vector3(1.0, 1.4, 7.0),
]


static func rotary(kind: Kind) -> bool:
	return kind == Kind.LIFT_HELI or kind == Kind.GUNSHIP


## Which size of parking place it needs: "big", "small" or "pad".
static func stand(kind: Kind) -> String:
	if rotary(kind):
		return "pad"
	return "big" if kind == Kind.TRANSPORT or kind == Kind.BOMBER else "small"
