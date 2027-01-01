class_name Remains
extends RefCounted
## What the fallen leave on a site: weapons and magazines that can be picked up, and the dead,
## gathered and laid out in rows when the site is next visited. The campaign keeps both.

const REACH: float = 1.6
const MOST_DROPS: int = 40
const MOST_LAID: int = 40
const ROW: int = 8


## Notes what a casualty leaves behind.
static func fall(field: Skirmish, bot: Bot) -> void:
	var drops: Array = _drops(field)
	var at: Vector3 = bot.soldier.position - field.site_offset
	var drop: Array = [at, bot.weapon.kind, maxi(bot.weapon.spares, 1)]
	drops.append(drop)
	if drops.size() > MOST_DROPS:
		drops.pop_front()
		var oldest: Node = field.get_node_or_null("Drops")
		if oldest != null and oldest.get_child_count() > 0:
			oldest.get_child(0).free()
	_show(field, drop)
	if field.campaign_war != null and not bot.soldier.is_alive():
		var node: int = field.get_meta(&"node", -1)
		field.campaign_war.fallen[node] = field.campaign_war.fallen.get(node, 0) + 1


## Puts back what was left at a site, and lays out its dead.
static func restore(field: Skirmish, war: War, node: int) -> void:
	field.set_meta(&"node", node)
	field.set_meta(&"drops", war.dropped.get_or_add(node, []))
	for drop: Array in _drops(field):
		_show(field, drop)
	var shroud := StandardMaterial3D.new()
	shroud.albedo_color = Color(0.16, 0.18, 0.12)
	var count: int = mini(war.fallen.get(node, 0), MOST_LAID)
	for i: int in count:
		@warning_ignore("integer_division")
		var at := Vector3(-12.0 + (i % ROW) * 1.1, 0.16, 18.0 + (i / ROW) * 2.3)
		_box(field, Vector3(0.6, 0.3, 1.8), field.site_offset + at, shroud)


## The player takes magazines that fit just by walking over them, and changes to another
## weapon with the armoury key.
static func step(field: Skirmish) -> void:
	var player: Player = field.player
	if not player.is_alive() or player.seat != null:
		return
	var drops: Array = _drops(field)
	var holder: Node = field.get_node_or_null("Drops")
	if holder == null:
		return
	for i: int in drops.size():
		var drop: Array = drops[i]
		var at: Vector3 = field.site_offset + (drop[0] as Vector3)
		if at.distance_to(player.position) > REACH or drop[2] <= 0:
			continue
		var kind: Weapon.Kind = drop[1]
		var held: Weapon = player.weapon
		if kind == held.kind:
			var wanted: int = held.max_spares - held.spares
			if held.spares < 0 or wanted <= 0:
				continue
			var given: int = mini(wanted, drop[2])
			held.spares += given
			drop[2] -= given
			if drop[2] > 0:
				return
		elif Input.is_action_just_pressed(&"armoury"):
			var taken: Weapon = Loadout.arm(kind, drop[2])
			player.weapon = taken
			field.player_weapon_changed.emit(taken)
			# What was carried is left in its place.
			var left: Array = [drop[0], held.kind, maxi(held.spares, 0)]
			drops[i] = left
			holder.get_child(i).free()
			_show(field, left)
			holder.move_child(holder.get_child(-1), i)
			return
		else:
			continue
		drops.remove_at(i)
		holder.get_child(i).free()
		return


static func _drops(field: Skirmish) -> Array:
	if not field.has_meta(&"drops"):
		field.set_meta(&"drops", [])
	return field.get_meta(&"drops")


static func _show(field: Skirmish, drop: Array) -> void:
	var holder: Node3D = field.get_node_or_null("Drops") as Node3D
	if holder == null:
		holder = Node3D.new()
		holder.name = "Drops"
		field.add_child(holder)
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(0.09, 0.09, 0.1)
	var long: float = 0.3 if drop[1] == Weapon.Kind.PISTOL else 0.95
	var at: Vector3 = field.site_offset + (drop[0] as Vector3) + Vector3(0.4, 0.05, 0.2)
	_box(holder, Vector3(0.08, 0.09, long), at, steel)


static func _box(parent: Node3D, size: Vector3, at: Vector3, material: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = at
	visual.rotation.y = fposmod(at.x * 3.7 + at.z, TAU) * 0.3
	parent.add_child(visual)
