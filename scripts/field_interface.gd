class_name FieldInterface
extends RefCounted

const TEXT: Color = Color("#e8eddf")
const MUTED: Color = Color("#b6bfac")
const ACCENT: Color = Color("#d0dea6")
const ALERT: Color = Color("#ffac94")


static func card() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.047, 0.063, 0.052, 0.94)
	style.border_color = Color("#56624f")
	style.set_border_width_all(1)
	style.border_width_top = 2
	style.set_content_margin_all(12.0)
	style.set_corner_radius_all(5)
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
	rows.add_theme_constant_override(&"separation", 4)
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(rows)
	return rows


static func label(parent: Node, content: String, size: int, color: Color = TEXT) -> Label:
	var node := Label.new()
	node.text = content
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.add_theme_font_size_override(&"font_size", size)
	node.add_theme_color_override(&"font_color", color)
	parent.add_child(node)
	return node


static func bar(parent: Node, color: Color) -> ProgressBar:
	var node := ProgressBar.new()
	node.max_value = 1.0
	node.show_percentage = false
	node.custom_minimum_size.y = 5.0
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for name: String in ["background", "fill"]:
		var style := StyleBoxFlat.new()
		style.bg_color = color if name == "fill" else Color("#343c32")
		style.set_corner_radius_all(2)
		node.add_theme_stylebox_override(name, style)
	parent.add_child(node)
	return node
