class_name PlanImage
extends RefCounted
## A layout seen from above with the checker's findings on it. Blue's end is at the bottom.
## Drawn pixel by pixel so it works without graphics.

enum Layer { BOTH, GROUND_ONLY, UPPER }

const SIZE: Vector2i = Vector2i(924, 784)
## Room for the drawing; the legend sits to its right.
const PLAN: Vector2i = Vector2i(672, 756)
const MARGIN: int = 14

const BACKGROUND: Color = Color(0.08, 0.09, 0.1)
const GROUND: Color = Color(0.17, 0.18, 0.19)
const GRID: Color = Color(0.23, 0.24, 0.26)
const LOW: Color = Color("#b2a680")
const HIGH: Color = Color("#dbded6")
const DECK: Color = Color(0.36, 0.4, 0.47)
const WOOD: Color = Color("#dd8347")
const COVER: Color = Color(0.45, 0.85, 0.5)
const SIGHT: Color = Color(1.0, 0.85, 0.2)
const VIEW: Color = Color("#52e4e9")
const OVERLOOK: Color = Color(0.95, 0.3, 0.9)
const GOAL: Color = Color(1.0, 1.0, 1.0)
const TEAM: Array[Color] = [Color("#4d99ff"), Color(1.0, 0.36, 0.3)]

## Three by five pixel letters, one bit per pixel, rows top to bottom.
const FONT: Dictionary[String, String] = {
	"A": "010101111101101",
	"B": "110101110101110",
	"C": "011100100100011",
	"D": "110101101101110",
	"E": "111100110100111",
	"F": "111100110100100",
	"G": "011100101101011",
	"H": "101101111101101",
	"I": "111010010010111",
	"J": "001001001101010",
	"K": "101101110101101",
	"L": "100100100100111",
	"M": "101111111101101",
	"N": "110101101101101",
	"O": "010101101101010",
	"P": "110101110100100",
	"Q": "010101101110011",
	"R": "110101110101101",
	"S": "011100010001110",
	"T": "111010010010010",
	"U": "101101101101111",
	"V": "101101101101010",
	"W": "101101111111101",
	"X": "101101010101101",
	"Y": "101101010010010",
	"Z": "111001010100111",
	"0": "111101101101111",
	"1": "010110010010111",
	"2": "110001010100111",
	"3": "110001010001110",
	"4": "101101111001001",
	"5": "111100110001110",
	"6": "011100111101111",
	"7": "111001010010010",
	"8": "111101111101111",
	"9": "111101111001110",
	".": "000000000000010",
	"-": "000000111000000",
	"_": "000000000000111",
}

var _layer: Layer
var _image: Image = Image.create_empty(SIZE.x, SIZE.y, false, Image.FORMAT_RGBA8)
var _ground: Vector2
## Pixels per metre.
var _scale: float


static func draw(layout: Layout, kit: Kit, check: LayoutCheck, layer: Layer = Layer.BOTH) -> Image:
	var plan: PlanImage = PlanImage.new()
	plan._layer = layer
	plan._ground = layout.ground
	plan._scale = floorf(minf(PLAN.x / layout.ground.x, PLAN.y / layout.ground.y))
	plan._image.fill(BACKGROUND)
	plan._floor()
	plan._outline(layout.boundary)
	plan._exposure(check)
	plan._modules(layout, kit)
	plan._findings(check)
	plan._places(layout)
	plan._legend(check)
	return plan._image


## Where a world position lands on the image.
func pixel(at: Vector3) -> Vector2i:
	var flat: Vector2 = Vector2(at.x, at.z) + _ground * 0.5
	return Vector2i(flat * _scale) + Vector2i(MARGIN, MARGIN)


func _floor() -> void:
	var size: Vector2i = Vector2i(_ground * _scale)
	_image.fill_rect(Rect2i(Vector2i(MARGIN, MARGIN), size), GROUND)
	# One line per layout cell.
	for x: int in range(0, int(_ground.x) + 1, int(Layout.CELL)):
		_image.fill_rect(Rect2i(MARGIN + int(x * _scale), MARGIN, 1, size.y), GRID)
	for z: int in range(0, int(_ground.y) + 1, int(Layout.CELL)):
		_image.fill_rect(Rect2i(MARGIN, MARGIN + int(z * _scale), size.x, 1), GRID)


## Tints each spot that can fire into a spawn with that team's colour.
func _exposure(check: LayoutCheck) -> void:
	for team: int in check.exposed.size():
		for spot: Vector3 in check.exposed[team]:
			var corner: Vector2i = pixel(spot) + Vector2i(-7 + team * 7, -4)
			_image.fill_rect(Rect2i(corner, Vector2i(6, 6)), GROUND.lerp(TEAM[team], 0.45))


## Boxes and ramps, lowest first so that what is higher covers what is under it.
func _modules(layout: Layout, kit: Kit) -> void:
	var pieces: Array[Kit.Piece] = []
	## How high each piece reaches above the floor its module stands on.
	var reach: Dictionary[Kit.Piece, float] = {}
	for placement: Layout.Placement in layout.placements:
		if _layer == Layer.GROUND_ONLY and placement.at.y >= 3:
			continue
		if _layer == Layer.UPPER and placement.at.y < 3 and placement.module != "bank":
			continue
		for piece: Kit.Piece in placement.pieces(kit):
			# Cut the plan at head height so lintels leave visible openings.
			if placement.module == "doorway" and piece.name == "lintel":
				continue
			if placement.module == "window" and piece.name == "lintel":
				continue
			if placement.module == "gantry":
				continue
			pieces.append(piece)
			reach[piece] = _top(piece) - placement.at.y
	pieces.sort_custom(func(a: Kit.Piece, b: Kit.Piece) -> bool: return _top(a) < _top(b))
	for piece: Kit.Piece in pieces:
		if piece.ramp:
			_ramp(piece)
		else:
			_box(piece, reach[piece])


static func _top(piece: Kit.Piece) -> float:
	return piece.at.y + piece.size.y * (1.0 if piece.ramp else 0.5)


func _box(piece: Kit.Piece, reach: float) -> void:
	var half: Vector3 = Vector3(piece.size.x, 0.0, piece.size.z) * 0.5
	var from: Vector2i = pixel(piece.at - half)
	var size: Vector2i = (pixel(piece.at + half) - from).max(Vector2i(3, 3))
	var color: Color = LOW if reach <= 1.6 else HIGH
	if piece.material == &"wood":
		color = WOOD
	if piece.segment:
		if piece.name == "rock":
			color = Color("#687862")
		elif (
			piece.name == "slab"
			or piece.name == "deck"
			or (piece.name == "block" and piece.size.x >= 4 and reach <= 1.6)
		):
			color = DECK
		if piece.size.z >= 1.2 and piece.name != "rock":
			var basis := Basis(Vector3.UP, piece.yaw)
			var hx := basis * Vector3(piece.size.x * 0.5, 0.0, 0.0)
			var hz := basis * Vector3(0.0, 0.0, piece.size.z * 0.5)
			var quad := PackedVector2Array(
				[
					Vector2(pixel(piece.at - hx - hz)),
					Vector2(pixel(piece.at + hx - hz)),
					Vector2(pixel(piece.at + hx + hz)),
					Vector2(pixel(piece.at - hx + hz)),
				]
			)
			_fill_quad(quad, color)
			return
		var axis := Vector3.RIGHT.rotated(Vector3.UP, piece.yaw) * piece.size.x * 0.5
		_line(
			pixel(piece.at - axis),
			pixel(piece.at + axis),
			color,
			maxi(3, roundi(piece.size.z * _scale))
		)
		return
	# Wide slabs are floors to stand on, not walls.
	if (
		piece.name == "slab"
		or (piece.name == "block" and piece.size.x >= 4 and reach <= 1.6)
		or piece.name == "deck"
	):
		color = DECK
	_image.fill_rect(Rect2i(from, size), color)


## The slope, with an arrow pointing uphill.
func _ramp(piece: Kit.Piece) -> void:
	var facing_yaw: float = piece.yaw if piece.segment else piece.turn * PI * 0.5
	var facing: Basis = Basis(Vector3.UP, facing_yaw)
	var run: Vector3 = facing * Vector3(0.0, 0.0, -piece.size.z)
	var side: Vector3 = facing * Vector3(piece.size.x * 0.5, 0.0, 0.0)
	if piece.segment:
		var quad := PackedVector2Array(
			[
				Vector2(pixel(piece.at - side)),
				Vector2(pixel(piece.at + side)),
				Vector2(pixel(piece.at + side + run)),
				Vector2(pixel(piece.at - side + run)),
			]
		)
		_fill_quad(quad, DECK.darkened(0.2))
	else:
		var one: Vector2i = pixel(piece.at - side)
		var two: Vector2i = pixel(piece.at + side + run)
		_image.fill_rect(Rect2i(one.min(two), (two - one).abs()), DECK.darkened(0.2))
	var tip: Vector3 = piece.at + run * 0.8
	_line(pixel(piece.at + run * 0.2), pixel(tip), HIGH, 2)
	for wing: Vector3 in [side, -side]:
		_line(pixel(tip), pixel(piece.at + run * 0.55 + wing * 0.5), HIGH, 2)


func _findings(check: LayoutCheck) -> void:
	for point: Vector3 in check.firing_points:
		if _layer == Layer.GROUND_ONLY and point.y > 2:
			continue
		if _layer == Layer.UPPER and point.y < 2:
			continue
		_dot(pixel(point), 1, COVER)
	for team: int in check.routes.size():
		var routes: Array = check.routes[team]
		for i: int in routes.size():
			# The first route is the brightest and widest.
			var color: Color = TEAM[team] if i == 0 else TEAM[team].darkened(0.3)
			var route: PackedVector3Array = routes[i]
			for step: int in range(1, route.size()):
				if _layer == Layer.GROUND_ONLY and route[step].y > 2:
					continue
				if _layer == Layer.UPPER and route[step].y < 2:
					continue
				_line(pixel(route[step - 1]), pixel(route[step]), color, 4 if i == 0 else 2)
	if check.sightline.size() == 2 and _layer == Layer.BOTH:
		_line(pixel(check.sightline[0]), pixel(check.sightline[1]), SIGHT, 2)
		for end: Vector3 in check.sightline:
			_dot(pixel(end), 4, SIGHT)
	if _layer != Layer.GROUND_ONLY:
		for i: int in range(1, check.transfer.size()):
			_line(pixel(check.transfer[i - 1]), pixel(check.transfer[i]), VIEW, 3)
		for spot: Vector3 in check.interest.zones:
			if _layer == Layer.UPPER and spot.y < 2:
				continue
			_ring(pixel(spot), 6, OVERLOOK)
			_dot(pixel(spot), 2, OVERLOOK)
	for spot: Vector3 in check.overlooks:
		_ring(pixel(spot), 8, SIGHT)


func _places(layout: Layout) -> void:
	for team: int in layout.spawns.size():
		var at: Vector2i = pixel(layout.spawns[team])
		_ring(at, 12, TEAM[team])
		_text(at + Vector2i(18, -5), Layout.TEAMS[team], TEAM[team], 2)
	for objective: Layout.Objective in layout.objectives:
		var at: Vector2i = pixel(objective.at)
		for i: int in 11:
			_image.fill_rect(Rect2i(at.x - 10 + i, at.y - i, 21 - i * 2, 1), GOAL)
			_image.fill_rect(Rect2i(at.x - 10 + i, at.y + i, 21 - i * 2, 1), GOAL)
		_text(at + Vector2i(14, -5), objective.name, GOAL, 2)


func _legend(check: LayoutCheck) -> void:
	var at: Vector2i = Vector2i(PLAN.x + MARGIN * 2, MARGIN)
	_text(at, ["COMPOSITE", "GROUND", "UPPER"][int(_layer)], GOAL, 3)
	at.y += 36
	var keys: Array[Array] = [
		[TEAM[0], "blue routes"],
		[TEAM[1], "red routes"],
		[COVER, "firing cover"],
		[SIGHT, "longest sight"],
		[VIEW, "upper transfer"],
		[OVERLOOK, "lane overlook"],
		[SIGHT, "dominant view"],
		[GROUND.lerp(TEAM[0], 0.45), "sees blue spawn"],
		[GROUND.lerp(TEAM[1], 0.45), "sees red spawn"],
		[GOAL, "objective"],
		[LOW, "low wall"],
		[HIGH, "full wall"],
		[DECK, "floor or deck"],
		[WOOD, "wood"],
	]
	for key: Array in keys:
		_image.fill_rect(Rect2i(at, Vector2i(14, 10)), key[0])
		_text(at + Vector2i(22, 0), key[1], GOAL, 2)
		at.y += 22
	at.y += 12
	_text(at, "grid %d m" % int(Layout.CELL), GOAL, 2)
	at.y += 22
	_text(at, "errors %d" % check.errors.size(), GOAL, 2)
	at.y += 22
	_text(at, "warnings %d" % check.warnings.size(), GOAL, 2)

	var info := check.interest
	at.y += 40
	_text(at, "ARCHITECTURE", VIEW, 2)
	for label: String in [
		"SCORE %.1f OF 100" % info.score,
		"ACTIVE COVER %.1f PCT" % (100 * info.low_share),
		"RAISED %.1f PCT" % (100 * info.elevated),
		"ACTIVE %.1f PCT" % (100 * info.utilization),
		"LANE VIEWS %d" % info.zones.size(),
		"HUBS %d" % info.hub_count,
		"JOINS %.1f PCT" % (100 * info.coherence)
	]:
		at.y += 22
		_text(at, label, GOAL, 2)
	at.y += 38
	_text(at, "CLEARANCE", VIEW, 2)
	for label: String in [
		"CQB %.1f PCT" % (100 * info.spread.x),
		"LANES %.1f PCT" % (100 * info.spread.y),
		"OPEN %.1f PCT" % (100 * info.spread.z)
	]:
		at.y += 22
		_text(at, label, GOAL, 2)


func _text(at: Vector2i, text: String, color: Color, size: int) -> void:
	for letter: String in text.to_upper():
		var bits: String = FONT.get(letter, "")
		for i: int in bits.length():
			if bits[i] == "1":
				var corner: Vector2i = at + Vector2i(i % 3, floori(i / 3.0)) * size
				_image.fill_rect(Rect2i(corner, Vector2i(size, size)), color)
		at.x += 4 * size


func _line(from: Vector2i, to: Vector2i, color: Color, width: int) -> void:
	var steps: int = maxi(maxi(absi(to.x - from.x), absi(to.y - from.y)), 1)
	var half: Vector2i = Vector2i(width, width) / 2
	for i: int in steps + 1:
		var point: Vector2i = Vector2i(Vector2(from).lerp(Vector2(to), float(i) / steps))
		_image.fill_rect(Rect2i(point - half, Vector2i(width, width)), color)


func _fill_quad(quad: PackedVector2Array, color: Color) -> void:
	var min_x: int = SIZE.x
	var min_y: int = SIZE.y
	var max_x: int = 0
	var max_y: int = 0
	for p: Vector2 in quad:
		min_x = mini(min_x, floori(p.x))
		min_y = mini(min_y, floori(p.y))
		max_x = maxi(max_x, ceili(p.x))
		max_y = maxi(max_y, ceili(p.y))
	min_x = clampi(min_x, 0, SIZE.x - 1)
	min_y = clampi(min_y, 0, SIZE.y - 1)
	max_x = clampi(max_x, 0, SIZE.x - 1)
	max_y = clampi(max_y, 0, SIZE.y - 1)
	for y: int in range(min_y, max_y + 1):
		for x: int in range(min_x, max_x + 1):
			if Geometry2D.is_point_in_polygon(Vector2(x + 0.5, y + 0.5), quad):
				_image.set_pixel(x, y, color)


func _dot(at: Vector2i, radius: int, color: Color) -> void:
	_image.fill_rect(Rect2i(at - Vector2i(radius, radius), Vector2i(radius, radius) * 2), color)


func _ring(at: Vector2i, radius: int, color: Color) -> void:
	var previous: Vector2i = at + Vector2i(radius, 0)
	for i: int in range(1, 17):
		var next: Vector2i = at + Vector2i(Vector2.from_angle(TAU * i / 16.0) * radius)
		_line(previous, next, color, 2)
		previous = next


func _outline(boundary: PackedVector2Array) -> void:
	if boundary.is_empty():
		return
	var polygon := PackedVector2Array()
	for point: Vector2 in boundary:
		polygon.append(pixel(Vector3(point.x, 0, point.y)))
	for y: int in range(MARGIN, MARGIN + int(_ground.y * _scale)):
		for x: int in range(MARGIN, MARGIN + int(_ground.x * _scale)):
			if not Geometry2D.is_point_in_polygon(Vector2(x, y), polygon):
				_image.set_pixel(x, y, BACKGROUND)
