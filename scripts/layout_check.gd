class_name LayoutCheck
extends RefCounted
## Measures a built layout against docs/base-design.md. Errors are broken; warnings are off target.

const EYE: float = 1.65
const CHEST: float = 1.3
const CROUCHED: float = 1.1
const SIGHT_SPACING: int = 3
const RUN_RANGE: Vector2 = Vector2(8.0, 25.0)
const MAX_COVER_GAP: float = 8.0
const COVER_REACH: float = 3.0
const MAX_SIGHTLINE: float = 100.0
## Enemies closer than this to a spawn are inside it, not firing into it.
const SPAWN_ZONE: float = 15.0
## An overlook sees this share of the field and is seen from less than half as much.
const OVERLOOK_SHARE: float = 0.2

## The measurements, one line each.
var lines: Array[String] = []
var errors: Array[String] = []
var warnings: Array[String] = []

## What the measurements found, for drawing. Routes are indexed by team.
var routes: Array[Array] = [[], []]
var covers: Array[Vector3] = []
## Both ends of the longest sightline.
var sightline: Array[Vector3] = []
var overlooks: Array[Vector3] = []
## Spots that can fire into each team's spawn.
var exposed: Array[Array] = [[], []]

var _world: Skirmish
var _grid: RouteGrid = RouteGrid.new()
## Floor points spread out, for sight measurements.
var _spots: Array[Vector3] = []


## `world` must already have checked its cover, so that navigation is ready.
static func run(world: Skirmish, layout: Layout) -> LayoutCheck:
	var check: LayoutCheck = LayoutCheck.new()
	check._world = world
	check.covers = world.cover.points.duplicate()
	check._sample(layout.ground)
	check._size(layout)
	check._objectives(layout)
	check._sightlines()
	check._spawns(layout)
	return check


## Finds every floor a soldier could stand on, on a one metre grid.
func _sample(ground: Vector2) -> void:
	var space: PhysicsDirectSpaceState3D = _world.get_world_3d().direct_space_state
	var map: RID = _world.get_world_3d().navigation_map
	var half: Vector2i = Vector2i(ground * 0.5)
	for x: int in range(-half.x, half.x):
		for z: int in range(-half.y, half.y):
			var top: float = 30.0
			while top > -0.5:
				var from: Vector3 = Vector3(x + 0.5, top, z + 0.5)
				var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(
					from, Vector3(from.x, -0.5, from.z), Skirmish.WALL_LAYER
				)
				query.exclude = [_world.player.get_rid()]
				var hit: Dictionary = space.intersect_ray(query)
				if hit.is_empty():
					break
				var at: Vector3 = hit["position"]
				_add_floor(at, map, x % SIGHT_SPACING == 0 and z % SIGHT_SPACING == 0)
				top = at.y - 0.5


func _add_floor(at: Vector3, map: RID, spread: bool) -> void:
	var near: Vector3 = NavigationServer3D.map_get_closest_point(map, at)
	var rise: float = near.y - at.y
	if Vector2(near.x - at.x, near.z - at.z).length() > 0.3 or rise < -0.1 or rise > 0.8:
		return
	_grid.add(at)
	if spread and _world.reachable(at):
		_spots.append(at)


func _size(layout: Layout) -> void:
	var boxes: int = _world.find_children("*", "StaticBody3D", true, false).size()
	lines.append(
		"%d modules, %d boxes, %d triangles" % [layout.placements.size(), boxes, boxes * 12]
	)
	lines.append(
		"cover: %d usable of %d offered" % [_world.cover.points.size(), _world.cover_offered]
	)
	if _world.cover.points.is_empty():
		errors.append("there is no usable cover")


func _objectives(layout: Layout) -> void:
	if layout.objectives.is_empty():
		errors.append("there is no objective")
	for objective: Layout.Objective in layout.objectives:
		for team: int in Layout.TEAMS.size():
			_approach(objective, team, layout.spawns[team])


func _approach(objective: Layout.Objective, team: int, spawn: Vector3) -> void:
	var title: String = "%s from %s" % [objective.name, Layout.TEAMS[team]]
	var found: Array[PackedVector3Array] = []
	if _world.reachable(objective.at):
		found = _grid.routes(spawn, objective.at)
	# The grid takes the nearest floor, so make sure the route really arrives.
	if found.is_empty() or found[0][found[0].size() - 1].distance_to(objective.at) > 1.5:
		errors.append("%s: no way there" % title)
		return
	var seconds: float = RouteGrid.length_of(found[0]) / Bot.RUN_SPEED
	var gap: float = 0.0
	routes[team].append_array(found)
	for route: PackedVector3Array in found:
		gap = maxf(gap, RouteGrid.cover_gap(route, _world.cover.points, COVER_REACH))
	lines.append(
		"%s: %.1f s run, routes %d, longest cover gap %.0f m" % [title, seconds, found.size(), gap]
	)
	if seconds < RUN_RANGE.x or seconds > RUN_RANGE.y:
		warnings.append("%s: run outside %d to %d s" % [title, RUN_RANGE.x, RUN_RANGE.y])
	if found.size() < RouteGrid.ROUTES_WANTED:
		warnings.append("%s: fewer than %d routes" % [title, RouteGrid.ROUTES_WANTED])
	if gap > MAX_COVER_GAP:
		warnings.append("%s: cover gap over %d m" % [title, MAX_COVER_GAP])


## The longest sightline, and places that see much while being hard to see.
func _sightlines() -> void:
	var sees: PackedInt32Array = PackedInt32Array()
	var seen: PackedInt32Array = PackedInt32Array()
	sees.resize(_spots.size())
	seen.resize(_spots.size())
	var longest: float = 0.0
	var ends: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	for i: int in _spots.size():
		for j: int in _spots.size():
			if i == j:
				continue
			var eye: Vector3 = _spots[i] + Vector3.UP * EYE
			if _world.clear_line(eye, _spots[j] + Vector3.UP * CHEST):
				sees[i] += 1
			if _world.clear_line(eye, _spots[j] + Vector3.UP * CROUCHED):
				seen[j] += 1
			var length: float = _spots[i].distance_to(_spots[j])
			if length > longest and _world.clear_line(eye, _spots[j] + Vector3.UP * EYE):
				longest = length
				ends = [_spots[i], _spots[j]]
	sightline = ends
	lines.append("longest sightline: %.0f m, %s to %s" % [longest, _spot(ends[0]), _spot(ends[1])])
	if longest > MAX_SIGHTLINE:
		warnings.append("a sightline is over %d m" % MAX_SIGHTLINE)
	_overlooks(sees, seen)


func _overlooks(sees: PackedInt32Array, seen: PackedInt32Array) -> void:
	var count: int = 0
	var worst: int = -1
	for i: int in _spots.size():
		if sees[i] < _spots.size() * OVERLOOK_SHARE or seen[i] * 2 >= sees[i]:
			continue
		count += 1
		overlooks.append(_spots[i])
		if worst < 0 or sees[i] - seen[i] > sees[worst] - seen[worst]:
			worst = i
	lines.append("overlooks: %d of %d spots" % [count, _spots.size()])
	if count > 0:
		warnings.append(
			(
				"overlook at %s sees %d spots, seen from %d"
				% [_spot(_spots[worst]), sees[worst], seen[worst]]
			)
		)


## Nothing far outside a spawn should be able to fire into it.
func _spawns(layout: Layout) -> void:
	for team: int in Layout.TEAMS.size():
		var spawn: Vector3 = layout.spawns[team]
		var firing: int = 0
		for spot: Vector3 in _spots:
			if spot.distance_to(spawn) < SPAWN_ZONE:
				continue
			for offset: float in [-6.0, -2.0, 2.0, 6.0]:
				var body: Vector3 = spawn + Vector3(offset, CHEST, 0.0)
				if _world.clear_line(spot + Vector3.UP * EYE, body):
					firing += 1
					exposed[team].append(spot)
					break
		lines.append(
			"%s spawn: exposed to %d of %d spots" % [Layout.TEAMS[team], firing, _spots.size()]
		)
		if firing > 0:
			warnings.append("%s spawn can be fired into from outside" % Layout.TEAMS[team])


static func _spot(at: Vector3) -> String:
	return "(%.0f, %.0f, %.0f)" % [at.x, at.y, at.z]
