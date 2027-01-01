extends Node
## Playable loop: War -> RoadTrip toward a Battle -> Depot Skirmish -> write back to War.
## F1 cycles between the depot fight, test range, and truck ride.

var _area: Arena
var _continent: Continent
var _net: SupplyNet
var _war: War
var _battle: Battle


func _ready() -> void:
	InputActions.register()
	_continent = Continent.open()
	_net = SupplyNet.build(_continent)
	_war = War.start(_net, 7)
	_war.advance(2.0 * War.DAY)
	_battle = _prepare_battle()
	_load(_make_depot(_battle), "Skirmish")


func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"switch_area"):
		return
	if _area is Skirmish:
		_commit_battle()
		_load(TestRange.new(), "TestRange")
	elif _area is TestRange:
		_load(RoadTrip.new(), "RoadTrip")
	else:
		_battle = _prepare_battle()
		_load(_make_depot(_battle), "Skirmish")


func _prepare_battle() -> Battle:
	var target: int = 3
	for node: int in range(Theatre.FACTIONS, _war.bases.size()):
		if _war.bases[node].faction != 0:
			target = node
			break
	if _war.bases[target].faction == -1:
		_war.bases[target].faction = 1
		_war.bases[target].ledger = Ledger.create(16, 17, 7)
		_war.bases[target].stock[War.Good.SUPPLIES] = 300.0
	return _war.make_battle(0, target)


func _commit_battle() -> void:
	if not (_area is Skirmish) or _battle == null:
		return
	var sk: Skirmish = _area as Skirmish
	sk.write_back_battle()
	var att_won: bool = sk.result.begins_with("Blue")
	_war.apply_battle_result(_battle, att_won, sk.store[Skirmish.BLUE], sk.store[Skirmish.RED])


func _make_depot(b: Battle) -> Skirmish:
	var skirmish: Skirmish = Skirmish.new()
	skirmish.layout_path = Skirmish.DEPOT_LAYOUT
	skirmish.squad_size = 16
	skirmish.mortars_enabled = true
	skirmish.battle = b
	return skirmish


func _load(area: Arena, node_name: String) -> void:
	if _area != null:
		remove_child(_area)
		_area.queue_free()
	_area = area
	_area.name = node_name
	add_child(_area)
