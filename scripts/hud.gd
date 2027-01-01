class_name Hud
extends CanvasLayer
## Infantry status and contextual controls. Ballistics diagnostics are for the test range.

const HELP: String = (
	"WASD Move   Shift Sprint   Space Jump   V Vault\n"
	+ "Ctrl / C Crouch   Z Prone   H Hold to dress wound\n"
	+ "LMB Fire   RMB Aim   R Reload   G Grenade\n"
)

var diagnostics: bool = false
var campaign_controls: bool = false
var _player: Player
var _ammo: Label
var _reserve: Label
var _stance: Label
var _condition: Label
var _stamina: ProgressBar
var _health: ProgressBar
var _help: Label
var _hit: Label
var _arms_panel: Control
var _crosshair: Control = Control.new()
var _hit_left: float = 0.0


func setup(player: Player, projectiles: ProjectileWorld) -> void:
	_player = player
	projectiles.impacted.connect(_on_impact)


func _ready() -> void:
	var body: VBoxContainer = FieldInterface.panel(self, Control.PRESET_BOTTOM_LEFT, "Condition")
	body.custom_minimum_size.x = 175.0
	_stance = FieldInterface.label(body, "", 17, FieldInterface.ACCENT)
	FieldInterface.label(body, "Health", 12, FieldInterface.MUTED)
	_health = FieldInterface.bar(body, Color("#d68b79"))
	FieldInterface.label(body, "Stamina", 12, FieldInterface.MUTED)
	_stamina = FieldInterface.bar(body, Color("#bace90"))
	_condition = FieldInterface.label(body, "", 13)
	var arms: VBoxContainer = FieldInterface.panel(self, Control.PRESET_BOTTOM_RIGHT, "Weapon")
	arms.custom_minimum_size.x = 134.0
	_arms_panel = arms.get_parent() as Control
	_ammo = FieldInterface.label(arms, "", 29, FieldInterface.ACCENT)
	_reserve = FieldInterface.label(arms, "", 13, FieldInterface.MUTED)
	var controls: VBoxContainer = FieldInterface.panel(self, Control.PRESET_TOP_LEFT, "Controls")
	var guide: String = "F1 Controls   ·   F2 Map" if campaign_controls else "F1 Controls"
	FieldInterface.label(controls, guide, 13, FieldInterface.ACCENT)
	var binds: String = HELP.strip_edges()
	if campaign_controls:
		binds += "\nE Board / Dismount   F Change seat   T Sleep"
		binds += "\nF2 Campaign map   B Orders   F5 Save   F9 Load"
	_help = FieldInterface.label(controls, binds, 14)
	_help.hide()
	var telemetry: VBoxContainer = FieldInterface.panel(self, Control.PRESET_CENTER_TOP, "Impact")
	_hit = FieldInterface.label(telemetry, "", 14)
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
	var weapon: Weapon = _player.weapon
	var condition: InfantryCondition = _player.condition
	_ammo.text = (
		"Reloading"
		if weapon.reload_left > 0.0
		else "%02d / %02d" % [weapon.ammo, weapon.magazine_size]
	)
	var mags: String = "∞" if weapon.spares < 0 else str(weapon.spares)
	_reserve.text = "%s mags   ·   %d grenades" % [mags, condition.grenades]
	var stance: String = "Standing"
	if _player.seat != null:
		stance = "Seated" if _player.hands_free else "Driving"
	elif _player.prone:
		stance = "Prone"
	elif _player.sliding:
		stance = "Sliding"
	elif _player.crouched:
		stance = "Crouched"
	_stance.text = "%s   %.1f kg" % [stance, _player.carried_kg()]
	_health.value = _player.health / Player.MAX_HEALTH
	_stamina.value = condition.stamina
	_condition.text = "%d field dressings" % condition.dressings
	if not _player.is_alive():
		_stance.text = "Incapacitated"
		_condition.text = "F3 Deploy replacement" if _player.no_respawn else "Awaiting respawn"
	elif condition.bleeding > 0.0:
		_condition.text = (
			"Applying dressing…"
			if condition.treating
			else (
				"%s wound · %s"
				% [condition.last_wound, "Hold H" if condition.dressings else "Bleeding"]
			)
		)
	elif not condition.last_wound.is_empty():
		_condition.text = "%s wound · dressed" % condition.last_wound
	_condition.modulate = FieldInterface.ALERT if condition.bleeding > 0.0 else Color.WHITE
	_arms_panel.visible = _player.is_alive() and _player.hands_free
	_crosshair.visible = _arms_panel.visible and not _player.aiming and not condition.treating
	_hit_left -= delta
	_hit.get_parent().get_parent().visible = _hit_left > 0.0


func _on_impact(hit: ProjectileWorld.Impact) -> void:
	if not diagnostics or hit.shooter != _player.get_rid():
		return
	var outcome: String = ["Stopped", "Penetrated", "Ricochet"][hit.outcome]
	var part: SoldierPart = hit.collider as SoldierPart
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


func _draw_crosshair() -> void:
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_crosshair.draw_line(direction * 5.0, direction * 10.0, Color(1.0, 1.0, 1.0, 0.85), 1.5)
