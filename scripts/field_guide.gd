class_name FieldGuide
extends CanvasLayer
## Tells the player where to go and why: briefing, objective, friends and the squad leader's orders.

const FRIEND: Color = Color("#7fc4ff")
const SQUAD: Color = Color("#a6f08c")
const OBJECTIVE: Color = Color("#ffd66b")
const MARK_RANGE: float = 90.0
const GUIDE_RANGE: float = 700.0
const ORDER_SHOWN: float = 6.0
const EDGE: float = 40.0
## Radar: how many metres from its middle to its rim, its radius, and how long a shot shows.
const RADAR_RANGE: float = 60.0
const RADAR_SIZE: float = 74.0
const HEARD_TIME: float = 2.5

var leader: SquadLeader = SquadLeader.new()
var _world: CampaignWorld
var _marks: Control = Control.new()
var _objective_panel: Control
var _title: Label
var _state: Label
var _progress: ProgressBar
var _order: Label
var _briefing_panel: Control
var _briefing: Label
var _order_left: float = 0.0
var _briefing_wanted: bool = true
var _was_riding: bool = true
## Where enemy rifles were last heard, with the seconds each stays on the radar.
var _heard: Dictionary[RID, Vector4] = {}


func _init(world: CampaignWorld) -> void:
	_world = world
	name = "FieldGuide"


func _ready() -> void:
	_marks.set_anchors_preset(Control.PRESET_FULL_RECT)
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	_world.projectiles.launched.connect(_on_shot)
	var top: VBoxContainer = FieldInterface.panel(self, Control.PRESET_CENTER_TOP, "Objective")
	_objective_panel = top.get_parent() as Control
	_objective_panel.offset_top = 48.0
	_objective_panel.add_theme_stylebox_override(&"panel", StyleBoxEmpty.new())
	top.custom_minimum_size.x = 260.0
	_title = FieldInterface.label(top, "", 19, OBJECTIVE)
	_state = FieldInterface.label(top, "", 14, FieldInterface.TEXT)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_state.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progress = FieldInterface.bar(top, OBJECTIVE)
	var side: VBoxContainer = FieldInterface.panel(self, Control.PRESET_CENTER_LEFT, "Briefing")
	_briefing_panel = side.get_parent() as Control
	FieldInterface.label(side, "Orders", 20, FieldInterface.ACCENT)
	_briefing = FieldInterface.label(side, "", 14)
	_order = Label.new()
	_order.name = "Order"
	_order.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_order.add_theme_font_override(&"font", FieldInterface.font())
	_order.add_theme_font_size_override(&"font_size", 21)
	_order.add_theme_color_override(&"font_color", SQUAD)
	_order.add_theme_color_override(&"font_outline_color", Color.BLACK)
	_order.add_theme_constant_override(&"outline_size", 5)
	_order.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_order.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_order.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_order.offset_bottom = -110.0
	add_child(_order)
	_objective_panel.hide()
	_briefing_panel.hide()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_B:
		_briefing_wanted = not _briefing_panel.visible
		_was_riding = false
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	_order_left -= delta
	for shooter: RID in _heard.keys():
		_heard[shooter].w -= delta
		if _heard[shooter].w <= 0.0:
			_heard.erase(shooter)
	_order.visible = _order_left > 0.0 and _world.player.is_alive()
	var operation: Battle = _world.deployment
	var depot: CampaignDepot = _world.depot
	var here: bool = operation != null and depot != null and _world.site_node == operation.node
	_update_briefing(operation)
	_marks.queue_redraw()
	if not here or _anchor().distance_to(depot.site_offset) > GUIDE_RANGE:
		_objective_panel.hide()
		return
	_objective_panel.show()
	var front: int = Assault.front(depot)
	if operation.phase == Battle.Phase.RETURN or front < 0:
		var won: bool = _world.war.bases[operation.node].faction == operation.attacker
		_title.text = "SITE TAKEN" if won else "THE ATTACK FAILED"
		_state.text = "F2 opens the campaign map"
		_progress.hide()
		return
	var objective: Layout.Objective = depot.objectives[front]
	var distance: float = _anchor().distance_to(objective.at)
	_title.text = (
		"TAKE %s  ·  %d of %d  ·  %.0f m"
		% [objective.name.to_upper(), front + 1, depot.objectives.size(), distance]
	)
	_progress.show()
	_progress.value = depot.objective_progress[front] / Assault.OBJECTIVE_TIME
	_state.text = _holding_text(depot, front)
	if _world.encounter != null:
		_update_orders(delta, depot, objective)


func _anchor() -> Vector3:
	return _world.player.global_position


func _holding_text(depot: CampaignDepot, front: int) -> String:
	if _world.encounter == null:
		return "Join the assault on foot"
	var presence: Vector2i = Assault.presence(depot, front)
	if presence.x > presence.y:
		return "Taking it  (%d of ours, %d of theirs)" % [presence.x, presence.y]
	if presence.x > 0:
		return "Contested  (%d of ours, %d of theirs)" % [presence.x, presence.y]
	return "Enemy held. Get inside %.0f m" % Assault.CAPTURE_RANGE


## The first fit member of the player's squad leads it; with none left, any friend does.
func leader_bot() -> Bot:
	var depot: CampaignDepot = _world.depot
	var stand_in: Bot = null
	for bot: Bot in depot.bots:
		if bot.soldier.team != depot.player_team or not bot.soldier.is_fit():
			continue
		if bot.nerve.surrendered:
			continue
		if bot.soldier.soldier_id() in _world.squad_ids:
			return bot
		if stand_in == null:
			stand_in = bot
	return stand_in


func _update_orders(delta: float, depot: CampaignDepot, objective: Layout.Objective) -> void:
	var bot: Bot = leader_bot()
	if bot == null or not _world.player.is_alive():
		return
	var members: int = 0
	var pinned: int = 0
	for other: Bot in depot.bots:
		if other.soldier.soldier_id() in _world.squad_ids and other.soldier.is_fit():
			members += 1
			pinned += int(other.nerve.is_pinned())
	var wanted: SquadLeader.Order = SquadLeader.decide(
		bot.soldier.position.distance_to(objective.at),
		depot.elapsed_time < depot.assault.delay,
		members > 0 and pinned * 2 >= members,
		bot.nerve.broken,
		depot.assault.is_pushing()
	)
	if not leader.update(delta, wanted):
		return
	_order.text = "Squad leader: %s" % leader.line(objective.name.capitalize())
	_order_left = ORDER_SHOWN
	_world.projectiles.audio.schedule(
		SquadLeader.CLIPS[leader.order], bot.soldier.position + Vector3.UP, 250.0, 2.0
	)


func _update_briefing(operation: Battle) -> void:
	var riding: bool = not _world.dismounted()
	if riding != _was_riding:
		_was_riding = riding
		_briefing_wanted = riding
	_briefing_panel.visible = (
		_briefing_wanted
		and operation != null
		and operation.phase != Battle.Phase.RETURN
		and _world.player.is_alive()
	)
	if not _briefing_panel.visible:
		return
	var holder: int = _world.war.bases[operation.node].faction
	var names: PackedStringArray = []
	if _world.site_node == operation.node:
		for objective: Layout.Objective in _world.depot.objectives:
			names.append(objective.name.capitalize())
	var ground: String = " then ".join(names) if not names.is_empty() else "its two strongpoints"
	_briefing.text = (
		(
			"Take %s from %s.\nSeize %s, in that order.\n\n"
			+ "About %d defenders at the wire.\n"
			+ "Follow your squad leader (green mark).\n"
			+ "Blue marks are friends. Hold your fire.\n"
			+ "Stand on an objective with more of\nours than theirs to take it.\n\n"
			+ "B  Hide or show these orders"
		)
		% [
			_world.war.net.name_of(operation.node).capitalize(),
			Theatre.NAMES[holder] if holder >= 0 else "the garrison",
			ground,
			mini(operation.defender_ledger.fit_count(), _world.depot.squad_size + 8),
		]
	)


func _draw_marks() -> void:
	var camera: Camera3D = _marks.get_viewport().get_camera_3d()
	var depot: CampaignDepot = _world.depot
	if camera == null or depot == null or not _world.player.is_alive():
		return
	if _world.dismounted():
		_draw_radar(camera, depot)
	for rider: Soldier in _world.riders():
		_mark_friend(camera, rider.global_position, true, false)
	if _world.encounter != null:
		var boss: Bot = leader_bot()
		for bot: Bot in depot.bots:
			var body: Soldier = bot.soldier
			if body.team != depot.player_team or not body.is_fit():
				continue
			var squad: bool = body.soldier_id() in _world.squad_ids
			var far: bool = body.position.distance_to(_anchor()) > MARK_RANGE
			if bot == boss:
				_mark_friend(camera, body.global_position, true, true)
			elif not far and (squad or _in_view(camera, body.global_position)):
				_mark_friend(camera, body.global_position, squad, false)
	if _objective_panel.visible and Assault.front(depot) >= 0:
		_mark_compass(camera, depot.objectives[Assault.front(depot)].at)
		var objective: Layout.Objective = depot.objectives[Assault.front(depot)]
		var at: Vector2 = _screen_point(camera, objective.at + Vector3.UP * 3.0, true)
		var diamond: PackedVector2Array = [
			at + Vector2(0, -9), at + Vector2(9, 0), at + Vector2(0, 9), at + Vector2(-9, 0)
		]
		_marks.draw_colored_polygon(diamond, OBJECTIVE)
		_caption(at + Vector2(0, 24), "%.0f m" % _anchor().distance_to(objective.at), OBJECTIVE)


func _on_shot(bullet: ProjectileWorld.Projectile) -> void:
	var depot: CampaignDepot = _world.depot
	if depot == null or bullet.side < 0 or bullet.side == depot.player_team:
		return
	var at: Vector3 = bullet.origin
	_heard[bullet.shooter] = Vector4(at.x, at.y, at.z, HEARD_TIME)


func _mark_compass(camera: Camera3D, point: Vector3) -> void:
	var toward: float = Hud.bearing_of(point - camera.global_position)
	var x: float = Hud.compass_offset(toward, Hud.bearing_of(-camera.global_basis.z))
	if is_nan(x):
		return
	var at := Vector2(_marks.size.x * 0.5 + x, 36.0)
	_diamond(at, 5.0, OBJECTIVE)


func _diamond(at: Vector2, radius: float, color: Color) -> void:
	var corners: PackedVector2Array = [
		at + Vector2(0, -radius),
		at + Vector2(radius, 0),
		at + Vector2(0, radius),
		at + Vector2(-radius, 0)
	]
	_marks.draw_colored_polygon(corners, color)


## Heading-up: friends, the squad, enemy fire and the way to the objective.
func _draw_radar(camera: Camera3D, depot: CampaignDepot) -> void:
	var middle := Vector2(36.0 + RADAR_SIZE, _marks.size.y - 36.0 - RADAR_SIZE)
	var heading: float = Hud.bearing_of(-camera.global_basis.z)
	var line := Color(FieldInterface.ACCENT, 0.55)
	_marks.draw_circle(middle, RADAR_SIZE, FieldInterface.SHADE)
	_marks.draw_arc(middle, RADAR_SIZE, 0.0, TAU, 64, line, 1.5, true)
	_marks.draw_arc(middle, RADAR_SIZE * 0.5, 0.0, TAU, 48, Color(line, 0.25), 1.0, true)
	for edge: float in [-0.65, 0.65]:
		var ray: Vector2 = Vector2.UP.rotated(edge) * RADAR_SIZE
		_marks.draw_line(middle, middle + ray, Color(line, 0.25), 1.0, true)
	var fit: int = 0
	for bot: Bot in depot.bots:
		var body: Soldier = bot.soldier
		var squad: bool = body.soldier_id() in _world.squad_ids
		fit += int(squad and body.is_fit())
		if body.team != depot.player_team or not body.is_fit():
			continue
		var spot: Vector2 = _radar_offset(body.global_position, heading)
		if spot.length() < RADAR_SIZE - 4.0:
			_marks.draw_circle(middle + spot, 3.5, SQUAD if squad else FRIEND)
	for shot: Vector4 in _heard.values():
		var spot: Vector2 = _radar_offset(Vector3(shot.x, shot.y, shot.z), heading)
		var red := Color(1.0, 0.33, 0.25, minf(shot.w, 1.0))
		_marks.draw_circle(middle + spot.limit_length(RADAR_SIZE - 4.0), 4.0, red)
	var front: int = Assault.front(depot)
	if front >= 0:
		var spot: Vector2 = _radar_offset(depot.objectives[front].at, heading)
		_diamond(middle + spot.limit_length(RADAR_SIZE), 6.0, OBJECTIVE)
	_marks.draw_colored_polygon(
		PackedVector2Array(
			[middle + Vector2(0, -6), middle + Vector2(5, 5), middle + Vector2(-5, 5)]
		),
		Color.WHITE
	)
	var roster: String = "SQUAD  %d / %d" % [fit, _world.squad_ids.size()]
	FieldInterface.write(
		_marks, middle + Vector2(-RADAR_SIZE, -RADAR_SIZE - 8.0), roster, 15, SQUAD
	)


func _radar_offset(point: Vector3, heading: float) -> Vector2:
	var apart: Vector3 = point - _anchor()
	var flat := Vector2(apart.x, apart.z)
	return flat.rotated(-heading) * (RADAR_SIZE / RADAR_RANGE)


func _in_view(camera: Camera3D, foot: Vector3) -> bool:
	return _world.depot.clear_line(camera.global_position, foot + Vector3.UP * 1.6)


func _mark_friend(camera: Camera3D, foot: Vector3, squad: bool, boss: bool) -> void:
	var head: Vector3 = foot + Vector3.UP * 2.15
	# Only the leader is pointed to from off screen.
	if not boss and camera.is_position_behind(head):
		return
	var at: Vector2 = _screen_point(camera, head, boss)
	var color: Color = SQUAD if squad else FRIEND
	var chevron: PackedVector2Array = [at + Vector2(-6, -8), at, at + Vector2(6, -8)]
	_marks.draw_polyline(chevron, Color.BLACK, 5.0)
	_marks.draw_polyline(chevron, color, 2.5)
	if boss:
		_caption(at + Vector2(0, -14), "LEADER", color)


## Where a world point falls on screen; with `clamped`, points out of view sit on the nearest edge.
func _screen_point(camera: Camera3D, point: Vector3, clamped: bool) -> Vector2:
	var size: Vector2 = _marks.size
	var behind: bool = camera.is_position_behind(point)
	var at: Vector2 = camera.unproject_position(point)
	if not clamped:
		return at
	if behind:
		var local: Vector3 = camera.to_local(point)
		at = Vector2(EDGE if local.x < 0.0 else size.x - EDGE, size.y * 0.5)
	return at.clamp(Vector2(EDGE, EDGE * 3.0), size - Vector2(EDGE, EDGE * 3.0))


func _caption(at: Vector2, text: String, color: Color) -> void:
	FieldInterface.write(_marks, at, text, 14, color, HORIZONTAL_ALIGNMENT_CENTER)
