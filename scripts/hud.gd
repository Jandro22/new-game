class_name Hud
extends CanvasLayer
## Crosshair, ammo, speed and a readout of the last bullet to land.

const OUTCOMES: Dictionary[Penetration.Outcome, String] = {
	Penetration.Outcome.STOPPED: "stopped",
	Penetration.Outcome.PENETRATED: "went through",
	Penetration.Outcome.RICOCHET: "ricochet",
}
const HELP: String = (
	"Click to capture mouse, Esc to release\n"
	+ "WASD move   Shift sprint   Space jump\n"
	+ "Ctrl/C crouch (while sprinting: slide)\n"
	+ "Left fire   Right aim   R reload\n"
	+ "F1 next area: skirmish, test range, truck ride"
)

var _player: Player
var _ammo: Label
var _speed: Label
var _hit: Label
var _health: Label
var _crosshair: Control = Control.new()
var _hit_left: float = 0.0


func setup(player: Player, projectiles: ProjectileWorld) -> void:
	_player = player
	projectiles.impacted.connect(_on_impact)


func _ready() -> void:
	_label("Help", Control.PRESET_TOP_LEFT, HELP, 15)
	_ammo = _label("Ammo", Control.PRESET_BOTTOM_RIGHT, "", 32)
	_speed = _label("Speed", Control.PRESET_BOTTOM_LEFT, "", 18)
	_hit = _label("LastHit", Control.PRESET_CENTER_TOP, "", 18)
	_health = _label("Health", Control.PRESET_CENTER_BOTTOM, "", 28)
	_crosshair.name = "Crosshair"
	_crosshair.set_anchors_preset(Control.PRESET_CENTER)
	_crosshair.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair.draw.connect(_draw_crosshair)
	add_child(_crosshair)


func _process(delta: float) -> void:
	if _player == null:
		return
	var weapon: Weapon = _player.weapon
	var rounds: String = "%d / %d" % [weapon.ammo, weapon.magazine_size]
	if weapon.spares >= 0:
		rounds = "%d   %d mags" % [weapon.ammo, weapon.spares]
	_ammo.text = "Reloading" if weapon.reload_left > 0.0 else rounds
	var stance: String = "slide" if _player.sliding else ("crouch" if _player.crouched else "")
	_speed.text = "%.1f m/s  %s" % [_player.horizontal_speed(), stance]
	_health.text = "%.0f" % _player.health if _player.is_alive() else "You are down"
	_health.modulate = Color.WHITE.lerp(Color.RED, 1.0 - _player.health / Player.MAX_HEALTH)
	_hit_left -= delta
	_hit.visible = _hit_left > 0.0
	_crosshair.visible = not _player.aiming


func _on_impact(hit: ProjectileWorld.Impact) -> void:
	# Only your own rounds are reported.
	if hit.shooter != _player.get_rid():
		return
	var text: String = "%.0f m   %.3f s   %.0f m/s" % [hit.distance, hit.flight_time, hit.speed]
	var part: SoldierPart = hit.collider as SoldierPart
	var what: String = OUTCOMES[hit.outcome]
	if part != null:
		var layer: String = " armor" if hit.armored else ""
		what = "%s%s: %s, %.0f damage" % [part.name, layer, what, hit.damage]
		if hit.killed:
			what += ", KILLED"
	_hit.text = text + "\n" + what
	_hit_left = 2.5


func _draw_crosshair() -> void:
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_crosshair.draw_line(direction * 5.0, direction * 11.0, Color(1.0, 1.0, 1.0, 0.85), 2.0)


func _label(node_name: String, preset: Control.LayoutPreset, text: String, size: int) -> Label:
	var label: Label = Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.name = node_name
	label.text = text
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	label.add_theme_constant_override(&"outline_size", 4)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 16)
	# Grow away from the screen edge as the text changes.
	if label.anchor_left == 1.0:
		label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	elif label.anchor_left == 0.5:
		label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	if label.anchor_top == 1.0:
		label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(label)
	return label
