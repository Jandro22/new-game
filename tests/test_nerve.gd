extends GdUnitTestSuite
## Fear on its own, without a scene.

var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func before_test() -> void:
	_rng.seed = 1


func test_near_misses_pin_and_wear_off() -> void:
	var nerve: Nerve = Nerve.new()
	nerve.near_miss(Nerve.RADIUS + 1.0, Nerve.ROUND_ENERGY)
	assert_float(nerve.suppression()).is_equal(0.0)
	for i: int in 5:
		nerve.near_miss(0.4, Nerve.ROUND_ENERGY)
	assert_bool(nerve.is_pinned()).is_true()
	nerve.tick(10.0)
	assert_bool(nerve.is_pinned()).is_false()
	# The flinch has gone, but not the strain.
	assert_float(nerve.suppression()).is_greater(0.1)


func test_suppression_saturates() -> void:
	var nerve: Nerve = Nerve.new()
	for i: int in 100:
		nerve.near_miss(0.0, Nerve.ROUND_ENERGY * 100.0)
	assert_float(nerve.suppression()).is_less_equal(1.0)


func test_temper_shares() -> void:
	assert_int(Nerve.draw_temper(0.1)).is_equal(Nerve.Temper.FIGHTER)
	assert_int(Nerve.draw_temper(0.5)).is_equal(Nerve.Temper.FOLLOWER)
	assert_int(Nerve.draw_temper(0.9)).is_equal(Nerve.Temper.SHIRKER)


func test_quiet_never_breaks_a_squad_that_is_not_desperate() -> void:
	var nerve: Nerve = Nerve.new()
	nerve.casualty(0.25)
	nerve.breaks(_rng, 0.0)
	var broke: bool = false
	for i: int in 60 * 60:
		nerve.tick(1.0 / 60.0)
		broke = broke or nerve.breaks(_rng, 1.0 / 60.0)
	assert_bool(broke).is_false()


func test_losses_break_followers_sooner_than_fighters_and_they_rally() -> void:
	var broke: Array[int] = [0, 0]
	for trial: int in 200:
		for i: int in 2:
			var nerve: Nerve = Nerve.new()
			nerve.temper = (
				(Nerve.Temper.FOLLOWER if i == 0 else Nerve.Temper.FIGHTER) as Nerve.Temper
			)
			nerve.casualty(0.25)
			nerve.casualty(0.25)
			broke[i] += int(nerve.breaks(_rng, 0.0))
	assert_int(broke[0]).is_greater(40)
	assert_int(broke[1]).is_equal(0)

	var runner: Nerve = Nerve.new()
	runner.temper = Nerve.Temper.SHIRKER
	while not runner.broken:
		runner.casualty(0.25)
		runner.breaks(_rng, 0.0)
	for i: int in 300:
		runner.tick(1.0)
	assert_bool(runner.broken).is_false()
