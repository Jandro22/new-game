class_name CampaignSites
extends RefCounted
## One map position and one ground pad per supply-network site.

const LAYOUTS: Array[String] = [
	"res://assets/layouts/campaign/landing.layout",
	Skirmish.DEPOT_LAYOUT,
	"res://assets/layouts/campaign/urban.layout",
	"res://assets/layouts/campaign/fort.layout",
	"res://assets/layouts/campaign/airfield.layout",
]
const HALVES: Array[float] = [48.0, 80.0, 48.0, 48.0, 64.0]

var pads: Array[Vector4] = []


func _init(continent: Continent, net: SupplyNet) -> void:
	for node: int in net.nodes.size():
		var at: Vector2 = net.nodes[node].at
		var elevation: float = maxf(continent.land.height(at), 1.35)
		pads.append(Vector4(at.x, at.y, elevation, HALVES[net.types[node] + 1]))


func centre(node: int, origin: Vector2, datum: float) -> Vector3:
	var pad: Vector4 = pads[node]
	return Vector3(pad.x - origin.x, pad.z - datum, pad.y - origin.y)


func nearest(at: Vector2, radius: float) -> int:
	var nearest_node: int = -1
	var distance: float = radius * radius
	for node: int in pads.size():
		var pad: Vector4 = pads[node]
		var squared: float = at.distance_squared_to(Vector2(pad.x, pad.y))
		if squared < distance:
			distance = squared
			nearest_node = node
	return nearest_node
