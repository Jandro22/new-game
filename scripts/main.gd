extends Node
## Starts in the skirmish. F1 goes on to the test range, then the truck ride, then back.

var _area: Arena


func _ready() -> void:
	InputActions.register()
	_load(_make_depot(), "Skirmish")


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"switch_area"):
		return
	if _area is Skirmish:
		_load(TestRange.new(), "TestRange")
	elif _area is TestRange:
		_load(RoadTrip.new(), "RoadTrip")
	else:
		_load(_make_depot(), "Skirmish")


func _make_depot() -> Skirmish:
	var skirmish: Skirmish = Skirmish.new()
	skirmish.layout_path = Skirmish.DEPOT_LAYOUT
	skirmish.squad_size = 16
	skirmish.mortars_enabled = true
	return skirmish


func _load(area: Arena, node_name: String) -> void:
	if _area != null:
		remove_child(_area)
		_area.queue_free()
	_area = area
	_area.name = node_name
	add_child(_area)
