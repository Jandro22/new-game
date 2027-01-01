extends Node


func _ready() -> void:
	InputActions.register()
	var test_range: TestRange = TestRange.new()
	test_range.name = "TestRange"
	add_child(test_range)
