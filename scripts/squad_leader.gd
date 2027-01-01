class_name SquadLeader
extends RefCounted
## Chooses what the player's squad leader is calling for. No scene nodes.

enum Order { NONE = -1, FORM, MOVE, SUPPRESS, HOLD, PUSH, FALL_BACK }

## A new order waits this long after the last one, and a standing order is repeated after this long.
const SETTLE: float = 6.0
const REPEAT: float = 30.0
const LINES: Array[String] = [
	"Form up on me!",
	"Move up on %s!",
	"Keep their heads down!",
	"Hold %s!",
	"Push! Everyone into %s!",
	"Fall back!",
]
const CLIPS: Array[AudioStream] = [
	preload("res://audio/callouts/order_form.wav"),
	preload("res://audio/callouts/order_move.wav"),
	preload("res://audio/callouts/order_suppress.wav"),
	preload("res://audio/callouts/order_hold.wav"),
	preload("res://audio/callouts/order_push.wav"),
	preload("res://audio/callouts/fallback.wav"),
]

var order: Order = Order.NONE
var _since: float = 0.0


static func decide(
	distance: float, forming: bool, pinned: bool, broken: bool, pushing: bool
) -> Order:
	if broken:
		return Order.FALL_BACK
	if distance <= Assault.CAPTURE_RANGE:
		return Order.HOLD
	if pinned:
		return Order.SUPPRESS
	if forming:
		return Order.FORM
	return Order.PUSH if pushing else Order.MOVE


## True when the leader should say it aloud now.
func update(delta: float, wanted: Order) -> bool:
	_since += delta
	var changed: bool = wanted != order and (order == Order.NONE or _since >= SETTLE)
	if not changed and (wanted != order or _since < REPEAT):
		return false
	order = wanted
	_since = 0.0
	return true


func line(objective: String) -> String:
	if order == Order.NONE:
		return ""
	var text: String = LINES[order]
	return text % objective if "%s" in text else text
