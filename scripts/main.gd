extends Node
## Starts in the skirmish; F1 swaps with the test range.

var _area: Arena


func _ready() -> void:
	InputActions.register()
	_load(Skirmish.new(), "Skirmish")


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"switch_area"):
		return
	if _area is Skirmish:
		_load(TestRange.new(), "TestRange")
	else:
		_load(Skirmish.new(), "Skirmish")


func _load(area: Arena, node_name: String) -> void:
	if _area != null:
		remove_child(_area)
		_area.queue_free()
	_area = area
	_area.name = node_name
	add_child(_area)
