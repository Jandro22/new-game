class_name SpaceBlueprint
extends RefCounted
## Space-first, derived-walls base compiler.
## Units in the input YAML-subset blueprint are metres (X east, Z south).
## Compiles strictly in five ordered passes into Layout text (4 m cells):
##   Pass 1: Protected voids (curved vehicle roads + open plazas)
##   Pass 2: Spawn bunkers + closed rotated building footprints (context-aware facades)
##   Pass 3: Upper floor slabs parented to buildings + snapped bridges + 8 m ramps
##   Pass 4: Dedicated objective theaters (open basin + multi-level interior atrium)
##   Pass 5: Tactical cover islands inside plazas and along road shoulders

const CELL: float = Layout.CELL
const COVER_MAX_GAP: float = 12.0
## Buildings and spawns must stand this far inside the boundary.
const CONTAINMENT: float = 2.0
## How far past its middle a spawn bunker's front hood reaches.
const HOOD_REACH: float = 2.5

var errors: Array[String] = []
var warnings: Array[String] = []
var stats: Dictionary = {}

var _out: PackedStringArray = PackedStringArray()
var _boundary: PackedVector2Array = PackedVector2Array()
var _ground_size: Vector2 = Vector2(160.0, 160.0)
var _roads: Array[Dictionary] = []
var _plazas: Array[Dictionary] = []
var _void_polys: Array[PackedVector2Array] = []
var _buildings: Dictionary[String, Dictionary] = {}
var _building_polys: Array[PackedVector2Array] = []
var _spawns: Dictionary[String, Dictionary] = {}
var _objectives: Array[Dictionary] = []
var _upper_polys: Array[PackedVector2Array] = []
var _upper_openings: Dictionary[String, Array] = {}
var _bridge_rects: Array[Dictionary] = []
var _ramp_polys: Array[PackedVector2Array] = []
var _no_cover_pts: Array[Dictionary] = []
var _defender: String = "red"
var _rejected_walls: int = 0
var _upper_clipped: int = 0
var _upper_floating: int = 0
var _dangling_ground: int = 0
var _bridge_min_width: float = INF


func compile(text: String) -> String:
	errors.clear()
	warnings.clear()
	stats.clear()
	_out.clear()
	_boundary = PackedVector2Array()
	_roads.clear()
	_plazas.clear()
	_void_polys.clear()
	_buildings.clear()
	_building_polys.clear()
	_spawns.clear()
	_objectives.clear()
	_upper_polys.clear()
	_upper_openings.clear()
	_bridge_rects.clear()
	_ramp_polys.clear()
	_no_cover_pts.clear()
	_defender = "red"
	_rejected_walls = 0
	_upper_clipped = 0
	_upper_floating = 0
	_dangling_ground = 0
	_bridge_min_width = INF

	var data: Dictionary = SpaceYaml.parse(text, errors)
	if not errors.is_empty():
		return ""

	_defender = str(data.get("defender", "red"))
	_pass1_voids(data)
	if not errors.is_empty():
		return ""

	_emit_header()
	_pass2_spawns_and_buildings(data)
	# Clean corner-to-corner curtains (joining building corners / boundary berm; zero dangling ends).
	for c_var: Variant in data.get("curtains", []):
		var c: Dictionary = c_var
		var a := _to_vec2(c.get("from", [0, 0]))
		var b := _to_vec2(c.get("to", [0, 0]))
		var kind: String = str(c.get("kind", "wall"))
		_emit_seg(kind, a, b, 0, true)

	_pass3_upper_and_bridges(data)
	_pass4_objectives(data)
	_pass5_cover_islands(data)
	# Proven routes: {to: objective, team: blue, turns: [x, z, x, z, ...]}.
	for route: Dictionary in data.get("routes", []):
		var turns: PackedStringArray = PackedStringArray()
		for value: Variant in route["turns"]:
			turns.append(str(int(value)))
		_out.append("route %s %s %s" % [route["to"], route["team"], " ".join(turns)])
	# Containers and closed sheds, each [x, z, degrees, how many high, floor, length, width].
	for spot: Variant in data.get("containers", []):
		var values: Array = spot
		var module: String = "stack" if int(values[3]) > 1 else "container"
		var size: Vector2 = Vector2(float(values[5]), float(values[6]))
		_emit_plate(module, _to_vec2(values), size, float(values[2]), int(values[4]))
	# Islands placed by hand or by the solver, each [x, z, degrees].
	for island: Variant in data.get("islands", []):
		var values: Array = island
		_emit_cover_island(_to_vec2(values), float(values[2]), true)

	stats = {
		"base": str(data.get("base", "unnamed")),
		"buildings": _buildings.size(),
		"roads": _roads.size(),
		"plazas": _plazas.size(),
		"bridges": _bridge_rects.size(),
		"bridge_min_width": 0.0 if _bridge_min_width == INF else _bridge_min_width,
		"upper_slabs": _upper_polys.size(),
		"ramps": _ramp_polys.size(),
		"rejected_void_walls": _rejected_walls,
		"upper_clipped": _upper_clipped,
		"upper_floating": _upper_floating,
		"dangling_ground": _dangling_ground,
	}
	return "\n".join(_out) + "\n"


static func is_space_blueprint(text: String) -> bool:
	for raw: String in text.split("\n"):
		var line: String = raw.get_slice("#", 0).strip_edges()
		if line.is_empty():
			continue
		return line.begins_with("base:")
	return false


## The boundary a blueprint describes.
static func outline(data: Dictionary) -> PackedVector2Array:
	var spec: Variant = data.get("boundary", null)
	var found: PackedVector2Array = PackedVector2Array()
	if spec is Array:
		for point: Variant in spec as Array:
			found.append(_to_vec2(point))
	elif spec is String and (spec as String).begins_with("polygon_"):
		found = SpaceGeom.make_organic_boundary(spec as String)
	else:
		found = SpaceGeom.make_organic_boundary("polygon_organic(radius=76, sides=12, seed=42)")
	# `north_clip: 50` cuts the outline off at z = -50, dropping ground nobody fights over.
	var clip: float = float(data.get("north_clip", 0.0))
	if clip > 0.0:
		for i: int in found.size():
			found[i].y = maxf(found[i].y, -clip)
	return found


# ---------------------------------------------------------------------------
# Pass 1: Protected Voids First (Zero FULL WALL allowed inside)
# ---------------------------------------------------------------------------
func _pass1_voids(data: Dictionary) -> void:
	_boundary = outline(data)
	var max_abs: float = 40.0
	for p: Vector2 in _boundary:
		max_abs = maxf(max_abs, maxf(absf(p.x), absf(p.y)))
	var half_cells: int = maxi(ceili((max_abs + 2.0) / CELL), 20)
	_ground_size = Vector2(half_cells * 2.0 * CELL, half_cells * 2.0 * CELL)

	var voids: Dictionary = data.get("voids", {})
	for r_var: Variant in voids.get("roads", []):
		var r: Dictionary = r_var
		var width: float = float(r.get("width", 12.0))
		var pts: Array[Vector2] = []
		for pt: Variant in r.get("pts", []):
			pts.append(_to_vec2(pt))
		if pts.size() < 2:
			errors.append("road '%s' needs at least 2 points" % str(r.get("id", "?")))
			return
		var seg_polys: Array[PackedVector2Array] = []
		for i: int in range(1, pts.size()):
			var seg_poly := _thick_segment_poly(pts[i - 1], pts[i], width)
			seg_polys.append(seg_poly)
			_void_polys.append(seg_poly)
		for i: int in range(1, pts.size() - 1):
			var disc := _disc_poly(pts[i], width * 0.5, 8)
			seg_polys.append(disc)
			_void_polys.append(disc)
		_roads.append(
			{"id": str(r.get("id", "road")), "width": width, "pts": pts, "polys": seg_polys}
		)

	for p_var: Variant in voids.get("plazas", []):
		var p: Dictionary = p_var
		var pos := _to_vec2(p.get("pos", [0, 0]))
		var size := _to_vec2(p.get("size", [24, 24]))
		var angle: float = float(p.get("angle", 0.0))
		var poly := _obb_poly(pos, size, angle)
		_void_polys.append(poly)
		var entry := {
			"id": str(p.get("id", "plaza")),
			"pos": pos,
			"size": size,
			"angle": angle,
			"poly": poly,
			"objective": str(p.get("objective", "")),
			"cover_spacing": float(p.get("cover_spacing", 11.0)),
			"no_cover": bool(p.get("no_cover", false)),
		}
		_plazas.append(entry)
		if entry["objective"] != "":
			_objectives.append(
				{
					"name": str(entry["objective"]).to_lower(),
					"pos": pos,
					"kind": "plaza",
					"plaza": entry
				}
			)


func _emit_header() -> void:
	var gw: int = roundi(_ground_size.x / CELL)
	var gd: int = roundi(_ground_size.y / CELL)
	_out.append("ground %d %d" % [gw, gd])
	_out.append("defender %s" % _defender)
	var bparts := PackedStringArray()
	for p: Vector2 in _boundary:
		bparts.append("%.2f %.2f" % [p.x / CELL, p.y / CELL])
	_out.append("boundary %s" % " ".join(bparts))


# ---------------------------------------------------------------------------
# Pass 2: Spawn Bunkers + Closed Building Footprints
# ---------------------------------------------------------------------------
func _pass2_spawns_and_buildings(data: Dictionary) -> void:
	var spawns_dict: Dictionary = data.get("spawns", {})
	for team: String in ["blue", "red"]:
		if not spawns_dict.has(team):
			errors.append("missing spawn '%s'" % team)
			return
		var s: Dictionary = spawns_dict[team]
		var pos := _to_vec2(s.get("pos", [0, 62 if team == "blue" else -62]))
		var size := _to_vec2(s.get("size", [28, 14]))
		var angle: float = float(s.get("angle", 0.0))
		var exits: Array = s.get("exits", [])
		_spawns[team] = {"pos": pos, "size": size, "angle": angle, "exits": exits}
		_out.append("spawn %s %.2f 0 %.2f" % [team, pos.x / CELL, pos.y / CELL])
		_no_cover_pts.append({"pos": pos, "radius": maxf(size.x, size.y) * 0.65})
		_require_inside("%s spawn" % team, _obb_poly(pos, size, angle))
		_emit_spawn_bunker(team, pos, size, angle, exits)

	var defender_spawn: Vector2 = _spawns[_defender]["pos"]
	var attacker_team: String = "blue" if _defender == "red" else "red"
	var attacker_spawn: Vector2 = _spawns[attacker_team]["pos"]

	for b_var: Variant in data.get("buildings", []):
		var b: Dictionary = b_var
		var id: String = str(b.get("id", "b%d" % _buildings.size()))
		var pos := _to_vec2(b.get("pos", [0, 0]))
		var size := _to_vec2(b.get("size", [16, 12]))
		var angle: float = float(b.get("angle", 0.0))
		var floors: int = int(b.get("floors", 1))
		var poly := _obb_poly(pos, size, angle)
		_require_inside("building '%s'" % id, poly)
		var bdata: Dictionary = {
			"id": id,
			"pos": pos,
			"size": size,
			"angle": angle,
			"floors": floors,
			"poly": poly,
			"facade_low": b.get("facade_low", null),
			"facade_full": b.get("facade_full", []),
			"doors": b.get("doors", []),
			"overlook": b.get("overlook", []),
			"ramps": b.get("ramps", []),
			"objective": str(b.get("objective", "")),
			"atrium": b.get("atrium", null),
			"dividers": b.get("dividers", []),
			"props": b.get("props", []),
			"upper_bulkheads": b.get("upper_bulkheads", []),
			"upper_open_sides": b.get("upper_open_sides", []),
			"upper_height_wall": bool(b.get("upper_height_wall", false)),
			"no_upper_rail": b.get("no_upper_rail", []),
		}
		_buildings[id] = bdata
		_building_polys.append(poly)
		_upper_openings[id] = []
		if bdata["objective"] != "":
			(
				_objectives
				. append(
					{
						"name": str(bdata["objective"]).to_lower(),
						"pos": pos,
						"kind": "atrium",
						"building": bdata,
					}
				)
			)
		_emit_building_ground(bdata, defender_spawn, attacker_spawn)
		_no_cover_pts.append({"pos": pos, "radius": 2.0})


## Records an error if any corner of a footprint is outside the boundary or too close to it.
func _require_inside(what: String, poly: PackedVector2Array) -> void:
	for corner: Vector2 in poly:
		if not _inside_boundary(corner, CONTAINMENT):
			errors.append("%s leaves the boundary at (%.0f, %.0f)" % [what, corner.x, corner.y])
			return


func _emit_spawn_bunker(
	team: String, pos: Vector2, size: Vector2, angle: float, _exits: Array
) -> void:
	var poly := _obb_poly(pos, size, angle)
	_building_polys.append(poly)
	# Integral welded L-vestibule bunker: zero detached baffle walls, JOINS == ~100%.
	# Front faces midfield; rear faces team cliff. Three wide exits (W, E, front-lateral)
	# overlap internal solid walls so zero >16 m enemy ray can see into spawn.
	var hw: float = size.x * 0.5
	var hd: float = size.y * 0.5
	var f_sign: float = -1.0 if team == "blue" else 1.0
	var rear_y: float = -f_sign * hd
	var front_y: float = f_sign * hd
	var vest_y: float = f_sign * (hd + 7.5)
	var wing_x: float = hw + 4.8
	var side_gap: float = 4.2
	var door_w: float = 5.5
	var p := func(lx: float, ly: float) -> Vector2:
		return _clamp_inside_boundary(_local_to_world(pos, angle, Vector2(lx, ly)), 1.5)

	# Continuous rear wall extending into both welded outer flank wings (blocks horizontal rays).
	_emit_seg("screen", p.call(-wing_x, rear_y), p.call(wing_x, rear_y), 0, false)
	_emit_seg("screen", p.call(-wing_x, rear_y), p.call(-wing_x, front_y + f_sign * 3.0), 0, false)
	_emit_seg("screen", p.call(wing_x, rear_y), p.call(wing_x, front_y + f_sign * 3.0), 0, false)

	# Side bunker walls with wide 4.5 m openings near the rear into the welded flank wings.
	_emit_seg("screen", p.call(-hw, rear_y), p.call(-hw, rear_y + f_sign * 1.2), 0, false)
	_emit_seg(
		"screen", p.call(-hw, rear_y + f_sign * (1.2 + side_gap)), p.call(-hw, vest_y), 0, false
	)
	_emit_seg("screen", p.call(hw, rear_y), p.call(hw, rear_y + f_sign * 1.2), 0, false)
	_emit_seg(
		"screen", p.call(hw, rear_y + f_sign * (1.2 + side_gap)), p.call(hw, front_y), 0, false
	)

	# Front wall with offset doorway (west side) overlapped by the welded L-vestibule hood
	# extending from (-hw, vest_y) to just past the middle. That is as far as a line through the
	# doorway to anyone inside can reach, so a longer hood only adds a detour to every front route.
	_emit_seg("screen", p.call(-hw, front_y), p.call(-hw + 2.0, front_y), 0, false)
	_emit_seg("screen", p.call(-hw + 2.0 + door_w, front_y), p.call(hw, front_y), 0, false)
	_emit_seg("screen", p.call(-hw, vest_y), p.call(HOOD_REACH, vest_y), 0, false)
	_no_cover_pts.append({"pos": p.call(0.0, vest_y), "radius": 4.0})
	_no_cover_pts.append({"pos": p.call(-wing_x, pos.y * 0.0), "radius": 2.5})
	_no_cover_pts.append({"pos": p.call(wing_x, pos.y * 0.0), "radius": 2.5})


func _emit_building_ground(b: Dictionary, defender_spawn: Vector2, attacker_spawn: Vector2) -> void:
	var pos: Vector2 = b["pos"]
	var size: Vector2 = b["size"]
	var angle: float = b["angle"]
	var is_atrium: bool = b["objective"] != "" or b["atrium"] != null
	var explicit_low: Variant = b["facade_low"]
	var explicit_full: Array = b["facade_full"]
	var doors_spec: Array = b["doors"]

	var door_map: Dictionary = {}
	for d_var: Variant in doors_spec:
		var d: Dictionary = d_var
		var side: String = str(d.get("side", "S"))
		if not door_map.has(side):
			door_map[side] = []
		(door_map[side] as Array).append(
			{"offset": float(d.get("offset", 0.0)), "width": float(d.get("width", 4.0))}
		)

	# Auto-ensure at least 4 staggered entrances on an atrium objective building.
	if is_atrium and door_map.size() < 4:
		var staggers: Dictionary = {"N": -4.0, "S": 4.0, "W": 3.0, "E": -3.0}
		for s: String in ["N", "E", "S", "W"]:
			if not door_map.has(s):
				door_map[s] = [{"offset": float(staggers[s]), "width": 4.5}]

	for side: String in ["N", "E", "S", "W"]:
		var edge: Dictionary = _box_edge(pos, size, angle, side)
		var a: Vector2 = edge["a"]
		var bpt: Vector2 = edge["b"]
		var n: Vector2 = edge["normal"]
		var length: float = edge["length"]
		var mid: Vector2 = (a + bpt) * 0.5

		# Context-aware facade selection.
		var is_low_facade: bool = false
		if explicit_low is Array:
			is_low_facade = side in (explicit_low as Array)
		elif not (side in explicit_full):
			var faces_void: bool = (
				_point_near_void(mid + n * 5.0) or _point_near_void(mid + n * 9.0)
			)
			var to_enemy: Vector2 = (
				(defender_spawn - mid).normalized()
				if pos.distance_to(attacker_spawn) < pos.distance_to(defender_spawn)
				else (attacker_spawn - mid).normalized()
			)
			var faces_enemy: bool = n.dot(to_enemy) > 0.65
			is_low_facade = faces_void and not faces_enemy and not is_atrium

		var intervals: Array = []
		if door_map.has(side):
			for d: Dictionary in door_map[side]:
				var w: float = minf(float(d["width"]), length - 3.0)
				var off: float = float(d["offset"])
				var s0: float = clampf(length * 0.5 + off - w * 0.5, 1.5, length - w - 1.5)
				intervals.append(Vector2(s0, s0 + w))
		elif b["floors"] == 1 and length >= 10.0 and is_low_facade:
			# Give single-floor buildings facing a plaza a natural wide central entry.
			var w: float = 4.0
			var s0: float = (length - w) * 0.5
			intervals.append(Vector2(s0, s0 + w))

		intervals.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.x < y.x)
		var dir: Vector2 = (bpt - a).normalized()
		var cursor: float = 0.0
		var spans: Array[Vector2] = []
		for gap: Vector2 in intervals:
			if gap.x > cursor + 0.5:
				spans.append(Vector2(cursor, gap.x))
			cursor = maxf(cursor, gap.y)
		if length > cursor + 0.5:
			spans.append(Vector2(cursor, length))

		for sp: Vector2 in spans:
			var p0: Vector2 = a + dir * sp.x
			var p1: Vector2 = a + dir * sp.y
			var sp_len: float = sp.y - sp.x
			if is_low_facade and sp_len >= 5.0:
				# Windowed firing facade: solid corner piers (2 m) + low_wall sill in the middle.
				var pier: float = minf(2.0, sp_len * 0.25)
				var q0: Vector2 = p0 + dir * pier
				var q1: Vector2 = p1 - dir * pier
				if sp.x < 0.1:
					_emit_seg("wall", p0, q0, 0, true)
				else:
					_emit_seg("low_wall", p0, q0, 0, false)
				_emit_seg("low_wall", q0, q1, 0, false)
				if sp.y > length - 0.1:
					_emit_seg("wall", q1, p1, 0, true)
				else:
					_emit_seg("low_wall", q1, p1, 0, false)
			elif is_low_facade:
				_emit_seg("low_wall", p0, p1, 0, false)
			else:
				_emit_seg("wall", p0, p1, 0, true)

	# Clean internal dividers strictly terminating on exterior walls.
	for div_var: Variant in b["dividers"]:
		var div: Dictionary = div_var
		var axis: String = str(div.get("axis", "X"))
		var off: float = float(div.get("offset", 0.0))
		var gap_pos: float = float(div.get("gap", 0.0))
		var gap_w: float = float(div.get("gap_width", 4.0))
		var half: Vector2 = size * 0.5
		var p_start: Vector2
		var p_end: Vector2
		if axis == "X":
			p_start = _local_to_world(pos, angle, Vector2(-half.x, off))
			p_end = _local_to_world(pos, angle, Vector2(half.x, off))
		else:
			p_start = _local_to_world(pos, angle, Vector2(off, -half.y))
			p_end = _local_to_world(pos, angle, Vector2(off, half.y))
		var dlen: float = p_start.distance_to(p_end)
		var ddir: Vector2 = (p_end - p_start).normalized()
		if gap_w > 0.5:
			var g0: float = clampf(dlen * 0.5 + gap_pos - gap_w * 0.5, 1.0, dlen - gap_w - 1.0)
			var g1: float = g0 + gap_w
			_emit_seg("wall", p_start, p_start + ddir * g0, 0, true)
			_emit_seg("wall", p_start + ddir * g1, p_end, 0, true)
		else:
			_emit_seg("wall", p_start, p_end, 0, true)


# ---------------------------------------------------------------------------
# Pass 3: Bind UPPER Strictly to Building Roofs + Bridges + 8 m Ramps
# ---------------------------------------------------------------------------
func _pass3_upper_and_bridges(data: Dictionary) -> void:
	var bridges_spec: Array = data.get("bridges", [])

	# First register all upper floor slabs (and horseshoe atrium balconies).
	var upper_slabs_by_bldg: Dictionary[String, Array] = {}
	for id: String in _buildings:
		var b: Dictionary = _buildings[id]
		if int(b["floors"]) < 2:
			continue
		var slabs: Array = []
		if b["objective"] != "" or b["atrium"] != null:
			# Multi-level CQB Citadel: horseshoe balcony surrounding a central 12 x 12 m atrium.
			var sz: Vector2 = b["size"]
			var pos: Vector2 = b["pos"]
			var ang: float = b["angle"]
			var wing: float = clampf((sz.x - 10.0) * 0.5, 5.0, 7.0)
			var north_d: float = clampf(sz.y - 12.0, 5.0, 8.0)
			# West wing, East wing, North bridge wing (open South/center overlooking atrium).
			var w_local := Vector2(-sz.x * 0.5 + wing * 0.5, 0.0)
			var e_local := Vector2(sz.x * 0.5 - wing * 0.5, 0.0)
			var n_w: float = sz.x - wing * 2.0
			var n_local := Vector2(0.0, -sz.y * 0.5 + north_d * 0.5)
			(
				slabs
				. append(
					{
						"pos": _local_to_world(pos, ang, w_local),
						"size": Vector2(wing, sz.y),
						"angle": ang,
						"open_inner": "E",
						"bldg": id,
						"is_horseshoe_wing": "W",
					}
				)
			)
			(
				slabs
				. append(
					{
						"pos": _local_to_world(pos, ang, e_local),
						"size": Vector2(wing, sz.y),
						"angle": ang,
						"open_inner": "W",
						"bldg": id,
						"is_horseshoe_wing": "E",
					}
				)
			)
			if n_w >= 4.0:
				(
					slabs
					. append(
						{
							"pos": _local_to_world(pos, ang, n_local),
							"size": Vector2(n_w, north_d),
							"angle": ang,
							"open_inner": "S",
							"bldg": id,
							"is_horseshoe_wing": "N",
						}
					)
				)
		else:
			(
				slabs
				. append(
					{
						"pos": b["pos"],
						"size": b["size"],
						"angle": b["angle"],
						"open_inner": "",
						"bldg": id,
						"is_horseshoe_wing": "",
					}
				)
			)
		upper_slabs_by_bldg[id] = slabs
		for sl: Dictionary in slabs:
			_emit_plate("floor", sl["pos"], sl["size"], sl["angle"], 1)
			_upper_polys.append(_obb_poly(sl["pos"], sl["size"], sl["angle"]))

	# Bridges snapped strictly onto two Upper Hub edges.
	for br_var: Variant in bridges_spec:
		var br: Dictionary = br_var
		var from_spec: PackedStringArray = str(br.get("from", "")).split(".")
		var to_spec: PackedStringArray = str(br.get("to", "")).split(".")
		if from_spec.size() != 2 or to_spec.size() != 2:
			errors.append("bridge endpoints must be 'building.SIDE'")
			continue
		if not _buildings.has(from_spec[0]) or not _buildings.has(to_spec[0]):
			errors.append(
				"bridge references unknown building '%s' -> '%s'" % [from_spec[0], to_spec[0]]
			)
			continue
		var b_from: Dictionary = _buildings[from_spec[0]]
		var b_to: Dictionary = _buildings[to_spec[0]]
		var e_from: Dictionary = _box_edge(
			b_from["pos"], b_from["size"], b_from["angle"], from_spec[1]
		)
		var e_to: Dictionary = _box_edge(b_to["pos"], b_to["size"], b_to["angle"], to_spec[1])
		var w: float = maxf(4.0, float(br.get("width", 6.0)))
		_bridge_min_width = minf(_bridge_min_width, w)
		var p_a: Vector2 = e_from["mid"]
		var p_b: Vector2 = e_to["mid"]
		var span_vec: Vector2 = p_b - p_a
		var span_len: float = span_vec.length()
		if span_len < 1.0:
			errors.append("bridge between %s and %s is degenerate" % [from_spec[0], to_spec[0]])
			continue
		var br_angle: float = rad_to_deg(span_vec.angle())
		var br_mid: Vector2 = (p_a + p_b) * 0.5
		# Slight overlap (0.4 m) into both hubs guarantees seamless navmesh stitch.
		_emit_plate("floor", br_mid, Vector2(span_len + 0.8, w), br_angle, 1)
		_upper_polys.append(_obb_poly(br_mid, Vector2(span_len + 0.8, w), br_angle))
		_bridge_rects.append({"from": p_a, "to": p_b, "width": w, "angle": br_angle})

		# Cut exact bridge mouth openings in both parent buildings' upper railings.
		var br_dir: Vector2 = span_vec.normalized()
		var br_n: Vector2 = Vector2(-br_dir.y, br_dir.x)
		_upper_openings[from_spec[0]].append({"side": from_spec[1], "pt": p_a, "width": w + 0.5})
		_upper_openings[to_spec[0]].append({"side": to_spec[1], "pt": p_b, "width": w + 0.5})

		# Railings clipped strictly along the bridge long edges.
		var rail_kind: String = (
			"low_wall" if str(br.get("railing", "LOW_WALL")) == "LOW_WALL" else "wall"
		)
		for sign_v: float in [-1.0, 1.0]:
			var off: Vector2 = br_n * (w * 0.5 - 0.15) * sign_v
			_emit_upper_seg(rail_kind, p_a + off, p_b + off)

	# Ramps: 2 wide ramps (default 8 m wide, 8 m run) per upper hub.
	for id: String in upper_slabs_by_bldg:
		var b: Dictionary = _buildings[id]
		var ramp_specs: Array = b["ramps"]
		if ramp_specs.is_empty():
			ramp_specs = _default_ramps(b)
		for r_var: Variant in ramp_specs:
			var r: Dictionary = r_var
			var side: String = str(r.get("side", "S"))
			var width: float = float(r.get("width", 8.0))
			var run: float = float(r.get("run", 8.0))
			var off: float = float(r.get("offset", 0.0))
			var edge: Dictionary = _box_edge(b["pos"], b["size"], b["angle"], side)
			var tangent: Vector2 = (edge["b"] - edge["a"]).normalized()
			var outward: Vector2 = edge["normal"]
			var top_pt: Vector2 = edge["mid"] + tangent * off
			var ramp_center: Vector2 = top_pt + outward * (run * 0.5)
			# Kit ramp rises toward local -Z (so local +Z = outward/downhill).
			var yaw_rad: float = atan2(outward.x, outward.y)
			var ramp_angle_deg: float = -rad_to_deg(yaw_rad)
			_emit_plate_yaw("bank", ramp_center, Vector2(width, run), yaw_rad, 0)
			_ramp_polys.append(_obb_poly(ramp_center, Vector2(width, run), ramp_angle_deg))
			# Cut exact mouth opening on the upper edge where the ramp meets the hub.
			_upper_openings[id].append({"side": side, "pt": top_pt, "width": width + 0.4})
			# Keep cover off the ramp landing/foot.
			_no_cover_pts.append({"pos": top_pt + outward * (run + 2.5), "radius": width * 0.6})
			_no_cover_pts.append({"pos": ramp_center, "radius": maxf(width, run) * 0.6})

	# Finally emit upper parapets / bulkheads strictly along each slab's perimeter.
	for id: String in upper_slabs_by_bldg:
		var b: Dictionary = _buildings[id]
		var no_rail: Array = b["no_upper_rail"]
		var bulk_sides: Array = b["upper_bulkheads"]
		var openings: Array = _upper_openings[id]
		var slabs: Array = upper_slabs_by_bldg[id]
		for sl: Dictionary in slabs:
			var wing: String = str(sl["is_horseshoe_wing"])
			for side: String in ["N", "E", "S", "W"]:
				if side in no_rail:
					continue
				# Skip internal seams between horseshoe balcony wings so players walk freely around it.
				if wing == "N" and side in ["W", "E"]:
					continue
				if wing == "W" and side == "E":
					var e_inner := _box_edge(sl["pos"], sl["size"], sl["angle"], "E")
					_emit_horseshoe_inner_rail(e_inner, b["size"].y, sl["size"].y, true)
					continue
				if wing == "E" and side == "W":
					var w_inner := _box_edge(sl["pos"], sl["size"], sl["angle"], "W")
					_emit_horseshoe_inner_rail(w_inner, b["size"].y, sl["size"].y, false)
					continue
				if wing == "N" and side == "S":
					var s_inner := _box_edge(sl["pos"], sl["size"], sl["angle"], "S")
					_emit_clipped_edge("low_wall", s_inner, openings, side)
					continue
				# Skip wing ends tucked under the north horseshoe bridge wing.
				if wing in ["W", "E"] and side == "N":
					var n_edge := _box_edge(sl["pos"], sl["size"], sl["angle"], "N")
					_emit_clipped_edge("low_wall", n_edge, openings, side)
					continue
				var edge := _box_edge(sl["pos"], sl["size"], sl["angle"], side)
				var kind: String = "wall" if side in bulk_sides else "low_wall"
				# Horseshoe outer E/W/S edges use openings matched to the building's side.
				_emit_clipped_edge(kind, edge, openings, side)


func _emit_horseshoe_inner_rail(
	edge: Dictionary, full_d: float, _sl_d: float, _is_west: bool
) -> void:
	# Leave the north end open where the wing meets the North horseshoe deck.
	var north_cut: float = clampf(full_d - 12.0, 4.0, 8.0)
	var a: Vector2 = edge["a"]
	var b: Vector2 = edge["b"]
	var dir: Vector2 = (b - a).normalized()
	var length: float = edge["length"]
	# Determine which endpoint is North (smaller Z in local frame).
	if a.y < b.y:
		var start: Vector2 = a + dir * minf(north_cut, length - 2.0)
		_emit_upper_seg("low_wall", start, b)
	else:
		var stop: Vector2 = b - dir * minf(north_cut, length - 2.0)
		_emit_upper_seg("low_wall", a, stop)


func _emit_clipped_edge(kind: String, edge: Dictionary, openings: Array, side: String) -> void:
	var a: Vector2 = edge["a"]
	var b: Vector2 = edge["b"]
	var dir: Vector2 = (b - a).normalized()
	var length: float = edge["length"]
	var cuts: Array[Vector2] = []
	for op: Dictionary in openings:
		if str(op["side"]) != side:
			continue
		var pt: Vector2 = op["pt"]
		var proj: float = (pt - a).dot(dir)
		var perp: float = absf((pt - a).cross(dir))
		if perp > 1.5:
			continue
		var hw: float = float(op["width"]) * 0.5
		var c0: float = clampf(proj - hw, 0.0, length)
		var c1: float = clampf(proj + hw, 0.0, length)
		if c1 - c0 > 0.2:
			cuts.append(Vector2(c0, c1))
	cuts.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.x < y.x)
	var cursor: float = 0.0
	for c: Vector2 in cuts:
		if c.x > cursor + 0.5:
			_emit_upper_seg(kind, a + dir * cursor, a + dir * c.x)
		cursor = maxf(cursor, c.y)
	if length > cursor + 0.5:
		_emit_upper_seg(kind, a + dir * cursor, b)


func _default_ramps(_b: Dictionary) -> Array:
	return [
		{"side": "S", "width": 8.0, "run": 8.0, "offset": 0.0},
		{"side": "N", "width": 8.0, "run": 8.0, "offset": 0.0},
	]


# ---------------------------------------------------------------------------
# Pass 4: Dedicated Objective Theaters
# ---------------------------------------------------------------------------
func _pass4_objectives(_data: Dictionary) -> void:
	for obj: Dictionary in _objectives:
		var pos: Vector2 = obj["pos"]
		_out.append("objective %s %.2f 0 %.2f" % [str(obj["name"]), pos.x / CELL, pos.y / CELL])
		_no_cover_pts.append({"pos": pos, "radius": 4.5})
		if obj["kind"] == "plaza":
			# PUMPS theater: 3 angled LOW_WALL pump blocks inside an OPEN basin.
			var plaza: Dictionary = obj["plaza"]
			var ppos: Vector2 = plaza["pos"]
			var offsets: Array[Vector3] = [
				Vector3(-7.0, -5.0, 22.0),
				Vector3(6.5, -4.5, -18.0),
				Vector3(0.5, 7.5, 10.0),
			]
			for o: Vector3 in offsets:
				var at := ppos + Vector2(o.x, o.y)
				_emit_plate("machine", at, Vector2(4.0, 2.0), o.z, 0)
				_no_cover_pts.append({"pos": at, "radius": 4.5})
		elif obj["kind"] == "atrium":
			# CONTROL theater: clean internal CQB room-ring crates inside atrium.
			var b: Dictionary = obj["building"]
			var bpos: Vector2 = b["pos"]
			var ang: float = b["angle"]
			# Two angled low tactical crate stacks inside the central atrium.
			for lv: Vector3 in [Vector3(-3.0, -2.0, 20.0), Vector3(3.0, 2.5, -20.0)]:
				var at := _local_to_world(bpos, ang, Vector2(lv.x, lv.y))
				_emit_plate("crates", at, Vector2(3.0, 1.5), ang + lv.z, 0)


# ---------------------------------------------------------------------------
# Pass 5: Tactical Cover Islands Inside Open Space
# ---------------------------------------------------------------------------
func _pass5_cover_islands(data: Dictionary) -> void:
	# 1. Compound L-shaped cover islands inside plazas at 10-14 m intervals.
	for plaza: Dictionary in _plazas:
		if bool(plaza["no_cover"]):
			continue
		var pos: Vector2 = plaza["pos"]
		var sz: Vector2 = plaza["size"]
		var ang: float = plaza["angle"]
		var step: float = maxf(9.0, float(plaza["cover_spacing"]))
		var half: Vector2 = sz * 0.5 - Vector2(3.0, 3.0)
		if half.x < 1.0 or half.y < 1.0:
			continue
		var nx: int = maxi(1, floori(sz.x / step))
		var nz: int = maxi(1, floori(sz.y / step))
		for ix: int in nx:
			for iz: int in nz:
				var lx: float = (
					0.0 if nx == 1 else lerpf(-half.x, half.x, float(ix) / float(nx - 1))
				)
				var lz: float = (
					0.0 if nz == 1 else lerpf(-half.y, half.y, float(iz) / float(nz - 1))
				)
				var world_pt := _local_to_world(pos, ang, Vector2(lx, lz))
				if not _can_place_cover(world_pt):
					continue
				var rot: float = ang + float((ix + iz) % 4) * 90.0 + 15.0
				_emit_cover_island(world_pt, rot, (ix + iz) % 2 == 0)

	# 2. Road shoulder jersey barriers (keep center 10 m strictly clear!).
	var barrier_step: float = float(_data_get(data, "road_barrier_spacing", 22.0))
	for r: Dictionary in _roads:
		var pts: Array[Vector2] = r["pts"]
		var w: float = float(r["width"])
		var shoulder_off: float = w * 0.5 - 0.6
		for i: int in range(1, pts.size()):
			var a: Vector2 = pts[i - 1]
			var b: Vector2 = pts[i]
			var seg_len: float = a.distance_to(b)
			var dir: Vector2 = (b - a).normalized()
			var n: Vector2 = Vector2(-dir.y, dir.x)
			var count: int = maxi(1, floori(seg_len / barrier_step))
			for j: int in count:
				var t: float = (float(j) + 0.5) / float(count)
				var base: Vector2 = a.lerp(b, t)
				# Alternate sides along straight segments so roads read cleanly without clutter.
				var sides: Array = [-1.0, 1.0] if (i == 2) else [1.0 if (j % 2 == 0) else -1.0]
				for side_v: Variant in sides:
					var side_s: float = float(side_v)
					var bp: Vector2 = base + n * (shoulder_off * side_s)
					if not _can_place_cover(bp, false):
						continue
					if _point_in_any_poly(bp, _building_polys, 1.5):
						continue
					if not _inside_boundary(bp, 2.5):
						continue
					# Slight angle along road shoulder.
					var bdir: Vector2 = dir.rotated(deg_to_rad(12.0 * side_s))
					_emit_seg("low_wall", bp - bdir * 1.6, bp + bdir * 1.6, 0, false)


static func _data_get(data: Dictionary, key: String, fallback: Variant) -> Variant:
	var cover_cfg: Variant = data.get("cover", null)
	if cover_cfg is Dictionary and (cover_cfg as Dictionary).has(key):
		return (cover_cfg as Dictionary)[key]
	return fallback


func _emit_cover_island(center: Vector2, angle_deg: float, with_crates: bool) -> void:
	var dir := Vector2.from_angle(deg_to_rad(angle_deg))
	var perp := Vector2(-dir.y, dir.x)
	_emit_seg("low_wall", center - dir * 1.8, center + dir * 1.8, 0, false)
	if with_crates:
		var cp: Vector2 = center + perp * 1.1 + dir * 0.6
		_emit_plate("crates", cp, Vector2(2.6, 1.4), angle_deg + 90.0, 0)
	else:
		_emit_seg("low_wall", center + dir * 1.8, center + dir * 1.8 + perp * 2.2, 0, false)
	_no_cover_pts.append({"pos": center, "radius": 3.5})


func _can_place_cover(pt: Vector2, check_roads: bool = true) -> bool:
	if not _inside_boundary(pt, 3.0):
		return false
	if _point_in_any_poly(pt, _building_polys, 2.0):
		return false
	if _point_in_any_poly(pt, _ramp_polys, 2.0):
		return false
	for zone: Dictionary in _no_cover_pts:
		if pt.distance_to(zone["pos"] as Vector2) < float(zone["radius"]):
			return false
	if check_roads:
		for r: Dictionary in _roads:
			var pts: Array[Vector2] = r["pts"]
			var clear_half: float = 5.2
			for i: int in range(1, pts.size()):
				var d := (
					Geometry2D.get_closest_point_to_segment(pt, pts[i - 1], pts[i]).distance_to(pt)
				)
				if d < clear_half:
					return false
	return true


# ---------------------------------------------------------------------------
# Emission Helpers with Hard Invariants
# ---------------------------------------------------------------------------
func _emit_seg(kind: String, a: Vector2, b: Vector2, level: int, check_voids: bool) -> void:
	if a.distance_to(b) < 0.6:
		return
	if level == 0 and check_voids and kind in ["wall", "screen"]:
		var mid: Vector2 = (a + b) * 0.5
		if _point_in_any_poly(mid, _void_polys, -0.5):
			_rejected_walls += 1
			warnings.append(
				"rejected %s inside protected void at (%.1f, %.1f)" % [kind, mid.x, mid.y]
			)
			return
	_out.append(
		(
			"segment %s %.3f %.3f %.3f %.3f %d"
			% [kind, a.x / CELL, a.y / CELL, b.x / CELL, b.y / CELL, level]
		)
	)


func _emit_upper_seg(kind: String, a: Vector2, b: Vector2) -> void:
	if a.distance_to(b) < 0.6:
		return
	# Strict Footprint Clipping: verify endpoints and midpoint stay on UPPER_FLOOR_UNION.
	var mid: Vector2 = (a + b) * 0.5
	var ok_a: bool = _point_on_poly_union(a, _upper_polys, 0.35)
	var ok_b: bool = _point_on_poly_union(b, _upper_polys, 0.35)
	var ok_m: bool = _point_on_poly_union(mid, _upper_polys, 0.35)
	if not (ok_a and ok_b and ok_m):
		_upper_clipped += 1
		return
	_out.append(
		"segment %s %.3f %.3f %.3f %.3f 1" % [kind, a.x / CELL, a.y / CELL, b.x / CELL, b.y / CELL]
	)


func _emit_plate(module: String, pos: Vector2, size: Vector2, angle_deg: float, level: int) -> void:
	# Convert XZ clockwise-down angle_deg to Godot Y-yaw rad.
	var yaw_rad: float = -deg_to_rad(angle_deg)
	_emit_plate_yaw(module, pos, size, yaw_rad, level)


func _emit_plate_yaw(
	module: String, pos: Vector2, size: Vector2, yaw_rad: float, level: int
) -> void:
	(
		_out
		. append(
			(
				"plate %s %.3f %d %.3f %.3f %.3f %.3f"
				% [
					module,
					pos.x / CELL,
					level,
					pos.y / CELL,
					size.x / CELL,
					size.y / CELL,
					rad_to_deg(yaw_rad),
				]
			)
		)
	)


# ---------------------------------------------------------------------------
# Geometry Helpers
# ---------------------------------------------------------------------------
static func _local_to_world(origin: Vector2, angle_deg: float, local_pt: Vector2) -> Vector2:
	return SpaceGeom.local_to_world(origin, angle_deg, local_pt)


static func _obb_poly(center: Vector2, size: Vector2, angle_deg: float) -> PackedVector2Array:
	return SpaceGeom.obb_poly(center, size, angle_deg)


static func _box_edge(center: Vector2, size: Vector2, angle_deg: float, side: String) -> Dictionary:
	return SpaceGeom.box_edge(center, size, angle_deg, side)


static func _thick_segment_poly(a: Vector2, b: Vector2, width: float) -> PackedVector2Array:
	return SpaceGeom.thick_segment_poly(a, b, width)


static func _disc_poly(center: Vector2, radius: float, segs: int) -> PackedVector2Array:
	return SpaceGeom.disc_poly(center, radius, segs)


func _point_near_void(pt: Vector2) -> bool:
	return SpaceGeom.point_in_any_poly(pt, _void_polys, 1.0)


func _clamp_inside_boundary(pt: Vector2, margin: float) -> Vector2:
	if _inside_boundary(pt, margin):
		return pt
	var p := pt
	for _it: int in 12:
		if _inside_boundary(p, margin):
			return p
		p = p.move_toward(Vector2.ZERO, 1.0)
	return p


func _inside_boundary(pt: Vector2, margin: float) -> bool:
	if _boundary.is_empty():
		return true
	if not Geometry2D.is_point_in_polygon(pt, _boundary):
		return false
	for i: int in _boundary.size():
		if (
			Geometry2D.get_closest_point_to_segment(pt, _boundary[i - 1], _boundary[i]).distance_to(
				pt
			)
			< margin
		):
			return false
	return true


static func _point_in_any_poly(pt: Vector2, polys: Array[PackedVector2Array], grow: float) -> bool:
	return SpaceGeom.point_in_any_poly(pt, polys, grow)


static func _point_on_poly_union(pt: Vector2, polys: Array[PackedVector2Array], tol: float) -> bool:
	return SpaceGeom.point_in_any_poly(pt, polys, tol)


static func _to_vec2(v: Variant) -> Vector2:
	return SpaceYaml.to_vec2(v)
