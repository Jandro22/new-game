extends SceneTree


func _initialize() -> void:
	var core: RefCounted = ClassDB.instantiate(&"BotCombatCore") as RefCounted
	if core == null or not _check(core):
		printerr("Bot core native smoke test failed.")
		quit(1)
		return
	print("Bot core native hit order, parallel decisions and distant commands passed.")
	quit()


func _check(core: RefCounted) -> bool:
	var size: PackedVector3Array = [Vector3.ONE * 2.0]
	var wall: Transform3D = Transform3D(Basis.IDENTITY, Vector3(3, 0, 0))
	var body: Transform3D = Transform3D(Basis.IDENTITY, Vector3(6, 0, 0))
	core.call(&"set_world", [wall], size)
	core.call(&"set_bodies", [body], size)
	var hit: PackedFloat64Array = core.call(&"trace", Vector3.ZERO, Vector3(10, 0, 0), 3)
	if hit.size() != 6 or hit[0] != 1.0 or not is_equal_approx(hit[2], 0.2):
		return false
	if core.call(&"clear_sight", Vector3.ZERO, Vector3(10, 0, 0)):
		return false
	body.origin = Vector3(1.5, 0, 0)
	core.call(&"set_bodies", [body], size)
	hit = core.call(&"trace", Vector3.ZERO, Vector3(10, 0, 0), 3)
	if hit.size() != 6 or hit[0] != 2.0 or not is_equal_approx(hit[2], 0.05):
		return false
	var targets: PackedVector3Array = [
		Vector3(0, 0, 0), Vector3(6, 0, 0), Vector3(0, 0, 4), Vector3(4, 0, 4)
	]
	var sides: PackedInt32Array = [0, 1, 0, 1]
	var requests: PackedInt32Array = [0, 1, 2, 3]
	var solo: PackedInt32Array = core.call(
		&"observe", targets, targets, targets, sides, requests, 0.0, 1
	)
	var workers: PackedInt32Array = core.call(
		&"observe", targets, targets, targets, sides, requests, 0.0, 4
	)
	if solo != workers or solo[0] != 6:
		return false
	var rolls: PackedFloat64Array = [0.1, 0.2, 0.3, 0.4]
	var distant: PackedVector3Array = core.call(
		&"plan_distant", targets, targets, sides, rolls, 0.166, 4
	)
	return distant == core.call(&"plan_distant", targets, targets, sides, rolls, 0.166, 1)
