class_name Kit
extends RefCounted
## The modules areas are built from, read from a data file that art tools can read too.

const PATH: String = "res://assets/kit/modules.json"

var _modules: Dictionary[String, Array] = {}


## One box or ramp of a module, placed in the world.
class Piece:
	extends RefCounted
	var name: String
	var material: StringName
	## Box centre, or the foot of a ramp.
	var at: Vector3
	## Box size before the optional segment yaw. For a ramp: width, rise, run.
	var size: Vector3
	var yaw := 0.0
	var segment := false
	var turn: int = 0
	var ramp: bool = false
	var cover: bool = false


static func load_file(path: String = PATH) -> Kit:
	var kit: Kit = Kit.new()
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for module: String in data:
		kit._modules[module] = data[module]
	return kit


func has(module: String) -> bool:
	return _modules.has(module)


func names() -> Array[String]:
	return _modules.keys()


## The module's pieces with its floor centre at `origin`, turned in quarters (anticlockwise).
func pieces(module: String, origin: Vector3, turn: int) -> Array[Piece]:
	var found: Array[Piece] = []
	var facing: Basis = Basis(Vector3.UP, turn * PI * 0.5)
	for entry: Dictionary in _modules[module]:
		var piece: Piece = Piece.new()
		piece.name = entry["name"]
		piece.material = StringName(entry["material"] as String)
		piece.turn = turn
		piece.cover = entry.get("cover", false)
		if entry.has("ramp"):
			var slope: Dictionary = entry["ramp"]
			piece.ramp = true
			piece.size = Vector3(slope["width"], slope["rise"], slope["run"])
			# Centred on the module, so the foot is half a run toward +Z.
			piece.at = origin + facing * Vector3(0.0, 0.0, piece.size.z * 0.5)
		else:
			var size: Vector3 = _vector(entry["size"])
			# Legacy modules bake quarter turns into the box dimensions.
			piece.size = Vector3(size.z, size.y, size.x) if turn % 2 != 0 else size
			piece.at = origin + facing * _vector(entry["at"])
		found.append(piece)
	return found


static func _vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])
