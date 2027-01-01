class_name ContinentMap
extends RefCounted
## Draws a continent from above: shaded land, rivers, hubs, and links as wide as their trade.

const SCALE: int = 4
const SEA: Color = Color(0.09, 0.17, 0.29)
const RIVER: Color = Color(0.33, 0.56, 0.84)
const MODES: Array[Color] = [Color(0.96, 0.62, 0.2), Color(0.45, 0.9, 1.0), Color(0.5, 0.62, 0.85)]
const HUBS: Array[Color] = [
	Color(0.35, 0.95, 1.0),
	Color(0.45, 0.65, 1.0),
	Color(1.0, 0.95, 0.5),
	Color(0.95, 0.4, 0.35),
	Color(0.6, 1.0, 0.45),
]

const BASES: Array[Color] = [
	Color(1.0, 0.55, 0.1), Color(1.0, 1.0, 1.0), Color(0.9, 0.9, 0.2), Color(0.3, 1.0, 0.6)
]


static func draw(land: Terrain, transport: Transport, theatre: Theatre = null) -> Image:
	var image: Image = Image.create(land.side, land.side, false, Image.FORMAT_RGB8)
	for id: int in land.heights.size():
		@warning_ignore("integer_division")
		image.set_pixel(id % land.side, id / land.side, _ground(land, id))
	image.resize(land.side * SCALE, land.side * SCALE, Image.INTERPOLATE_BILINEAR)
	var links: Array[Array] = transport.links()
	links.sort_custom(func(a: Array, b: Array) -> bool: return a[3] < b[3])
	var busiest: float = links[-1][3] if not links.is_empty() else 1.0
	for link: Array in links:
		var share: float = clampf(1.0 + log(link[3] / busiest) / 7.0, 0.0, 1.0)
		var color: Color = MODES[link[2]].darkened(0.45 * (1.0 - share))
		_line(image, _pixel(land, link[0]), _pixel(land, link[1]), 1 + roundi(share * 4.0), color)
	for hub: Hub in transport.hubs:
		_dot(image, _pixel(land, hub.point), 11 - hub.tier * 2, Color.BLACK)
		_dot(image, _pixel(land, hub.point), 9 - hub.tier * 2, HUBS[hub.kind])
	if theatre != null:
		for i: int in theatre.landings.size():
			var at: Vector2i = _pixel(land, theatre.landings[i].point)
			# A pale edge, so that Black shows against the sea.
			_square(image, at, 15, Color.WHITE, 8)
			_square(image, at, 15, Theatre.COLORS[i])
		for site: Theatre.Site in theatre.sites:
			_square(image, _pixel(land, site.hub.point), 9, BASES[site.type])
	return image


## A hollow square around a place.
static func _square(image: Image, at: Vector2i, reach: int, color: Color, width: int = 4) -> void:
	for side: int in [-reach, reach]:
		_line(image, at + Vector2i(-reach, side), at + Vector2i(reach, side), width, color)
		_line(image, at + Vector2i(side, -reach), at + Vector2i(side, reach), width, color)


static func _ground(land: Terrain, id: int) -> Color:
	if land.is_sea(id):
		return SEA
	if land.discharge(id) >= Transport.NAVIGABLE_FLOW:
		return RIVER
	var high: float = land.heights[id]
	var lean: float = land.heights[id + 1] + land.heights[id + land.side] - 2.0 * high
	var dry: float = clampf(1.0 - land.rain[id] / 0.9, 0.0, 1.0)
	var color: Color = Color(0.2, 0.33, 0.2).lerp(Color(0.5, 0.45, 0.3), dry)
	color = color.lerp(Color(0.45, 0.4, 0.36), clampf(high / 1600.0, 0.0, 1.0))
	color = color.lerp(Color(0.92, 0.93, 0.95), smoothstep(1900.0, 2600.0, high))
	return color * clampf(0.8 + lean / land.spacing * 8.0, 0.4, 1.2)


static func _pixel(land: Terrain, id: int) -> Vector2i:
	@warning_ignore("integer_division")
	return Vector2i(id % land.side, id / land.side) * SCALE + Vector2i.ONE * 2


static func _line(image: Image, from: Vector2i, to: Vector2i, width: int, color: Color) -> void:
	var steps: int = maxi(absi(to.x - from.x), absi(to.y - from.y))
	for i: int in steps + 1:
		var at: Vector2i = Vector2i(Vector2(from).lerp(to, float(i) / maxi(steps, 1)).round())
		image.fill_rect(Rect2i(at - Vector2i.ONE * (width >> 1), Vector2i.ONE * width), color)


static func _dot(image: Image, at: Vector2i, radius: int, color: Color) -> void:
	for x: int in range(-radius, radius + 1):
		for y: int in range(-radius, radius + 1):
			if x * x + y * y <= radius * radius:
				image.set_pixelv(
					(at + Vector2i(x, y)).clamp(Vector2i.ZERO, image.get_size() - Vector2i.ONE),
					color
				)
