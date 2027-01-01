extends GdUnitTestSuite


func test_spatial_queries_match_brute_force() -> void:
	var core: RefCounted = ClassDB.instantiate(&"BotCombatCore") as RefCounted
	assert_object(core).is_not_null()
	if core == null:
		return
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 481
	var points: PackedVector3Array = []
	var teams: PackedInt32Array = []
	var requests: PackedInt32Array = []
	var rolls: PackedFloat64Array = []
	var goals: PackedVector3Array = []
	var fit: PackedInt32Array = []
	var speed: PackedFloat64Array = []
	var tactics: PackedVector3Array = []
	for slot: int in 80:
		var point := Vector3(rng.randf_range(-90, 90), 0, rng.randf_range(-90, 90))
		points.append(point)
		teams.append(slot % 2)
		requests.append(slot)
		rolls.append(0.5)
		goals.append(point + Vector3.FORWARD)
		fit.append(1)
		speed.append(3.0)
		tactics.append(Vector3(Bot.State.MOVE, 1, 0))
	var observed: PackedInt32Array = core.call(
		&"observe", points, points, points, teams, requests, 0.0, 4
	)
	var distant: PackedVector3Array = core.call(
		&"plan_distant", points, goals, teams, rolls, 0.1, 4
	)
	for slot: int in points.size():
		var nearest: int = -1
		var best: float = INF
		var near_distant: int = -1
		var best_distant: float = 85.0 * 85.0
		for other: int in points.size():
			if teams[slot] == teams[other]:
				continue
			var dist: float = points[slot].distance_squared_to(points[other])
			if dist < best:
				best = dist
				nearest = other
			var dist_distant: float = dist + 0.04
			if dist_distant < best_distant:
				best_distant = dist_distant
				near_distant = other
		assert_int(observed[slot]).is_equal(nearest * 2)
		assert_int(int(distant[slot * 2 + 1].x)).is_equal(near_distant)
	points.append(Vector3(200, 0, 200))
	var motion: PackedVector3Array = core.call(
		&"plan_motion", points, goals, fit, speed, tactics, 0.1, 10.0, 4
	)
	for slot: int in goals.size():
		var next: Vector3 = points[slot] + Vector3.FORWARD * 0.3
		var separation := Vector3.ZERO
		for other: int in points.size():
			if other == slot:
				continue
			var away: Vector3 = next - points[other]
			var length: float = away.length()
			if length > 0.001 and length < 10.0:
				separation += away * ((10.0 - length) / length)
		assert_vector(motion[slot * 3 + 1]).is_equal_approx(separation * 0.2, Vector3.ONE * 0.0001)
