extends GdUnitTestSuite

const LayoutDump: GDScript = preload("res://tools/layout_dump.gd")


func test_collect_reports_visible_nodes_with_rects() -> void:
	var root: Node = auto_free(Node.new())
	var label: Label = Label.new()
	label.name = "Score"
	label.text = "10"
	label.position = Vector2(20, 30)
	label.size = Vector2(100, 40)
	root.add_child(label)
	var hidden: Control = Control.new()
	hidden.visible = false
	root.add_child(hidden)
	add_child(root)

	var found: Array[Dictionary] = LayoutDump.collect(root)

	assert_int(found.size()).is_equal(1)
	assert_str(found[0]["path"]).is_equal("Score")
	assert_str(found[0]["text"]).is_equal("10")
	assert_array(found[0]["rect"]).is_equal([20, 30, 100, 40])
