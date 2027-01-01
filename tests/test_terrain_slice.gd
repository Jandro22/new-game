extends GdUnitTestSuite
## Verifies deterministic 1 km x 1 km TerrainSlice generation, land use, cover, and MultiMesh.


func test_terrain_slice_is_deterministic_with_features_cover_and_multimesh() -> void:
	var continent: Continent = Continent.open()
	var net: SupplyNet = SupplyNet.build(continent)
	var at: Vector2 = net.nodes[3].at
	var slice_a: TerrainSlice = TerrainSlice.create(continent, at, 42)
	var slice_b: TerrainSlice = TerrainSlice.create(continent, at, 42)
	add_child(slice_a)
	add_child(slice_b)
	await get_tree().physics_frame

	assert_float(slice_a.sample_height(45.0, -30.0)).is_equal_approx(
		slice_b.sample_height(45.0, -30.0), 0.0001
	)
	assert_int(slice_a.land_use_at(0.0, 10.0)).is_equal(TerrainSlice.LandUse.ROAD)
	assert_int(slice_a.land_use_at(50.0, -50.0)).is_equal(slice_b.land_use_at(50.0, -50.0))
	assert_int(slice_a.feature_count).is_greater(0)
	assert_int(slice_a.cover.points.size()).is_greater(0)
	assert_int(slice_a.grass_count).is_equal(800)
	assert_int(slice_a.rock_count).is_equal(220)
	assert_object(slice_a.get_node_or_null("NearGround1m")).is_not_null()
	assert_object(slice_a.get_node_or_null("NearGroundCollider")).is_not_null()
	assert_object(slice_a.get_node_or_null("GrassMultiMesh")).is_not_null()
	assert_object(slice_a.get_node_or_null("RockMultiMesh")).is_not_null()
	print(
		(
			"TerrainSlice build_ms=%d features=%d cover=%d grass=%d rocks=%d"
			% [
				slice_a.build_time_ms,
				slice_a.feature_count,
				slice_a.cover.points.size(),
				slice_a.grass_count,
				slice_a.rock_count,
			]
		)
	)

	slice_a.queue_free()
	slice_b.queue_free()
	await get_tree().physics_frame
