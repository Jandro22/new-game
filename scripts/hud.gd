class_name Hud
extends CanvasLayer
## What the player feels and carries: compass, vitals, ammunition and hits. Drawn by hand, no boxes.
## Ballistics diagnostics are for the test range.

const HELP: String = (
	"WASD Move   Shift Sprint   Space Jump   V Vault\n"
	+ "Ctrl / C Crouch / sprint-dive   Z Prone   Q / E Lean   Alt Free-look\n"
	+ "H Hold to dress wound\n"
	+ "LMB Fire   RMB Aim   R Reload / clear jam   G Grenade   4 Smoke\n"
	+ "2 Sidearm   X Sight   [ ] Zero   N Change primary (at spawn)\n"
)
## Half the arc the compass strip shows, and its width in pixels.
const COMPASS_ARC: float = deg_to_rad(75.0)
const COMPASS_WIDTH: float = 420.0
const HIT_TIME: float = 0.25
const HARM_TIME: float = 1.4
const POINTS: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

var diagnostics: bool = false
var campaign_controls: bool = false
var _player: Player
var _vitals: Control = Control.new()
var _help: Label
var _hit: Label
var _crosshair: Control = Control.new()
var _hit_left: float = 0.0
var _marker_left: float = 0.0
var _killed: bool = false
var _harm_left: float = 0.0
var _harm_from: Vector3


## How far along the strip, from its middle, a compass bearing falls; NAN when outside it.
static func compass_offset(bearing: float, heading: float) -> float:
	var apart: float = angle_difference(heading, bearing)
	if absf(apart) > COMPASS_ARC:
		return NAN
	return apart / COMPASS_ARC * COMPASS_WIDTH * 0.5


## Clockwise from north (-Z) to a direction over the ground.
static func bearing_of(direction: Vector3) -> float:
	return atan2(direction.x, -direction.z)


func setup(player: Player, projectiles: ProjectileWorld) -> void:
	_player = player
	projectiles.impacted.connect(_on_impact)


func _ready() -> void:
	_vitals.name = "Vitals"
	_vitals.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vitals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vitals.draw.connect(_draw_vitals)
	add_child(_vitals)
	var controls: VBoxContainer = FieldInterface.panel(self, Control.PRESET_TOP_LEFT, "Controls")
	var guide: String = "F1 Controls   ·   F2 Map" if campaign_controls else "F1 Controls"
	FieldInterface.label(controls, guide, 13, FieldInterface.MUTED)
	var binds: String = HELP.strip_edges()
	if campaign_controls:
		binds += "\nF Board / Dismount   J Change seat   T Sleep"
		binds += "\nF2 Campaign map   B Orders   F5 Save   F9 Load"
	_help = FieldInterface.label(controls, binds, 15)
	_help.hide()
	var telemetry: VBoxContainer = FieldInterface.panel(self, Control.PRESET_CENTER_TOP, "Impact")
	_hit = FieldInterface.label(telemetry, "", 14)
	(telemetry.get_parent() as Control).offset_top = 150.0
	telemetry.get_parent().hide()
	_crosshair.name = "Crosshair"
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.draw.connect(_draw_crosshair)
	add_child(_crosshair)


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F1:
		_help.visible = not _help.visible
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _player == null:
		return
	_crosshair.visible = (
		_player.is_alive()
		and _player.hands_free
		and not _player.aiming
		and not _player.condition.treating
	)
	_hit_left -= delta
	_marker_left -= delta
	_harm_left -= delta
	_hit.get_parent().get_parent().visible = _hit_left > 0.0
	_vitals.queue_redraw()


func _on_impact(hit: ProjectileWorld.Impact) -> void:
	if hit.collider == _player:
		_harm_left = HARM_TIME
		_harm_from = hit.round.origin
		return
	if hit.shooter != _player.get_rid():
		return
	var part: SoldierPart = hit.collider as SoldierPart
	if part != null:
		_marker_left = HIT_TIME * (2.0 if hit.killed else 1.0)
		_killed = hit.killed
	if not diagnostics:
		return
	var outcome: String = ["Stopped", "Penetrated", "Ricochet"][hit.outcome]
	if part != null:
		outcome += (
			"   %s%s   %.0f damage" % [part.name, " armor" if hit.armored else "", hit.damage]
		)
	if hit.killed:
		outcome += "   Killed"
	_hit.text = (
		"%.0f m   %.3f s   %.0f m/s\n%s" % [hit.distance, hit.flight_time, hit.speed, outcome]
	)
	_hit_left = 2.5


func _draw_vitals() -> void:
	var camera: Camera3D = _vitals.get_viewport().get_camera_3d()
	if _player == null or camera == null:
		return
	var size: Vector2 = _vitals.size
	var heading: float = bearing_of(-camera.global_basis.z)
	_draw_compass(size, heading)
	_draw_condition(size)
	if _player.is_alive() and _player.hands_free:
		_draw_weapon(size)
	if _marker_left > 0.0:
		var color: Color = FieldInterface.ALERT if _killed else Color.WHITE
		for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var from: Vector2 = size * 0.5 + corner * 7.0
			_vitals.draw_line(from, from + corner * 8.0, color, 2.0, true)
	if _harm_left > 0.0:
		var toward: float = angle_difference(
			heading, bearing_of(_harm_from - _player.global_position)
		)
		var red := Color(1.0, 0.25, 0.18, minf(_harm_left, 1.0))
		var at: float = toward - PI * 0.5
		_vitals.draw_arc(size * 0.5, 120.0, at - 0.35, at + 0.35, 20, red, 7.0, true)


func _draw_compass(size: Vector2, heading: float) -> void:
	var middle := Vector2(size.x * 0.5, 22.0)
	var half: float = COMPASS_WIDTH * 0.5
	_vitals.draw_line(
		middle + Vector2(-half, 8), middle + Vector2(half, 8), Color(1, 1, 1, 0.35), 1.0
	)
	for step: int in 24:
		var x: float = compass_offset(step * TAU / 24.0, heading)
		if is_nan(x):
			continue
		var fade: float = 1.0 - pow(absf(x) / half, 3.0)
		var color := Color(FieldInterface.TEXT, fade)
		var at: Vector2 = middle + Vector2(x, 0)
		if step % 3 == 0:
			var main: bool = step % 6 == 0
			var point: String = POINTS[int(step / 3.0)]
			FieldInterface.write(
				_vitals, at, point, 17 if main else 13, color, HORIZONTAL_ALIGNMENT_CENTER
			)
		else:
			_vitals.draw_line(at + Vector2(0, 1), at + Vector2(0, 7), color, 1.0)
	_vitals.draw_colored_polygon(
		PackedVector2Array(
			[middle + Vector2(-5, 16), middle + Vector2(0, 10), middle + Vector2(5, 16)]
		),
		FieldInterface.ACCENT
	)


func _draw_weapon(size: Vector2) -> void:
	var weapon: Weapon = _player.weapon
	var condition: InfantryCondition = _player.condition
	var right: float = size.x - 34.0
	var base: float = size.y - 74.0
	var spare: String = "∞" if weapon.spares < 0 else str(weapon.spares)
	var low: bool = weapon.ammo <= weapon.magazine_size / 4.0
	var stopped: String = (
		"JAMMED - R" if weapon.jammed else ("OVERHEATED" if weapon.overheated else "")
	)
	if weapon.reload_left > 0.0 or stopped != "":
		FieldInterface.write(
			_vitals,
			Vector2(right, base),
			(
				"CLEARING"
				if weapon.jammed and weapon.reload_left > 0.0
				else ("RELOADING" if weapon.reload_left > 0.0 else stopped)
			),
			30,
			FieldInterface.ACCENT,
			HORIZONTAL_ALIGNMENT_RIGHT
		)
	else:
		var color: Color = FieldInterface.ALERT if low else FieldInterface.TEXT
		FieldInterface.write(
			_vitals,
			Vector2(right - 62, base),
			"%02d" % weapon.ammo,
			54,
			color,
			HORIZONTAL_ALIGNMENT_RIGHT
		)
		FieldInterface.write(
			_vitals, Vector2(right - 52, base), "/ %s" % spare, 24, FieldInterface.MUTED
		)
	FieldInterface.write(
		_vitals,
		Vector2(right, base - 52),
		(
			"GRENADE %d   SMOKE %d   DRESSING %d"
			% [condition.grenades, condition.smokes, condition.dressings]
		),
		14,
		FieldInterface.MUTED,
		HORIZONTAL_ALIGNMENT_RIGHT
	)
	var sights: String = "%s   ZERO %dm" % [weapon.title(), int(weapon.zero_distance)]
	if _player.braced:
		sights += "   RESTED"
	if weapon.heat > 0.6:
		sights += "   HOT"
	FieldInterface.write(
		_vitals,
		Vector2(right, base - 72),
		sights,
		14,
		FieldInterface.MUTED,
		HORIZONTAL_ALIGNMENT_RIGHT
	)


func _draw_condition(size: Vector2) -> void:
	var condition: InfantryCondition = _player.condition
	var right: float = size.x - 34.0
	var base: float = size.y - 46.0
	var health: float = clampf(_player.health / Player.MAX_HEALTH, 0.0, 1.0)
	# Health in ten blocks, stamina as a hairline under them.
	for block: int in 10:
		var from := Vector2(right - 219 + block * 22, base)
		var full: float = clampf(health * 10.0 - block, 0.0, 1.0)
		var color: Color = FieldInterface.ALERT if health < 0.35 else FieldInterface.ACCENT
		_vitals.draw_rect(Rect2(from, Vector2(19, 8)), Color(1, 1, 1, 0.16))
		_vitals.draw_rect(Rect2(from, Vector2(19 * full, 8)), color)
	_vitals.draw_rect(
		Rect2(right - 219, base + 12, 217 * condition.stamina, 2), Color(1, 1, 1, 0.75)
	)
	var note: String = "%s  %.1f KG" % [_stance(), _player.carried_kg()]
	FieldInterface.write(
		_vitals,
		Vector2(right, base + 31),
		note,
		14,
		FieldInterface.MUTED,
		HORIZONTAL_ALIGNMENT_RIGHT
	)
	var warning: String = _warning()
	if not warning.is_empty():
		FieldInterface.write(
			_vitals,
			Vector2(size.x * 0.5, size.y - 170.0),
			warning.to_upper(),
			20,
			FieldInterface.ALERT,
			HORIZONTAL_ALIGNMENT_CENTER
		)


func _stance() -> String:
	if not _player.is_alive():
		return "INCAPACITATED"
	if _player.seat != null:
		return "SEATED" if _player.hands_free else "DRIVING"
	if _player.sliding:
		return "DIVING"
	if _player.prone:
		return "PRONE"
	return "CROUCHED" if _player.crouched else "STANDING"


func _warning() -> String:
	var condition: InfantryCondition = _player.condition
	if not _player.is_alive():
		return "F3 Deploy replacement" if _player.no_respawn else "Awaiting respawn"
	if condition.bleeding <= 0.0:
		return ""
	if condition.treating:
		return "Applying dressing…"
	var todo: String = "Hold H" if condition.dressings else "Bleeding"
	return "%s wound · %s" % [condition.last_wound, todo]


func _draw_crosshair() -> void:
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_crosshair.draw_line(direction * 5.0, direction * 10.0, Color(1.0, 1.0, 1.0, 0.85), 1.5)
