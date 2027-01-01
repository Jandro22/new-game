class_name WorldSave
extends RefCounted
## Variant data only. Script types are chosen from an explicit schema, never from the file.

const VERSION: int = 2

var _types: Dictionary = {
	"war": War,
	"base": War.Base,
	"vehicle": War.Vehicle,
	"battle": Battle,
	"road_patrol": RoadPatrol,
	"trip": SupplyNet.Trip,
	"ledger": Ledger,
	"soldier": Ledger.Entry,
	"weapon": Weapon,
	"nerve": Nerve,
	"condition": InfantryCondition,
	"heap": MinHeap,
	"intel": Intel,
	"report": Intel.Report,
	"mutations": MapMutation,
	"mutation": MapMutation.Record,
	"orders": SquadOrders,
	"fire_team": SquadOrders.FireTeam,
}

var _ids: Dictionary[int, int] = {}
var _records: Array[Array] = []
var _objects: Array[Object] = []
var _failed: bool = false


func pack(value: Dictionary) -> Dictionary:
	var root: Variant = _encode(value)
	if _failed:
		return {}
	return {"version": VERSION, "root": root, "objects": _records}


func unpack(data: Dictionary) -> Dictionary:
	if data.get("version") != VERSION or not data.get("objects") is Array:
		return {}
	var records: Array = data["objects"]
	for row: Variant in records:
		if not row is Array or row.size() != 2 or not row[1] is Dictionary:
			return {}
		var kind: String = str(row[0])
		if not _types.has(kind):
			return {}
		_objects.append(_types[kind].new())
	for i: int in records.size():
		_restore_fields(_objects[i], records[i][1], true)
	var root: Variant = _decode(data.get("root"))
	return root if root is Dictionary and not _failed else {}


# gdlint: disable=max-returns
func _encode(value: Variant) -> Variant:
	if value is RandomNumberGenerator:
		return ["rng", value.seed, value.state]
	if value is Object:
		var key: int = value.get_instance_id()
		if _ids.has(key):
			return ["ref", _ids[key]]
		var kind: Variant = _types.find_key(value.get_script())
		if kind == null:
			push_error("World save cannot serialize %s." % value.get_script())
			_failed = true
			return null
		var index: int = _records.size()
		_ids[key] = index
		var fields: Dictionary = {}
		_records.append([kind, fields])
		for property: Dictionary in value.get_property_list():
			if property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE:
				var name: StringName = property["name"]
				if _included(value, name):
					fields[name] = _encode(value.get(name))
		return ["ref", index]
	if value is Dictionary:
		var pairs: Array[Array] = []
		for key: Variant in value:
			pairs.append([_encode(key), _encode(value[key])])
		return ["map", pairs]
	if value is Array:
		var items: Array = []
		for item: Variant in value:
			items.append(_encode(item))
		return ["list", items]
	return value


func _decode(value: Variant) -> Variant:
	if not value is Array:
		return value
	if value.size() < 2:
		_failed = true
		return null
	match value[0]:
		"ref":
			var slot: int = value[1]
			if slot >= 0 and slot < _objects.size():
				return _objects[slot]
		"rng":
			var rng: RandomNumberGenerator = RandomNumberGenerator.new()
			rng.seed = value[1]
			rng.state = value[2]
			return rng
		"list":
			var items: Array = []
			for item: Variant in value[1]:
				items.append(_decode(item))
			return items
		"map":
			var result: Dictionary = {}
			for pair: Array in value[1]:
				result[_decode(pair[0])] = _decode(pair[1])
			return result
	_failed = true
	return null


# gdlint: enable=max-returns
func _restore_fields(object: Object, fields: Dictionary, encoded: bool) -> void:
	for property: Dictionary in object.get_property_list():
		var name: StringName = property["name"]
		if not property["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE or not fields.has(name):
			continue
		if not _included(object, name):
			continue
		var value: Variant = _decode(fields[name]) if encoded else fields[name]
		var current: Variant = object.get(name)
		if current is Array and value is Array:
			current.assign(value)
			object.set(name, current)
		elif current is Dictionary and value is Dictionary:
			current.assign(value)
			object.set(name, current)
		else:
			object.set(name, value)


func _included(object: Object, name: StringName) -> bool:
	if object is War and name in [&"net", &"_routes", &"_strength", &"before_capture"]:
		return false
	return not (object is Ledger.Entry and name == &"mags_left")
