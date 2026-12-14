extends GdUnitTestSuite
## Core-rebuild story 053, ItemPickupRoll: the GDScript odds roll at box pickup (ADR-0007 section 1, Items split).
## Blocks: the place row picks the odds, a past-the-end place uses the last row, the same race seed replays the same
## items, and the seed depends on race seed, box and take count. Fixture item data comes from a factory.

## Fixture odds: place 1 always item FIRST_ONLY, place 2 always item LAST_ONLY, place 3 uniform.
const FIRST_ONLY: int = 0
const LAST_ONLY: int = 2
const ROW_FIRST: Array[float] = [1.0, 0.0, 0.0]
const ROW_LAST: Array[float] = [0.0, 0.0, 1.0]
const ROW_UNIFORM: Array[float] = [1.0, 1.0, 1.0]
const PLACE_FIRST: int = 1
const PLACE_LAST_ROW: int = 2
const PLACE_UNIFORM: int = 3
const PLACE_PAST_ROWS: int = 12
const RACE_SEED: int = 20261214
const OTHER_SEED: int = 7
const BOX: int = 4
const ROLLS: int = 24


func _item_set(rows: Array) -> ItemSet:
	var s: ItemSet = ItemSet.new()
	var items: Array[ItemDef] = []
	for i in ROW_UNIFORM.size():
		var d: ItemDef = ItemDef.new()
		d.id = StringName("fixture_%d" % i)
		items.append(d)
	s.items = items
	var odds: Array[PackedFloat32Array] = []
	for row: Array in rows:
		odds.append(PackedFloat32Array(row))
	s.odds = odds
	return s


func _rolls(race_seed: int) -> PackedInt32Array:
	var r: ItemPickupRoll = ItemPickupRoll.new(_item_set([ROW_UNIFORM]), race_seed)
	var out: PackedInt32Array = PackedInt32Array()
	for i in ROLLS:
		out.append(r.roll(BOX, PLACE_FIRST))
	return out


func test_place_picks_its_odds_row_and_a_place_past_the_rows_uses_the_last() -> void:
	var r: ItemPickupRoll = ItemPickupRoll.new(_item_set([ROW_FIRST, ROW_LAST]), RACE_SEED)
	for i in ROLLS:
		assert_int(r.roll(BOX, PLACE_FIRST)).is_equal(FIRST_ONLY)
		assert_int(r.roll(BOX, PLACE_LAST_ROW)).is_equal(LAST_ONLY)
		assert_int(r.roll(BOX, PLACE_PAST_ROWS)).is_equal(LAST_ONLY)


func test_same_race_seed_replays_the_same_items_and_a_new_seed_does_not() -> void:
	var a: PackedInt32Array = _rolls(RACE_SEED)
	assert_array(Array(_rolls(RACE_SEED))).is_equal(Array(a))
	assert_array(Array(_rolls(OTHER_SEED))).is_not_equal(Array(a))


func test_rolls_of_one_box_vary_through_the_race() -> void:
	var a: PackedInt32Array = _rolls(RACE_SEED)
	var seen: Dictionary = {}
	for v: int in a:
		seen[v] = true
	assert_int(seen.size()).is_greater(1)


func test_roll_seed_depends_on_race_seed_box_and_take_count() -> void:
	var base: int = ItemPickupRoll.roll_seed(RACE_SEED, BOX, 0)
	assert_int(ItemPickupRoll.roll_seed(RACE_SEED, BOX, 0)).is_equal(base)
	assert_int(ItemPickupRoll.roll_seed(OTHER_SEED, BOX, 0)).is_not_equal(base)
	assert_int(ItemPickupRoll.roll_seed(RACE_SEED, BOX + 1, 0)).is_not_equal(base)
	assert_int(ItemPickupRoll.roll_seed(RACE_SEED, BOX, 1)).is_not_equal(base)


func test_each_roll_counts_one_take() -> void:
	var r: ItemPickupRoll = ItemPickupRoll.new(_item_set([ROW_UNIFORM]), RACE_SEED)
	assert_int(r.take_count()).is_equal(0)
	r.roll(BOX, PLACE_UNIFORM)
	r.roll(BOX, PLACE_UNIFORM)
	assert_int(r.take_count()).is_equal(2)
