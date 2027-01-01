class_name SpaceGeom
extends RefCounted
## Pure 2D polygon and oriented-box geometry helpers for SpaceBlueprint.


static func make_organic_boundary(expr: String) -> PackedVector2Array:
	var inside: String = expr.get_slice("(", 1).get_slice(")", 0)
	var radius: float = 76.0
	var sides: int = 12
	var seed_val: int = 42
	var pinch: float = 1.0
	var waist: float = 1.0
	for item: String in inside.split(",", false):
		var kv: PackedStringArray = item.strip_edges().split("=", false)
		if kv.size() != 2:
			continue
		var k: String = kv[0].strip_edges()
		var v: String = kv[1].strip_edges().trim_suffix("m")
		match k:
			"radius":
				radius = v.to_float()
			"sides":
				sides = maxi(6, v.to_int())
			"seed":
				seed_val = v.to_int()
			"pinch":
				pinch = clampf(v.to_float(), 0.55, 1.0)
			"waist":
				waist = clampf(v.to_float(), 0.55, 1.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	var poly := PackedVector2Array()
	for i: int in sides:
		var ang: float = TAU * float(i) / float(sides) - PI * 0.5
		var r: float = radius * rng.randf_range(0.94, 1.0)
		# Concave diagonal pinch removes dead SW/SE/NW/NE outer aprons that leak tangent rays.
		var diag: float = absf(sin(2.0 * ang))
		r *= lerpf(1.0, pinch, diag * diag)
		# Optional waist squeeze on the E/W midline flanks.
		var ew: float = absf(cos(ang))
		r *= lerpf(1.0, waist, pow(ew, 4.0))
		poly.append(Vector2.from_angle(ang) * r)
	return poly


static func local_to_world(origin: Vector2, angle_deg: float, local_pt: Vector2) -> Vector2:
	return origin + local_pt.rotated(deg_to_rad(angle_deg))


static func obb_poly(center: Vector2, size: Vector2, angle_deg: float) -> PackedVector2Array:
	var h := size * 0.5
	return PackedVector2Array(
		[
			local_to_world(center, angle_deg, Vector2(-h.x, -h.y)),
			local_to_world(center, angle_deg, Vector2(h.x, -h.y)),
			local_to_world(center, angle_deg, Vector2(h.x, h.y)),
			local_to_world(center, angle_deg, Vector2(-h.x, h.y)),
		]
	)


static func box_edge(center: Vector2, size: Vector2, angle_deg: float, side: String) -> Dictionary:
	var h := size * 0.5
	var p0: Vector2
	var p1: Vector2
	var n_local: Vector2
	match side:
		"N":
			p0 = Vector2(-h.x, -h.y)
			p1 = Vector2(h.x, -h.y)
			n_local = Vector2(0.0, -1.0)
		"E":
			p0 = Vector2(h.x, -h.y)
			p1 = Vector2(h.x, h.y)
			n_local = Vector2(1.0, 0.0)
		"S":
			p0 = Vector2(h.x, h.y)
			p1 = Vector2(-h.x, h.y)
			n_local = Vector2(0.0, 1.0)
		_:
			p0 = Vector2(-h.x, h.y)
			p1 = Vector2(-h.x, -h.y)
			n_local = Vector2(-1.0, 0.0)
	var a := local_to_world(center, angle_deg, p0)
	var b := local_to_world(center, angle_deg, p1)
	return {
		"a": a,
		"b": b,
		"mid": (a + b) * 0.5,
		"length": a.distance_to(b),
		"normal": n_local.rotated(deg_to_rad(angle_deg)).normalized(),
	}


static func thick_segment_poly(a: Vector2, b: Vector2, width: float) -> PackedVector2Array:
	var dir := (b - a).normalized()
	var n := Vector2(-dir.y, dir.x) * (width * 0.5)
	return PackedVector2Array([a - n, b - n, b + n, a + n])


static func disc_poly(center: Vector2, radius: float, segs: int) -> PackedVector2Array:
	var poly := PackedVector2Array()
	for i: int in segs:
		poly.append(center + Vector2.from_angle(TAU * float(i) / float(segs)) * radius)
	return poly


static func point_in_any_poly(pt: Vector2, polys: Array[PackedVector2Array], grow: float) -> bool:
	for poly: PackedVector2Array in polys:
		if Geometry2D.is_point_in_polygon(pt, poly):
			if grow >= 0.0:
				return true
			var inside_margin := true
			for i: int in poly.size():
				if (
					Geometry2D.get_closest_point_to_segment(pt, poly[i - 1], poly[i]).distance_to(
						pt
					)
					< -grow
				):
					inside_margin = false
					break
			if inside_margin:
				return true
		elif grow > 0.0:
			for i: int in poly.size():
				if (
					Geometry2D.get_closest_point_to_segment(pt, poly[i - 1], poly[i]).distance_to(
						pt
					)
					<= grow
				):
					return true
	return false
