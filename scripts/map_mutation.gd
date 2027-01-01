class_name MapMutation
extends RefCounted
## Stage 9: Changing the Map (demolitions, scorched earth, beachheads, and pack trails).
## Records reversible/permanent operational mutations applied to the logistics graph.

enum Kind { DEMOLITION, SCORCHED_EARTH, BEACHHEAD, PACK_TRAIL }


class Record:
	extends RefCounted
	var kind: Kind
	var from_node: int
	var to_node: int
	var faction: int
	var created_at: float
	var capacity_scale: float = 0.0


var records: Array[Record] = []
var _closed_edges: Dictionary[Vector2i, bool] = {}
var _pack_trails: Dictionary[Vector2i, float] = {}
var _pack_owners: Dictionary[Vector2i, int] = {}
var _beachheads: Dictionary[int, int] = {}
var _scorched: Dictionary[int, float] = {}


func demolish_edge(from_node: int, to_node: int, faction: int, now: float) -> void:
	var key: Vector2i = _edge_key(from_node, to_node)
	_closed_edges[key] = true
	var r: Record = Record.new()
	r.kind = Kind.DEMOLITION
	r.from_node = from_node
	r.to_node = to_node
	r.faction = faction
	r.created_at = now
	r.capacity_scale = 0.0
	records.append(r)


func scorch_base(node: int, faction: int, now: float, stock_kept: float = 0.25) -> void:
	_scorched[node] = clampf(stock_kept, 0.0, 1.0)
	var r: Record = Record.new()
	r.kind = Kind.SCORCHED_EARTH
	r.from_node = node
	r.to_node = node
	r.faction = faction
	r.created_at = now
	r.capacity_scale = _scorched[node]
	records.append(r)


func open_beachhead(node: int, faction: int, now: float) -> void:
	_beachheads[node] = faction
	var r: Record = Record.new()
	r.kind = Kind.BEACHHEAD
	r.from_node = node
	r.to_node = node
	r.faction = faction
	r.created_at = now
	r.capacity_scale = 0.5
	records.append(r)


func add_pack_trail(
	from_node: int, to_node: int, faction: int, now: float, capacity: float = 0.2
) -> void:
	var key: Vector2i = _edge_key(from_node, to_node)
	_pack_trails[key] = clampf(capacity, 0.05, 0.5)
	_pack_owners[key] = faction
	var r: Record = Record.new()
	r.kind = Kind.PACK_TRAIL
	r.from_node = from_node
	r.to_node = to_node
	r.faction = faction
	r.created_at = now
	r.capacity_scale = _pack_trails[key]
	records.append(r)


func is_edge_closed(from_node: int, to_node: int) -> bool:
	return _closed_edges.has(_edge_key(from_node, to_node))


func edge_capacity(from_node: int, to_node: int) -> float:
	var key: Vector2i = _edge_key(from_node, to_node)
	if _closed_edges.has(key):
		return _pack_trails.get(key, 0.0)
	return 1.0 + _pack_trails.get(key, 0.0)


## Owner-scoped pack trail capacity: enemies cannot use another faction's mountain pack trail.
func edge_capacity_for(from_node: int, to_node: int, faction: int) -> float:
	var key: Vector2i = _edge_key(from_node, to_node)
	var trail: float = _pack_trails.get(key, 0.0) if _pack_owners.get(key, -1) == faction else 0.0
	return trail if _closed_edges.has(key) else 1.0 + trail


func has_beachhead(node: int) -> bool:
	return _beachheads.has(node)


func scorched_multiplier(node: int) -> float:
	return _scorched.get(node, 1.0)


static func _edge_key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))
