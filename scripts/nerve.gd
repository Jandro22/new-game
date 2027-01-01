class_name Nerve
extends RefCounted
## What fear does to one soldier: how suppressed they are, and whether they still stand. Suppression
## runs from 0 to 1 in two parts, a flinch that passes in seconds and stress that lingers.

enum Temper { FIGHTER, FOLLOWER, SHIRKER }

## By temper: the share of soldiers, their nerve, and how often they come up to fight.
const SHARES: Array[float] = [0.15, 0.7, 0.15]
const NERVE: Array[float] = [1.0, 0.6, 0.25]
const EAGERNESS: Array[float] = [1.0, 0.6, 0.15]
## Rounds passing farther off than this go unnoticed.
const RADIUS: float = 2.5
## Muzzle energy of the rifle round that suppression is scaled from, in joules.
const ROUND_ENERGY: float = 1445.0
## Suppression one such round adds if it all but parts the hair.
const HIT: float = 0.35
const FLINCH_SHARE: float = 0.7
const FLINCH_TIME: float = 3.0
const STRESS_TIME: float = 30.0
## How long losses weigh, and how long they still count as sudden.
const LOSS_TIME: float = 90.0
const RUSH_TIME: float = 12.0
## At this morale or above there is no risk of breaking.
const SAFE: float = 0.3
## Chance of breaking at a shock, for each point of morale below safe.
const SHOCK_RISK: float = 1.5
## Chance a second of breaking without a shock, for each point of morale below nothing.
const STEADY_RISK: float = 0.2
## Quiet needed before a broken soldier comes back.
const RALLY_TIME: float = 10.0
const CALM: float = 0.2

var temper: Temper = Temper.FOLLOWER
var flinch: float = 0.0
var stress: float = 0.0
## Share of the squad lost, fading slowly and quickly.
var lost: float = 0.0
var rush: float = 0.0
## Added nerve from someone steady nearby.
var heart: float = 0.0
var broken: bool = false
var surrendered: bool = false
var low_supply: bool = false
var encircled: bool = false

var _shocked: bool = false
var _calm_for: float = 0.0


static func draw_temper(roll: float) -> Temper:
	if roll < SHARES[Temper.FIGHTER]:
		return Temper.FIGHTER
	return Temper.FOLLOWER if roll < 1.0 - SHARES[Temper.SHIRKER] else Temper.SHIRKER


func suppression() -> float:
	return flinch + stress


func courage() -> float:
	return minf(NERVE[temper] + heart, 1.0)


func eagerness() -> float:
	return minf(EAGERNESS[temper] + heart, 1.0)


func is_pinned() -> bool:
	return suppression() > 0.45 + 0.3 * courage()


func morale() -> float:
	var supply_penalty: float = 0.25 if low_supply else 0.0
	var flank_penalty: float = 0.35 if encircled else 0.0
	return (
		courage() - 0.6 * lost - 0.5 * rush - 0.3 * suppression() - supply_penalty - flank_penalty
	)


## A round or fragment passing `distance` metres away. It saturates rather than piling up.
func near_miss(distance: float, energy: float) -> void:
	var hit: float = HIT * sqrt(energy / ROUND_ENERGY) * maxf(1.0 - distance / RADIUS, 0.0)
	if hit <= 0.0:
		return
	var was_pinned: bool = is_pinned()
	var total: float = suppression()
	var added: float = (1.0 - total) * (1.0 - exp(-hit))
	flinch += added * FLINCH_SHARE
	stress += added * (1.0 - FLINCH_SHARE)
	_shocked = _shocked or (is_pinned() and not was_pinned)


## Hearing a subsonic shell whistle overhead before impact. Distinct from a bullet near miss:
## it adds modest anticipatory stress so the soldier braces or ducks without faking a close shot.
func hear_shell(intensity: float = 0.25) -> void:
	var added: float = (1.0 - suppression()) * clampf(intensity, 0.0, 0.5)
	flinch += added * 0.6
	stress += added * 0.4


## Someone in the squad went down. `share` is their part of it.
func casualty(share: float) -> void:
	lost = minf(lost + share, 1.0)
	rush = minf(rush + share, 1.0)
	_shocked = true


func tick(delta: float) -> void:
	flinch *= exp(-delta / FLINCH_TIME)
	stress *= exp(-delta / STRESS_TIME)
	lost *= exp(-delta / LOSS_TIME)
	rush *= exp(-delta / RUSH_TIME)
	if not broken:
		return
	# The timid never feel wholly safe, so they come back on most of their own nerve.
	var calm: bool = suppression() < CALM and morale() >= minf(SAFE, 0.7 * courage())
	_calm_for = _calm_for + delta if calm else 0.0
	if _calm_for >= RALLY_TIME:
		broken = false


## True at the moment the soldier gives way. Dice are thrown at shocks, and otherwise only when
## things are desperate, so a bruised squad in quiet cover does not drift into running.
func breaks(rng: RandomNumberGenerator, delta: float) -> bool:
	var shocked: bool = _shocked
	_shocked = false
	if broken:
		return false
	var now: float = morale()
	var risk: float = 0.0
	if shocked:
		risk = clampf((SAFE - now) * SHOCK_RISK, 0.0, 0.9)
	elif now < 0.0:
		risk = 1.0 - exp(now * STEADY_RISK * delta)
	if risk <= 0.0 or rng.randf() >= risk:
		return false
	broken = true
	_calm_for = 0.0
	if encircled or (low_supply and now < -0.5):
		surrendered = true
	return true
