class_name Intel
extends RefCounted
## Stage 8: Not Knowing (fog of war and imperfect information).
## Tracks spotted node/force reports per faction with staleness decay and uncertain strength
## estimates. Used by Stage 7 tournament reruns to measure how fog shifts win rates.

const REPORT_HALF_LIFE_HOURS: float = 18.0
const MIN_CONFIDENCE: float = 0.15


class Report:
	extends RefCounted
	var node: int
	var faction: int
	var estimated_strength: int
	var observed_at: float
	var confidence: float = 1.0


var _reports: Dictionary[int, Report] = {}


## Records a fresh observation of `node`, scaled by the observer's recon skill.
func observe(
	node: int,
	true_faction: int,
	true_strength: int,
	now: float,
	recon_skill: float,
	rng: RandomNumberGenerator
) -> void:
	var r: Report = Report.new()
	r.node = node
	r.faction = true_faction
	var error_band: float = clampf(0.35 / maxf(recon_skill, 0.5), 0.08, 0.5)
	var factor: float = rng.randf_range(1.0 - error_band, 1.0 + error_band)
	r.estimated_strength = maxi(int(round(float(true_strength) * factor)), 0)
	r.observed_at = now
	r.confidence = clampf(0.75 * recon_skill, 0.4, 1.0)
	_reports[node] = r


## Returns the report for `node` with confidence decayed by age, or null if unknown/stale.
func get_report(node: int, now: float) -> Report:
	if not _reports.has(node):
		return null
	var r: Report = _reports[node]
	var age_hours: float = maxf((now - r.observed_at) / 3600.0, 0.0)
	var decayed: float = r.confidence * pow(0.5, age_hours / REPORT_HALF_LIFE_HOURS)
	if decayed < MIN_CONFIDENCE:
		return null
	var out: Report = Report.new()
	out.node = r.node
	out.faction = r.faction
	out.estimated_strength = r.estimated_strength
	out.observed_at = r.observed_at
	out.confidence = decayed
	return out


func knows(node: int, now: float) -> bool:
	return get_report(node, now) != null


func clear() -> void:
	_reports.clear()
