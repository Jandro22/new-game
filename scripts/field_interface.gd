class_name FieldInterface
extends RefCounted
## The look shared by everything drawn over the world: condensed type, cool white, thin lines.

const TEXT: Color = Color("#eef7ff")
const MUTED: Color = Color("#a9bdca")
const ACCENT: Color = Color("#6fd0ff")
const ALERT: Color = Color("#ff8f5a")
const SHADE: Color = Color(0.02, 0.05, 0.08, 0.5)

static var _font: SystemFont


static func font() -> Font:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = PackedStringArray(["Bahnschrift", "Roboto Condensed", "Arial Narrow"])
		_font.font_weight = 600
		_font.font_stretch = 87
	return _font


## Text drawn by hand, with the dark rim that keeps it readable against sky and sand.
static func write(
	on: CanvasItem,
	at: Vector2,
	text: String,
	size: int,
	color: Color = TEXT,
	align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT
) -> void:
	var width: float = font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var from: Vector2 = at
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		from.x -= width * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		from.x -= width
	var rim := Color(0.0, 0.02, 0.04, 0.55 * color.a)
	on.draw_string_outline(font(), from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 4, rim)
	on.draw_string(font(), from, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


static func card(solid: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.025, 0.05, 0.075, 0.95) if solid else SHADE
	style.border_color = Color(ACCENT, 0.8)
	style.border_width_left = 2
	style.set_content_margin_all(10.0)
	return style


static func panel(parent: Node, anchor: Control.LayoutPreset, node_name: String) -> VBoxContainer:
	var frame := PanelContainer.new()
	frame.name = node_name
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_theme_stylebox_override(&"panel", card())
	frame.set_anchors_and_offsets_preset(anchor, Control.PRESET_MODE_MINSIZE, 16)
	if frame.anchor_left == 1.0:
		frame.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	elif frame.anchor_left == 0.5:
		frame.grow_horizontal = Control.GROW_DIRECTION_BOTH
	if frame.anchor_top == 1.0:
		frame.grow_vertical = Control.GROW_DIRECTION_BEGIN
	elif frame.anchor_top == 0.5:
		frame.grow_vertical = Control.GROW_DIRECTION_BOTH
	parent.add_child(frame)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override(&"separation", 2)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(rows)
	return rows


static func label(parent: Node, content: String, size: int, color: Color = TEXT) -> Label:
	var node := Label.new()
	node.text = content
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_font_override(&"font", font())
	node.add_theme_font_size_override(&"font_size", size)
	node.add_theme_color_override(&"font_color", color)
	node.add_theme_color_override(&"font_outline_color", Color(0.0, 0.02, 0.04, 0.6))
	node.add_theme_constant_override(&"outline_size", 4)
	parent.add_child(node)
	return node


static func bar(parent: Node, color: Color) -> ProgressBar:
	var node := ProgressBar.new()
	node.max_value = 1.0
	node.show_percentage = false
	node.custom_minimum_size.y = 4.0
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for name: String in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = color if name == "fill" else Color(1.0, 1.0, 1.0, 0.18)
		node.add_theme_stylebox_override(name, style)
	parent.add_child(node)
	return node
