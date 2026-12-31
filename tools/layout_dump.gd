extends Node
## Autoload. Writes where visible nodes are on screen, to go with a screenshot.
## Idle unless the game is run with `-- --layout-out=<file> --layout-frame=<n>`.

var _out: String = ""
var _frame: int = 0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--layout-out="):
			_out = arg.trim_prefix("--layout-out=")
		elif arg.begins_with("--layout-frame="):
			_frame = arg.trim_prefix("--layout-frame=").to_int()
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(not _out.is_empty())


func _process(_delta: float) -> void:
	if Engine.get_process_frames() < _frame:
		return
	set_process(false)
	await RenderingServer.frame_post_draw
	var size: Vector2 = get_viewport().get_visible_rect().size
	var data: Dictionary = {
		"screen": [roundi(size.x), roundi(size.y)], "nodes": collect(get_tree().root)
	}
	FileAccess.open(_out, FileAccess.WRITE).store_string(JSON.stringify(data, "", false))


## One entry per visible node under `root`: path, type, rect [x, y, w, h] in pixels.
static func collect(root: Node) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	_walk(root, root, found)
	return found


static func _walk(node: Node, root: Node, found: Array[Dictionary]) -> void:
	if (
		(node is CanvasItem and not (node as CanvasItem).visible)
		or (node is Node3D and not (node as Node3D).visible)
	):
		return
	var rect: Rect2 = _screen_rect(node)
	if rect.position.is_finite():
		var entry: Dictionary = {
			"path": str(root.get_path_to(node)),
			"type": node.get_class(),
			"rect":
			[
				roundi(rect.position.x),
				roundi(rect.position.y),
				roundi(rect.size.x),
				roundi(rect.size.y)
			],
		}
		if node is Label or node is Button:
			entry["text"] = node.get("text")
		if not node.get_viewport().get_visible_rect().intersects(rect.grow(1.0)):
			entry["offscreen"] = true
		found.append(entry)
	for child: Node in node.get_children():
		_walk(child, root, found)


## Returns an infinite position for nodes that have no place on screen.
static func _screen_rect(node: Node) -> Rect2:
	if node is CanvasItem:
		var item: CanvasItem = node as CanvasItem
		var local: Rect2 = Rect2()
		if item is Control:
			local.size = (item as Control).size
		elif item.has_method("get_rect"):
			local = item.call("get_rect")
		return item.get_global_transform_with_canvas() * local
	var camera: Camera3D = node.get_viewport().get_camera_3d() if node is VisualInstance3D else null
	if camera == null or node is Light3D:
		return Rect2(Vector2.INF, Vector2.ZERO)
	var visual: VisualInstance3D = node as VisualInstance3D
	var box: AABB = visual.global_transform * visual.get_aabb()
	var rect: Rect2 = Rect2(Vector2.INF, Vector2.ZERO)
	for i: int in 8:
		var corner: Vector3 = box.get_endpoint(i)
		if camera.is_position_behind(corner):
			continue
		var point: Vector2 = camera.unproject_position(corner)
		rect = rect.expand(point) if rect.position.is_finite() else Rect2(point, Vector2.ZERO)
	return rect
