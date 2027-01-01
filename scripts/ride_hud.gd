class_name RideHud
extends CanvasLayer
## The clock, the road ahead, and the choice of when to be woken.

signal sleep_chosen(seconds: float)
signal road_choice(chosen: int)

## Hours offered, then "until we arrive".
const LONGEST: int = 12

var hours: int = 0
var choosing: bool = false
var road_decision: bool = false
var road_option: int = 0
var radio: Radio = Radio.new()

var _status: Label = _make_label(16)
var _prompt: Label = _make_label(24)
var _dark: ColorRect = ColorRect.new()
var _keys: Label


func _ready() -> void:
	_dark.name = "Dark"
	_dark.color = Color(0.0, 0.0, 0.0, 0.0)
	_dark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dark.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_dark)
	var status: VBoxContainer = FieldInterface.panel(self, Control.PRESET_TOP_RIGHT, "Journey")
	FieldInterface.label(status, "Journey", 14, FieldInterface.ACCENT)
	status.add_child(_status)
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_status.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	var sleep: VBoxContainer = FieldInterface.panel(self, Control.PRESET_CENTER, "Sleep")
	sleep.add_child(_prompt)
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(radio)
	_prompt.get_parent().get_parent().hide()
	_keys = FieldInterface.label(
		status,
		"F Dismount   ·   J Seat   ·   Ctrl Crouch   ·   T Sleep   ·   Hold B Binoculars",
		12,
		FieldInterface.MUTED
	)


## Off the truck only the clock and the destination matter.
func show_status(text: String, aboard: bool = true) -> void:
	_status.text = text
	_keys.visible = aboard


func set_dark(amount: float) -> void:
	_dark.color.a = amount


func choose_sleep() -> void:
	choosing = true
	road_decision = false
	hours = 0
	_show_choice()


func choose_road() -> void:
	if choosing:
		return
	choosing = true
	road_decision = true
	road_option = 0
	_show_choice()


func _unhandled_input(event: InputEvent) -> void:
	if not choosing:
		return
	if road_decision:
		_road_input(event)
		return
	if event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"move_forward"):
		hours = posmod(hours + 1, LONGEST + 1)
	elif event.is_action_pressed(&"ui_down") or event.is_action_pressed(&"move_back"):
		hours = posmod(hours - 1, LONGEST + 1)
	elif event.is_action_pressed(&"ui_accept"):
		_close()
		sleep_chosen.emit(INF if hours == 0 else hours * 3600.0)
	elif event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"sleep"):
		_close()
	else:
		return
	get_viewport().set_input_as_handled()
	_show_choice()


func _road_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_up") or event.is_action_pressed(&"move_forward"):
		road_option = posmod(road_option - 1, 3)
	elif event.is_action_pressed(&"ui_down") or event.is_action_pressed(&"move_back"):
		road_option = posmod(road_option + 1, 3)
	elif event.is_action_pressed(&"ui_accept"):
		_close()
		road_choice.emit(road_option)
	elif event.is_action_pressed(&"ui_cancel"):
		_close()
		road_choice.emit(0)
	else:
		return
	get_viewport().set_input_as_handled()
	_show_choice()


func _close() -> void:
	choosing = false
	_prompt.get_parent().get_parent().hide()


func _show_choice() -> void:
	_prompt.get_parent().get_parent().visible = choosing
	if road_decision:
		var options: Array[String] = ["Continue", "Take the wheel to turn back", "Dismount"]
		_prompt.text = "Road ahead: %s\n\nW / S to choose, Enter to confirm" % options[road_option]
		return
	var choice: String = (
		"Wake me when we get there"
		if hours == 0
		else "Wake me in %d hour%s" % [hours, "" if hours == 1 else "s"]
	)
	_prompt.text = "%s\n\nW / S to change, Enter to sleep, T to stay awake" % choice


static func _make_label(size: int) -> Label:
	var label: Label = Label.new()
	label.add_theme_font_override(&"font", FieldInterface.font())
	label.add_theme_font_size_override(&"font_size", size)
	label.add_theme_color_override(&"font_outline_color", Color.BLACK)
	label.add_theme_constant_override(&"outline_size", 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
