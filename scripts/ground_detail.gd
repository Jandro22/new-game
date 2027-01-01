class_name GroundDetail
extends RefCounted
## The small shape of the land, too fine for the continent's grid: swales, rills, ledges, roadside
## ditches and the benches side tracks are cut into. The same heights are drawn and collided with,
## and they are the same every time for the same place. Safe to use from threads.

## Where a ditch runs from the middle of a road, how wide to each side and how deep.
const DITCH_AT: float = 6.6
const DITCH_HALF: float = 1.5
const DITCH_DEPTH: float = 0.55

static var _swale: FastNoiseLite = _noise(11, 1.0 / 14.0)
static var _lump: FastNoiseLite = _noise(23, 1.0 / 3.5)
static var _ledge: FastNoiseLite = _noise(37, 1.0 / 9.0)
static var _patches: FastNoiseLite = _noise(53, 1.0 / 60.0)


static func _noise(seed_value: int, frequency: float) -> FastNoiseLite:
	var made := FastNoiseLite.new()
	made.seed = seed_value
	made.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	made.frequency = frequency
	made.fractal_octaves = 2
	return made


## Height to add at a place on the map. Hard steep rock breaks into ledges; elsewhere the ground
## rolls in shallow swales a prone soldier can hide in.
static func relief(at: Vector2, steep: float, hardness: float) -> float:
	# Measured over a smaller window so the noise stays exact far from the map's middle.
	var p := Vector2(fposmod(at.x, 8192.0), fposmod(at.y, 8192.0))
	var open: float = smoothstep(-0.35, 0.45, _patches.get_noise_2dv(p))
	var swale: float = -absf(_swale.get_noise_2dv(p)) * 1.3 + 0.35
	var lumps: float = _lump.get_noise_2dv(p) * 0.12
	var rocky: float = clampf(hardness * smoothstep(0.08, 0.3, steep), 0.0, 1.0)
	var broken: float = 1.0 - absf(_ledge.get_noise_2dv(p))
	var ledges: float = (snappedf(broken * broken * 2.4, 0.5) - 0.7) * rocky
	return swale * lerpf(0.35, 1.0, open) + lumps + ledges


## How deep the roadside ditch is, `away` metres from the middle of a road.
static func ditch(away: float) -> float:
	var off: float = absf(away - DITCH_AT) / DITCH_HALF
	return 0.0 if off >= 1.0 else DITCH_DEPTH * (1.0 - off * off)
