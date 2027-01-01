class_name GunShapes
extends RefCounted
## Shapes built here for the guns that have no model yet, so each reads differently at a glance.
## Boxes are [size, place] as (right, up, back) from the pistol grip.

const PARTS: Dictionary[Weapon.Kind, Array] = {
	# A scope and a long, heavy barrel on top of the rifle.
	Weapon.Kind.DMR:
	[
		[Vector3(0.042, 0.042, 0.24), Vector3(0.0, 0.222, -0.08)],
		[Vector3(0.056, 0.056, 0.05), Vector3(0.0, 0.222, -0.22)],
		[Vector3(0.022, 0.022, 0.34), Vector3(0.0, 0.1, -0.83)],
		[Vector3(0.012, 0.2, 0.012), Vector3(0.035, -0.04, -0.52)],
		[Vector3(0.012, 0.2, 0.012), Vector3(-0.035, -0.04, -0.52)],
	],
	# Short and boxy, with a long straight magazine and a wire stock.
	Weapon.Kind.SMG:
	[
		[Vector3(0.05, 0.08, 0.3), Vector3(0.0, 0.09, -0.08)],
		[Vector3(0.02, 0.02, 0.12), Vector3(0.0, 0.1, -0.29)],
		[Vector3(0.032, 0.2, 0.045), Vector3(0.0, -0.05, -0.15)],
		[Vector3(0.03, 0.1, 0.045), Vector3(0.0, 0.0, 0.0)],
		[Vector3(0.014, 0.014, 0.2), Vector3(0.0, 0.11, 0.17)],
		[Vector3(0.014, 0.09, 0.02), Vector3(0.0, 0.07, 0.27)],
		[Vector3(0.008, 0.045, 0.01), Vector3(0.0, 0.153, 0.04)],
		[Vector3(0.008, 0.045, 0.01), Vector3(0.0, 0.153, -0.2)],
	],
	Weapon.Kind.PISTOL:
	[
		[Vector3(0.03, 0.035, 0.18), Vector3(0.0, 0.065, -0.05)],
		[Vector3(0.028, 0.11, 0.045), Vector3(0.0, 0.0, 0.01)],
		[Vector3(0.006, 0.014, 0.008), Vector3(0.0, 0.088, 0.035)],
		[Vector3(0.006, 0.014, 0.008), Vector3(0.0, 0.088, -0.135)],
	],
}
## Rear sight of each shape that stands alone.
const SIGHTS: Dictionary[Weapon.Kind, Vector3] = {
	Weapon.Kind.SMG: Vector3(0.0, 0.17, 0.04),
	Weapon.Kind.PISTOL: Vector3(0.0, 0.092, 0.035),
	Weapon.Kind.DMR: Vector3(0.0, 0.222, 0.04),
}


## Whether the shape goes on top of the rifle model rather than replacing it.
static func builds_on_rifle(kind: Weapon.Kind) -> bool:
	return kind == Weapon.Kind.DMR


## A node to hang on the weapon bone, or null if the kind has its own model.
static func make(bones: Skeleton3D, kind: Weapon.Kind, material: Material) -> BoneAttachment3D:
	if not PARTS.has(kind):
		return null
	var hold := BoneAttachment3D.new()
	bones.add_child(hold)
	hold.bone_name = "weapon"
	var rest: Transform3D = bones.get_bone_global_rest(bones.find_bone("weapon"))
	var frame := Node3D.new()
	frame.basis = rest.basis.inverse()
	hold.add_child(frame)
	for part: Array in PARTS[kind]:
		var mesh := BoxMesh.new()
		mesh.size = part[0]
		var box := MeshInstance3D.new()
		box.mesh = mesh
		box.position = part[1]
		box.material_override = material
		box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		frame.add_child(box)
	return hold
