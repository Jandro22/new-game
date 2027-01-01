class_name CampaignMap
extends CanvasLayer
## The current strategic situation and road destinations, read directly from War.

signal destination_requested(node: int)

var war: War
var wing: AirForce
var _panel: PanelContainer
var _list: ItemList
var _plot: Plot
var _summary: Label
var _site_detail: Label
var _route: Button
var _selected: int = -1
var _mouse_mode: Input.MouseMode
var _until_refresh: float = 0.0


class Plot:
	extends Control

	signal site_clicked(index: int)

	var war: War
	var wing: AirForce
	var selected: int = -1
	var _points: PackedVector2Array = []

	func _draw() -> void:
		if war == null:
			return
		var origin: Vector2 = war.net.nodes[0].at
		var bounds: Rect2 = Rect2(origin, Vector2.ZERO)
		for hub: Hub in war.net.nodes:
			bounds = bounds.expand(hub.at)
		bounds = bounds.grow(15000)
		_points.clear()
		for hub: Hub in war.net.nodes:
			_points.append((hub.at - bounds.position) / bounds.size * size)
		for node: int in _points.size():
			for trip: SupplyNet.Trip in war.net.trips[Journey.Ride.TRUCK][node]:
				if trip.to > node:
					draw_line(_points[node], _points[trip.to], Color("53616a"), 1.0, true)
		for operation: Battle in war.operations.values():
			if operation.phase != Battle.Phase.RETURN:
				draw_line(
					_points[operation.from_node],
					_points[operation.node],
					Color("e69954"),
					2.0,
					true
				)
		for vehicle: War.Vehicle in war.vehicles:
			if vehicle.state in [War.State.MOVING, War.State.ASSAULT]:
				var at: Vector2 = (war.where(vehicle) - bounds.position) / bounds.size * size
				draw_circle(at, 2.0, Theatre.COLORS[vehicle.faction].lightened(0.45))
		for node: int in _points.size():
			var faction: int = war.bases[node].faction
			var tint: Color = Color("b7bcc2")
			if faction >= 0:
				tint = Theatre.COLORS[faction].lerp(Color.WHITE, 0.28)
			if node == selected:
				draw_arc(_points[node], 10.0, 0.0, TAU, 20, Color.WHITE, 2.0, true)
			draw_circle(_points[node], 5.0 if not war.is_landing(node) else 7.0, tint)
		if wing != null:
			for frame: AirForce.Airframe in wing.frames:
				if not frame.airborne:
					continue
				var here: Vector3 = AirForce.place(frame, war.now - frame.since)
				var at: Vector2 = (Vector2(here.x, here.y) - bounds.position) / bounds.size * size
				# Set off from the dot: most circle near their own field.
				_wedge(at + Vector2(8, -8), Theatre.COLORS[frame.faction].lightened(0.3))

	## An aircraft out on a sortie.
	func _wedge(at: Vector2, color: Color) -> void:
		var corners: PackedVector2Array = [
			at + Vector2(0, -5), at + Vector2(4, 4), at + Vector2(-4, 4)
		]
		draw_colored_polygon(corners, color)

	func _gui_input(event: InputEvent) -> void:
		if (
			not event is InputEventMouseButton
			or not event.pressed
			or event.button_index != MOUSE_BUTTON_LEFT
		):
			return
		var nearest: int = -1
		var radius: float = 12.0
		for index: int in _points.size():
			var distance: float = event.position.distance_to(_points[index])
			if distance < radius:
				nearest = index
				radius = distance
		if nearest >= 0:
			site_clicked.emit(nearest)
			accept_event()


func _ready() -> void:
	layer = 12
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override(&"panel", FieldInterface.card(true))
	_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel.offset_left = 22
	_panel.offset_top = 22
	_panel.offset_right = -22
	_panel.offset_bottom = -22
	add_child(_panel)
	var sections: HBoxContainer = HBoxContainer.new()
	_panel.add_child(sections)
	sections.add_theme_constant_override(&"separation", 16)
	_plot = Plot.new()
	_plot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_plot.site_clicked.connect(_select)
	sections.add_child(_plot)
	var details: VBoxContainer = VBoxContainer.new()
	details.custom_minimum_size.x = 265
	sections.add_child(details)
	FieldInterface.label(details, "Campaign map", 24, FieldInterface.ACCENT)
	_summary = FieldInterface.label(details, "", 14)
	_site_detail = FieldInterface.label(details, "", 14, FieldInterface.MUTED)
	_list = ItemList.new()
	_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_list.item_selected.connect(_select)
	details.add_child(_list)
	_route = Button.new()
	_route.text = "Route truck to selected base"
	_route.disabled = true
	_route.pressed.connect(_route_selected)
	details.add_child(_route)
	var close: Button = Button.new()
	close.text = "Return to world  ·  F2"
	close.pressed.connect(toggle)
	details.add_child(close)
	hide()


func _process(delta: float) -> void:
	if visible:
		_until_refresh -= delta
		if _until_refresh <= 0.0:
			_until_refresh = 0.5
			refresh()


func toggle() -> void:
	if visible:
		hide()
		Input.mouse_mode = _mouse_mode
	else:
		_mouse_mode = Input.mouse_mode
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		show()
		refresh()


func refresh() -> void:
	if not visible:
		return
	_plot.war = war
	_plot.wing = wing
	_plot.queue_redraw()
	if _list.item_count != war.bases.size():
		_list.clear()
		for node: int in war.bases.size():
			_list.add_item("")
	for node: int in war.bases.size():
		var holder: int = war.bases[node].faction
		var name: String = Theatre.NAMES[holder] if holder >= 0 else "Neutral"
		_list.set_item_text(node, "%s  |  %s" % [war.net.name_of(node).capitalize(), name])
	if _selected >= 0:
		_list.select(_selected)
		var base: War.Base = war.bases[_selected]
		var fit: int = base.ledger.fit_count() if base.ledger != null else 0
		_site_detail.text = "%d fit  |  %.1f t supplies" % [fit, base.stock[War.Good.SUPPLIES]]
	var active: int = 0
	for operation: Battle in war.operations.values():
		active += int(operation.phase == Battle.Phase.FIGHT)
	_summary.text = "%d sites  |  %d battles underway" % [war.bases.size(), active]
	if wing != null:
		var up: int = (
			wing.frames.filter(func(frame: AirForce.Airframe) -> bool: return frame.airborne).size()
		)
		_summary.text += "\n%d of %d aircraft on sorties" % [up, wing.frames.size()]
		_summary.text += (
			"\n%d aircraft shot down"
			% Array(wing.shot_down).reduce(func(total: int, n: int) -> int: return total + n, 0)
		)


func _select(index: int) -> void:
	_selected = index
	_route.disabled = false
	_plot.selected = index
	refresh()
	_list.ensure_current_is_visible()


func _route_selected() -> void:
	if _selected >= 0:
		toggle()
		destination_requested.emit(_selected)
