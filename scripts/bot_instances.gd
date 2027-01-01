class_name BotInstances
extends RefCounted
## Groups the existing box meshes into instanced draw calls while retaining pose nodes for hits.


class Group:
	extends RefCounted
	var instances: MultiMesh
	var materials: Array[Color] = []
	var visuals: Array[MeshInstance3D] = []


var _groups: Dictionary[Vector3, Group] = {}


func add_body(body: Soldier, anchor: Node3D) -> void:
	if DisplayServer.get_name() == "headless":
		return
	for part: SoldierPart in body._parts.values():
		for child: Node in part.get_children():
			var visual: MeshInstance3D = child as MeshInstance3D
			var box: BoxMesh = visual.mesh as BoxMesh if visual != null else null
			if box == null or not visual.visible:
				continue
			var group: Group = _groups.get(box.size)
			if group == null:
				group = _make_group(box.size, anchor)
			var material: StandardMaterial3D = box.material as StandardMaterial3D
			group.visuals.append(visual)
			group.materials.append(material.albedo_color if material != null else Color.WHITE)
			visual.hide()


func draw() -> void:
	for group: Group in _groups.values():
		for i: int in range(group.visuals.size() - 1, -1, -1):
			if not is_instance_valid(group.visuals[i]) or not group.visuals[i].is_inside_tree():
				group.visuals.remove_at(i)
				group.materials.remove_at(i)
		if group.instances.instance_count < group.visuals.size():
			group.instances.instance_count = maxi(
				group.visuals.size(), group.instances.instance_count * 2
			)
		group.instances.visible_instance_count = group.visuals.size()
		for i: int in group.visuals.size():
			group.instances.set_instance_transform(
				i, group.visuals[i].get_global_transform_interpolated()
			)
			group.instances.set_instance_color(i, group.materials[i])


func _make_group(extent: Vector3, anchor: Node3D) -> Group:
	var group: Group = Group.new()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.8
	var box: BoxMesh = BoxMesh.new()
	box.size = extent
	box.material = material
	group.instances = MultiMesh.new()
	group.instances.transform_format = MultiMesh.TRANSFORM_3D
	group.instances.use_colors = true
	group.instances.mesh = box
	var draw_node: MultiMeshInstance3D = MultiMeshInstance3D.new()
	draw_node.multimesh = group.instances
	anchor.add_child(draw_node)
	draw_node.top_level = true
	draw_node.global_transform = Transform3D.IDENTITY
	_groups[extent] = group
	return group
