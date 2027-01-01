class_name DistantRifleFit
extends RefCounted
## Empirical probability of a damaging enemy hit per fired bot round.
## Sample sizes and scope are in docs/bot-core.md.

## The far-band estimate is measured mostly near 80 m; beyond 70 m we approximate falloff
## with target area. This distance adjustment is an extrapolation, not a separate fit.
const FAR_ANCHOR: float = 70.0
const BOUNDS: Array[float] = [18.0, 34.0, 55.0]
const TRAINING_SHOTS: Array[int] = [93, 137, 404, 637]
const TRAINING_HITS: Array[int] = [21, 16, 34, 25]


static func band(distance: float) -> int:
	for index: int in BOUNDS.size():
		if distance < BOUNDS[index]:
			return index
	return BOUNDS.size()


static func probability(distance: float) -> float:
	var index: int = band(distance)
	var fitted: float = (float(TRAINING_HITS[index]) + 0.5) / (float(TRAINING_SHOTS[index]) + 1.0)
	if index == BOUNDS.size():
		return fitted * pow(FAR_ANCHOR / maxf(distance, FAR_ANCHOR), 2.0)
	return fitted
