extends Node
## Playable loop: shared War -> RoadTrip toward Battle -> depot Skirmish -> write back once -> War.
## Press Enter after a finished battle to continue; F1 cycles areas without forcing a fake loss.

var _area: Arena
var _continent: Continent
var _net: SupplyNet
var _war: War
var _battle: Battle
var _battle_applied: bool = false
var _trip_started: bool = false


func _ready() -> void:
	InputActions.register()
	_continent = Continent.open()
	_net = SupplyNet.build(_continent)
	_war = War.start(_net, 7)
	_war.advance(RoadTrip.BEGUN)
	_battle = _prepare_battle()
	_load(_make_trip(), "RoadTrip")


func _physics_process(delta: float) -> void:
	if _war != null and _area is Skirmish:
		_war.advance(_war.now + delta)
	if _area is RoadTrip and _trip_started:
		var trip: RoadTrip = _area as RoadTrip
		if trip.passage != null and trip.passage.has_arrived():
			_trip_started = false
			_load(_make_depot(_battle), "Skirmish")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_accept") and _area is Skirmish:
		var sk: Skirmish = _area as Skirmish
		if sk.result != "":
			_continue_after_battle()
			return
	if not event.is_action_pressed(&"switch_area"):
		return
	if _area is Skirmish:
		var sk: Skirmish = _area as Skirmish
		if sk.result != "":
			_continue_after_battle()
			return
		# Leaving early with F1 does NOT count as a defender win or heal morale.
		_load(TestRange.new(), "TestRange")
	elif _area is TestRange:
		_load(_make_trip(), "RoadTrip")
	else:
		_battle = _prepare_battle()
		_load(_make_depot(_battle), "Skirmish")


func _on_battle_finished(attacker_won: bool, _summary: String) -> void:
	if _battle == null or _battle_applied:
		return
	_battle_applied = true
	var sk: Skirmish = _area as Skirmish
	_war.apply_battle_result(_battle, attacker_won, sk.store[Skirmish.BLUE], sk.store[Skirmish.RED])


func _continue_after_battle() -> void:
	_battle = _prepare_battle()
	_load(_make_trip(), "RoadTrip")


func _prepare_battle() -> Battle:
	_battle_applied = false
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


func _make_trip() -> RoadTrip:
	var trip: RoadTrip = RoadTrip.new()
	trip.continent = _continent
	trip.war = _war
	trip.shared_war = true
	trip.target_override = _battle.node if _battle != null else -1
	_trip_started = true
	return trip


func _make_depot(b: Battle) -> Skirmish:
	var skirmish: Skirmish = Skirmish.new()
	skirmish.layout_path = Skirmish.DEPOT_LAYOUT
	skirmish.squad_size = 16
	skirmish.mortars_enabled = true
	skirmish.battle = b
	skirmish.world_continent = _continent
	skirmish.world_at = _net.nodes[b.node].at if b != null else Vector2.ZERO
	skirmish.battle_finished.connect(_on_battle_finished)
	return skirmish


func _load(area: Arena, node_name: String) -> void:
	if _area != null:
		remove_child(_area)
		_area.queue_free()
	_area = area
	_area.name = node_name
	add_child(_area)
