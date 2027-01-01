class_name DistantRifleFit
extends RefCounted
## Empirical probability of a damaging enemy hit per fired bot round.
## Sample sizes and scope are in docs/bot-core.md.

## No hit was measured past the last bound, so the far band falls off with the area a target
## subtends from this range. It is an extrapolation, not a measurement.
const FAR_ANCHOR: float = 45.0
const BOUNDS: Array[float] = [18.0, 34.0, 55.0]
const TRAINING_SHOTS: Array[int] = [62, 657, 784, 12310]
const TRAINING_HITS: Array[int] = [5, 12, 21, 0]


static func band(distance: float) -> int:
	for index: int in BOUNDS.size():
		if distance < BOUNDS[index]:
			return index
	return BOUNDS.size()


static func probability(distance: float) -> float:
	var index: int = band(distance)
	if index == BOUNDS.size():
		var near: float = probability(BOUNDS[index - 1] - 0.1)
		return near * pow(FAR_ANCHOR / distance, 2.0)
	return (float(TRAINING_HITS[index]) + 0.5) / (float(TRAINING_SHOTS[index]) + 1.0)
