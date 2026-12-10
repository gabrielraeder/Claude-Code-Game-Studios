extends GdUnitTestSuite
## Core-rebuild story 050, AC "Registry and determinism" (ADR-0001 section 6): KartRegistry owns the slots, answers
## slots_simulated_here(), and gives one seeded stream per consumer from hash([race_seed, slot, system_id]).

const SEED: int = 4242
const GRID: int = 12


func _roles() -> PackedInt32Array:
	var r := PackedInt32Array()
	r.append(RaceLayout.ROLE_LOCAL)
	for i in GRID - 1:
		r.append(RaceLayout.ROLE_REMOTE if i % 4 == 0 else RaceLayout.ROLE_BOT)
	return r


func test_owns_twelve_slots_and_lists_the_simulated_ones_in_slot_order() -> void:
	var reg := KartRegistry.new(_roles(), SEED)
	assert_str(reg.problem()).is_empty()
	assert_int(reg.slot_count()).is_equal(GRID)
	var sim: PackedInt32Array = reg.slots_simulated_here()
	for i in sim.size():
		assert_int(reg.role(sim[i])).is_not_equal(RaceLayout.ROLE_REMOTE)
		if i > 0:
			assert_int(sim[i]).is_greater(sim[i - 1])
	assert_int(sim.size() + reg.slots_with_role(RaceLayout.ROLE_REMOTE).size()).is_equal(GRID)
	var mask: int = reg.simulated_mask()
	for s in GRID:
		assert_bool(((mask >> s) & 1) == 1).is_equal(reg.role(s) != RaceLayout.ROLE_REMOTE)


func test_seed_is_hash_of_race_seed_slot_and_system() -> void:
	var reg := KartRegistry.new(_roles(), SEED)
	var seeds: PackedInt64Array = reg.seeds()
	assert_int(seeds.size()).is_equal(GRID * KartRegistry.SYSTEM_COUNT)
	for slot in GRID:
		for system in KartRegistry.SYSTEM_COUNT:
			assert_int(seeds[KartRegistry.consumer_index(slot, system)]).is_equal(hash([SEED, slot, system]))


func test_each_consumer_has_its_own_stream_and_same_seed_repeats() -> void:
	var a := KartRegistry.new(_roles(), SEED)
	var b := KartRegistry.new(_roles(), SEED)
	var first: float = a.rng(3, 0).randf()
	assert_float(b.rng(3, 0).randf()).is_equal(first)
	assert_float(a.rng(3, 1).randf()).is_not_equal(first)
	# Drawing from one consumer does not move another.
	var c := KartRegistry.new(_roles(), SEED)
	c.rng(5, 0).randf()
	assert_float(c.rng(3, 0).randf()).is_equal(first)


func test_bad_role_tables_are_refused() -> void:
	assert_str(KartRegistry.roles_problem(PackedInt32Array())).is_not_empty()
	assert_str(KartRegistry.roles_problem(PackedInt32Array([7]))).is_not_empty()
	var too_many := PackedInt32Array()
	too_many.resize(RaceLayout.MAX_SLOTS + 1)
	assert_str(KartRegistry.roles_problem(too_many)).is_not_empty()
