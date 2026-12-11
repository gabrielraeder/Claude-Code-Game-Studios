extends GdUnitTestSuite
## Core-rebuild story 034, owner decision D14 (2026-12-11): the per-track checkpoint override of the course half of
## tools/legacy_test_bake.gd (checkpoint_doc). The tables are built here (no file read); the real row in
## tools/parity/course_equivalence.json is checked by tests/integration/course/generator_course_equivalence_test.gd.

const Bake = preload("res://tools/legacy_test_bake.gd")

## The extractor's nine checkpoints of a 1095.602 m lap (src/legacy/test_track/track_model.gd: length * k / count,
## count 10, k 1..9; Dungeon Depths' shape). Boundary data: the exact s values are the point.
const LAP_M: float = 1095.6021728515625
const COUNT: int = 10
## A D14-shaped row: index 1 back to a fork gate before it, index 8 forward to a merge gate after it.
const FORK_S: float = 214.0
const MERGE_S: float = 1014.0


static func _doc() -> Dictionary:
	var cps: Array = []
	for k in range(1, COUNT):
		cps.append(LAP_M * float(k) / float(COUNT))
	return {"main_length": LAP_M, "checkpoint_s": cps, "track_id": "dungeon_depths"}


## One override row; "frozen" holds the doc's own s for every index of [param set].
static func _row(set: Dictionary, reason: String = "test row") -> Dictionary:
	var frozen: Dictionary = {}
	var cps: Array = _doc()["checkpoint_s"]
	for k: String in set.keys():
		frozen[k] = cps[int(k)] if k.is_valid_int() and int(k) >= 0 and int(k) < cps.size() else 0.0
	return {"set": set, "frozen": frozen, "reason": reason, "decision": "test"}


static func _waivers(rows: Dictionary) -> Dictionary:
	var table: Dictionary = {"_doc": "test table"}
	table.merge(rows)
	return {"first_corner_min_m": {"dungeon_depths": 21.2}, Bake.CHECKPOINT_OVERRIDE_KEY: table}


static func _d14_waivers() -> Dictionary:
	return _waivers({"dungeon_depths": _row({"1": FORK_S, "8": MERGE_S})})


func test_checkpoint_override_replaces_only_the_listed_indices_of_the_listed_track() -> void:
	# Arrange
	var doc: Dictionary = _doc()
	var before: PackedByteArray = var_to_bytes(doc)
	# Act
	var res: Bake.CheckpointDoc = Bake.checkpoint_doc(doc, "dungeon_depths", _d14_waivers())
	# Assert
	assert_str(res.problem).is_empty()
	assert_array(Array(res.applied)).is_equal([1, 8])
	var cps: Array = res.doc["checkpoint_s"]
	var frozen: Array = doc["checkpoint_s"]
	assert_int(cps.size()).is_equal(frozen.size())
	for k in cps.size():
		var want: float = FORK_S if k == 1 else (MERGE_S if k == 8 else float(frozen[k]))
		assert_float(float(cps[k])).override_failure_message("checkpoint %d" % k).is_equal(want)
	# The input doc is not modified (the JSON on disk and the frozen track stay as they are).
	assert_bool(var_to_bytes(doc) == before).is_true()


func test_checkpoint_override_leaves_every_unlisted_track_byte_identical() -> void:
	# Arrange: Castle, a fixture's empty id, and names that merely resemble the listed one.
	var doc: Dictionary = _doc()
	var bytes: PackedByteArray = var_to_bytes(doc)
	for id in ["castle_circuit", "", "Dungeon_Depths", "dungeon_depths_2", "mvp_cup_1"]:
		# Act
		var res: Bake.CheckpointDoc = Bake.checkpoint_doc(doc, id, _d14_waivers())
		# Assert
		assert_str(res.problem).override_failure_message(id).is_empty()
		assert_int(res.applied.size()).override_failure_message(id).is_equal(0)
		assert_bool(var_to_bytes(res.doc) == bytes).override_failure_message("%s: the doc changed" % id).is_true()


func test_checkpoint_override_absent_table_changes_nothing() -> void:
	# Arrange
	var doc: Dictionary = _doc()
	# Act
	var res: Bake.CheckpointDoc = Bake.checkpoint_doc(doc, "dungeon_depths", {"first_corner_min_m": {}})
	# Assert
	assert_str(res.problem).is_empty()
	assert_bool(var_to_bytes(res.doc) == var_to_bytes(doc)).is_true()


func test_checkpoint_override_that_breaks_strict_ascending_order_is_refused() -> void:
	# Arrange: index 1 moved past index 2 (328.68 m), and index 8 moved onto index 7's s; each index is in range and
	# its frozen s matches, so only the ascending check can refuse them.
	var cps: Array = _doc()["checkpoint_s"]
	for row: Dictionary in [_row({"1": 400.0}), _row({"8": float(cps[7])})]:
		# Act
		var res: Bake.CheckpointDoc = Bake.checkpoint_doc(_doc(), "dungeon_depths", _waivers({"dungeon_depths": row}))
		# Assert
		assert_str(res.problem).override_failure_message(str(row)).contains("strictly ascending")
		assert_bool(res.doc.is_empty()).is_true()
		assert_int(res.applied.size()).is_equal(0)


func test_checkpoint_override_bad_rows_refuse_loudly() -> void:
	# Arrange: each case is one malformed table, with the substring its refusal names.
	var no_reason: Dictionary = _row({"1": FORK_S}, "  ")
	var missing_reason: Dictionary = _row({"1": FORK_S})
	missing_reason.erase("reason")
	var frozen_off: Dictionary = _row({"1": FORK_S})
	frozen_off["frozen"]["1"] = 219.5
	var frozen_keys: Dictionary = _row({"1": FORK_S})
	frozen_keys["frozen"] = {"2": 328.68}
	var cases: Array = [
		[_waivers({"mvp_cup_1": _row({"1": FORK_S})}), "not a frozen legacy track"],
		[_waivers({"dungeon_depths": no_reason}), "no reason"],
		[_waivers({"dungeon_depths": missing_reason}), "no reason"],
		[_waivers({"dungeon_depths": _row({})}), "no \"set\" entries"],
		[_waivers({"dungeon_depths": frozen_keys}), "differ"],
		[_waivers({"dungeon_depths": _row({"x": FORK_S})}), "not an integer"],
		[_waivers({"dungeon_depths": _row({"1": "214"})}), "not a number"],
		[_waivers({"dungeon_depths": _row({"9": 1050.0})}), "out of range"],
		[_waivers({"dungeon_depths": _row({"-1": 50.0})}), "out of range"],
		[_waivers({"dungeon_depths": frozen_off}), "is not the extracted checkpoint"],
		[_waivers({"dungeon_depths": _row({"8": LAP_M + 1.0})}), "strictly ascending"],
		[_waivers({"dungeon_depths": "row"}), "not an object"],
		[{Bake.CHECKPOINT_OVERRIDE_KEY: [1, 2]}, "not an object"],
	]
	for c: Array in cases:
		# Act: built for Dungeon, and for Castle (a bad row anywhere refuses every build).
		for id in ["dungeon_depths", "castle_circuit"]:
			var res: Bake.CheckpointDoc = Bake.checkpoint_doc(_doc(), id, c[0])
			# Assert
			var where: String = "%s / %s" % [id, c[1]]
			if id == "castle_circuit" and str(c[1]) in ["out of range", "is not the extracted checkpoint", "strictly ascending"]:
				# Fit-to-doc checks run for the built track's own row only.
				assert_str(res.problem).override_failure_message(where).is_empty()
				continue
			assert_str(res.problem).override_failure_message(where).contains(str(c[1]))
			assert_bool(res.doc.is_empty()).override_failure_message(where).is_true()
