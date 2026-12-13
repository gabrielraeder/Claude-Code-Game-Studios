extends "res://tests/unit/race/race_suite_base.gd"
## Core-rebuild story 068, criterion "Factory and setup" (ADR-0007 section 3 Slot roles; section 4 Construction pattern):
## validate_packed and create share one validation, a negative test per setup key, an unbuilt object refuses every bound
## method (one parameterised case per method), dispose is idempotent, slot_roles has no setter.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")

const ROLES: PackedInt32Array = [0, 1, 2, 0]
const KEYS: PackedStringArray = ["schema_version", "slot_count", "slot_roles", "seeds", "event_capacity"]

var _sims: Array[RaceSim] = []


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	for sim: RaceSim in _sims:
		sim.dispose()
	_sims.clear()


func _make(roles: PackedInt32Array = ROLES, capacity: int = 4) -> RaceSim:
	var sim: RaceSim = RaceSim.create(setup_for(roles, capacity))
	assert_object(sim).is_not_null()
	_sims.append(sim)
	return sim


func test_valid_setup_validates_to_empty_string() -> void:
	assert_str(RaceSim.validate_packed(setup_for(ROLES))).is_empty()


func test_missing_key_is_refused_with_the_key_name(key: String, test_parameters := [["schema_version"], ["slot_count"], ["slot_roles"], ["seeds"], ["event_capacity"]]) -> void:
	var setup: Dictionary = setup_for(ROLES)
	setup.erase(key)
	var problem: String = RaceSim.validate_packed(setup)
	assert_str(problem).contains(key)
	assert_str(problem).contains("missing")


func test_wrong_typed_key_is_refused_with_the_key_name(key: String, bad: Variant, test_parameters := [
	["schema_version", "1"], ["slot_count", 4.0], ["slot_roles", PackedInt64Array([0])], ["seeds", PackedInt32Array([1])], ["event_capacity", "4"]]) -> void:
	var setup: Dictionary = setup_for(ROLES)
	setup[key] = bad
	var problem: String = RaceSim.validate_packed(setup)
	assert_str(problem).contains(key)
	assert_str(problem).contains("wrong type")


func test_bad_values_are_refused_with_the_key_name(key: String, bad: Variant, test_parameters := [
	["schema_version", 2], ["slot_count", 0], ["slot_count", 33], ["slot_roles", PackedInt32Array([0, 1])],
	["slot_roles", PackedInt32Array([0, 1, 3, 0])], ["seeds", PackedInt64Array()], ["event_capacity", 0], ["event_capacity", 4097]]) -> void:
	var setup: Dictionary = setup_for(ROLES)
	setup[key] = bad
	assert_str(RaceSim.validate_packed(setup)).contains(key)


func test_unknown_key_is_refused_with_its_name() -> void:
	var setup: Dictionary = setup_for(ROLES)
	setup["slot_cuont"] = 4
	assert_str(RaceSim.validate_packed(setup)).contains("slot_cuont")


func test_create_with_a_bad_setup_returns_null_and_reports_the_same_text() -> void:
	var setup: Dictionary = setup_for(ROLES)
	setup.erase("seeds")
	var problem: String = RaceSim.validate_packed(setup)
	assert_str(problem).is_not_empty()
	var capture: ErrorCapture = ErrorCapture.new()
	OS.add_logger(capture)
	var sim: RaceSim = RaceSim.create(setup)
	OS.remove_logger(capture)
	assert_object(sim).is_null()
	assert_array(capture.messages).contains([problem])
	await assert_error(func() -> void: RaceSim.create(setup)).is_push_error(capture.messages[0])


func test_create_sizes_every_buffer_and_reports_setup_facts() -> void:
	var sim: RaceSim = _make()
	assert_bool(sim.is_built()).is_true()
	assert_int(sim.slot_count()).is_equal(4)
	assert_int(sim.local_slot_count()).is_equal(2)
	assert_int(sim.event_capacity()).is_equal(4)
	assert_int(sim.consumer_count()).is_equal(3)
	assert_int(sim.consumer_seed(1)).is_equal(22)
	assert_array(sim.slot_roles()).is_equal(ROLES)
	assert_int(sim.snapshots().size()).is_equal(4 * RaceLayout.SNAP_STRIDE)
	assert_int(sim.progress().size()).is_equal(4 * RaceLayout.PROG_STRIDE)
	assert_int(sim.stage_usec().size()).is_equal(RaceLayout.STAGE_COUNT)
	assert_int(sim.event_headers().size()).is_equal(4 * RaceLayout.EVENT_HEADER_STRIDE)
	assert_int(sim.event_payload().size()).is_equal(4 * RaceLayout.EVENT_PAYLOAD_MAX)
	assert_int(int(sim.snapshots()[RaceLayout.SNAP_TICK])).is_equal(-1)


func test_slot_roles_has_no_setter_and_returns_a_copy() -> void:
	var methods: PackedStringArray = PackedStringArray()
	for entry: Dictionary in ClassDB.class_get_method_list(&"RaceSim", true):
		methods.append(entry["name"])
	assert_bool(methods.has("set_slot_roles")).is_false()
	assert_bool(methods.has("slot_roles")).is_true()
	var sim: RaceSim = _make()
	var roles: PackedInt32Array = sim.slot_roles()
	roles[0] = 2
	assert_array(sim.slot_roles()).is_equal(ROLES)


func test_new_object_is_unbuilt() -> void:
	assert_bool(RaceSim.new().is_built()).is_false()


func test_unbuilt_dispose_is_a_silent_no_op() -> void:
	var sim: RaceSim = RaceSim.new()
	await assert_error(func() -> void: sim.dispose()).is_success()


func test_dispose_twice_is_silent_and_later_calls_refuse() -> void:
	var live_before: int = RaceSim.live_count()
	var sim: RaceSim = _make()
	assert_int(RaceSim.live_count()).is_equal(live_before + 1)
	sim.dispose()
	assert_int(RaceSim.live_count()).is_equal(live_before)
	await assert_error(func() -> void: sim.dispose()).is_success()
	assert_bool(sim.is_built()).is_false()
	refuses(func() -> void: sim.begin_tick(0), "not built")


## One case per bound method (the exempt ones, is_built and dispose, have their own tests above). The one const is
## the source of both the cases and the meta-test below. The debug_* seams are bound only on the debug DLL: their cases
## run when the method exists.
## Argument placeholders ("i32" is an empty PackedInt32Array, "f32" an empty PackedFloat32Array): a const cannot hold constructors.
const UNBUILT_CASES: Array = [
	["begin_tick", [0]], ["apply_events", ["i32", "f32"]], ["step_drive", ["f32"]],
	["step_bodies", []], ["set_remote", ["f32", 0]], ["step_contact", []], ["step_progress_items_hazards", []],
	["end_tick", []], ["place", [0, "f32"]], ["hold", [0]], ["snapshots", []], ["progress", []], ["stage_usec", []],
	["event_headers", []], ["event_payload", []], ["event_count", []], ["events_overflowed", []], ["snapshot_position", [0]],
	["snapshot_basis", [0]], ["snapshot_velocity", [0]], ["snapshot_speed", [0]], ["snapshot_flags", [0]], ["progress_distance", [0]],
	["progress_lap", [0]], ["progress_rank", [0]], ["slot_count", []], ["slot_roles", []], ["local_slot_count", []],
	["event_capacity", []], ["consumer_count", []], ["consumer_seed", [0]], ["tick", []], ["tick_time", []],
	["has_bodies", []], ["slot_grounded", [0]], ["slot_surface_id", [0]], ["collision_usec", []],
	["debug_emit_event", [0, 1, "f32"]], ["debug_write_progress", [0, 0, 1.0]], ["debug_drive_rows", [0]],
	["debug_start_rows", [0]], ["debug_integrated", [0]], ["debug_bot_decisions", [0]], ["debug_progress_double", [0, 0]],
	["debug_published_index", []], ["debug_body", [0]], ["debug_course_progress", [0]], ["debug_drive", [0]],
	["debug_set_contact_state", [0, Vector3.ZERO, Vector3.ZERO, 0.0, Vector3.ZERO]], ["debug_set_broadphase", [false]], ["debug_set_lap_length", [1.0]],
	["debug_set_remote_sample", [0, 1.0, 0]], ["debug_set_frozen", [0, true]],
	["debug_contact_window", []], ["debug_contact_candidates", []], ["debug_contact_hits", []],
	["start_progress", [0, 0]], ["has_course", []], ["mark_resynced", [0, 1]], ["is_mirrored", []], ["course_lap_length", []],
	["debug_contact_key", [0]], ["debug_set_relocate_fails", [true]],
	["configure_respawn", [{}]], ["configure_laps", [4]], ["lap_state", []], ["debug_respawn_state", [0]],
	["debug_probe_rays", [0]],
]
## Bound methods that do not refuse on an unbuilt object.
const UNBUILT_EXEMPT: PackedStringArray = ["is_built", "dispose"]


func test_unbuilt_method_refuses(method: String, args: Array, test_parameters := UNBUILT_CASES) -> void:
	var sim: RaceSim = RaceSim.new()
	if not ClassDB.class_has_method(&"RaceSim", StringName(method)):
		# A debug_* seam on a DLL that does not bind it (the release DLL).
		assert_bool(method.begins_with("debug_")).override_failure_message("%s is not bound on this DLL" % method).is_true()
		return
	var real_args: Array = []
	for arg: Variant in args:
		real_args.append(PackedInt32Array() if is_same(arg, "i32") else PackedFloat32Array() if is_same(arg, "f32") else arg)
	refuses(Callable(sim, method).bindv(real_args), "not built")


func test_every_bound_method_has_an_unbuilt_refusal_case() -> void:
	var covered: PackedStringArray = PackedStringArray()
	for entry: Array in UNBUILT_CASES:
		covered.append(entry[0])
	assert_int(covered.size()).override_failure_message("the case list is empty: the meta-test checked nothing").is_greater(0)
	var checked: int = 0
	for entry: Dictionary in ClassDB.class_get_method_list(&"RaceSim", true):
		var name: String = entry["name"]
		if (entry["flags"] as int) & METHOD_FLAG_STATIC:
			continue
		checked += 1
		assert_bool(UNBUILT_EXEMPT.has(name) or covered.has(name)).override_failure_message("bound method %s has no unbuilt refusal case" % name).is_true()
	assert_int(checked).override_failure_message("no bound instance method was listed").is_greater(0)


## QL 4: the bound signatures are exactly the ADR-0007 section 3 ones (names, argument types, return type).
const SIGNATURES: Dictionary = {
	"begin_tick": [[["tick", TYPE_INT]], TYPE_NIL],
	"apply_events": [[["headers", TYPE_PACKED_INT32_ARRAY], ["payload", TYPE_PACKED_FLOAT32_ARRAY]], TYPE_NIL],
	"step_drive": [[["driver_input_packed", TYPE_PACKED_FLOAT32_ARRAY]], TYPE_NIL],
	"step_bodies": [[], TYPE_NIL],
	# Story 050 deviation D4: a third argument, teleported_mask (DEFVAL 0, so two-argument calls are unchanged); ADR-0007 s3
	# amendment proposed in docs/architecture/proposals/adr-0007-s3-set-remote-teleported-mask.md.
	"set_remote": [[["remote_snaps_packed", TYPE_PACKED_FLOAT32_ARRAY], ["contact_eligible_mask", TYPE_INT],
			["teleported_mask", TYPE_INT]], TYPE_NIL],
	"step_contact": [[], TYPE_NIL],
	"step_progress_items_hazards": [[], TYPE_NIL],
	"end_tick": [[], TYPE_NIL],
	"place": [[["slot", TYPE_INT], ["pose_packed", TYPE_PACKED_FLOAT32_ARRAY]], TYPE_NIL],
	"hold": [[["slot_mask", TYPE_INT]], TYPE_NIL],
	"snapshots": [[], TYPE_PACKED_FLOAT32_ARRAY],
	"progress": [[], TYPE_PACKED_FLOAT32_ARRAY],
	"configure_respawn": [[["packed", TYPE_DICTIONARY]], TYPE_STRING],
	"configure_laps": [[["lap_count", TYPE_INT]], TYPE_STRING],
	"lap_state": [[], TYPE_PACKED_INT32_ARRAY],
	"stage_usec": [[], TYPE_PACKED_FLOAT64_ARRAY],
	"event_headers": [[], TYPE_PACKED_INT32_ARRAY],
	"event_payload": [[], TYPE_PACKED_FLOAT32_ARRAY],
	"event_count": [[], TYPE_INT],
	"events_overflowed": [[], TYPE_BOOL],
	"snapshot_position": [[["slot", TYPE_INT]], TYPE_VECTOR3],
	"snapshot_basis": [[["slot", TYPE_INT]], TYPE_BASIS],
	"snapshot_velocity": [[["slot", TYPE_INT]], TYPE_VECTOR3],
	"snapshot_speed": [[["slot", TYPE_INT]], TYPE_FLOAT],
	"snapshot_flags": [[["slot", TYPE_INT]], TYPE_INT],
	"progress_distance": [[["slot", TYPE_INT]], TYPE_FLOAT],
	"progress_lap": [[["slot", TYPE_INT]], TYPE_INT],
	"progress_rank": [[["slot", TYPE_INT]], TYPE_INT],
	"slot_count": [[], TYPE_INT],
	"slot_roles": [[], TYPE_PACKED_INT32_ARRAY],
	"local_slot_count": [[], TYPE_INT],
	"event_capacity": [[], TYPE_INT],
	"consumer_count": [[], TYPE_INT],
	"consumer_seed": [[["consumer", TYPE_INT]], TYPE_INT],
	"tick": [[], TYPE_INT],
	"tick_time": [[], TYPE_FLOAT],
	"validate_packed": [[["setup", TYPE_DICTIONARY]], TYPE_STRING],
	"create": [[["setup", TYPE_DICTIONARY]], TYPE_OBJECT],
}


func test_bound_signatures_match_the_adr_section_3_signatures() -> void:
	var listed: Dictionary = {}
	for entry: Dictionary in ClassDB.class_get_method_list(&"RaceSim", true):
		listed[entry["name"]] = entry
	assert_int(SIGNATURES.size()).is_greater(0)
	for method: String in SIGNATURES:
		assert_bool(listed.has(method)).override_failure_message("RaceSim does not bind %s" % method).is_true()
		var entry: Dictionary = listed[method]
		var want: Array = SIGNATURES[method]
		var args: Array = entry["args"]
		assert_int(args.size()).override_failure_message("%s: argument count" % method).is_equal((want[0] as Array).size())
		for i in mini(args.size(), (want[0] as Array).size()):
			assert_str(args[i]["name"]).override_failure_message("%s: argument %d name" % [method, i]).is_equal(want[0][i][0])
			assert_int(args[i]["type"]).override_failure_message("%s: argument %d (%s) type" % [method, i, want[0][i][0]]).is_equal(want[0][i][1])
		assert_int((entry["return"] as Dictionary)["type"]).override_failure_message("%s: return type" % method).is_equal(want[1])


## Story 050 review G11: the optional story-050 setup keys refuse a wrong type, and `course` refuses an object that is not a
## built, configured CourseRuntime.
func test_story_050_setup_keys_refuse_a_wrong_type(key: String, bad: Variant, fragment: String, test_parameters := [
	["mirror", 1, "wrong type"], ["self_crossing", "yes", "wrong type"], ["course", "test_track", "wrong type"],
	["course", RefCounted.new(), "must be a built CourseRuntime"], ["course", CourseRuntime.new(), "must be a built CourseRuntime"]]) -> void:
	var setup: Dictionary = setup_for(ROLES)
	setup[key] = bad
	var problem: String = RaceSim.validate_packed(setup)
	assert_str(problem).contains(key)
	assert_str(problem).contains(fragment)


## Story 050 review G11: mark_resynced refuses a call inside a tick, a mask bit past the slots, a remote slot, and a
## next_tick that is not after the last tick run.
func test_mark_resynced_refuses_bad_calls() -> void:
	# Arrange: ROLES has 4 slots, slot 2 remote; one tick run (tick 0).
	var sim: RaceSim = _make()
	var remote_bit: int = 1 << ROLES.find(RaceLayout.ROLE_REMOTE)
	var past_bit: int = 1 << ROLES.size()
	sim.begin_tick(0)
	# Act / Assert: mid-tick.
	refuses_unchanged(sim, func() -> void: sim.mark_resynced(1, 1), "allowed only between end_tick and the next begin_tick")
	sim.apply_events(PackedInt32Array(), PackedFloat32Array())
	sim.step_drive(driver_rows(sim.local_slot_count()))
	sim.step_bodies()
	sim.set_remote(remote_rows(1), 0)
	sim.step_contact()
	sim.step_progress_items_hazards()
	sim.end_tick()
	refuses_unchanged(sim, func() -> void: sim.mark_resynced(past_bit, 1), "out of range")
	refuses_unchanged(sim, func() -> void: sim.mark_resynced(-1, 1), "out of range")
	refuses_unchanged(sim, func() -> void: sim.mark_resynced(remote_bit, 1), "remote slot")
	refuses_unchanged(sim, func() -> void: sim.mark_resynced(1, 0), "next_tick must be after the last tick run")
	refuses_unchanged(sim, func() -> void: sim.mark_resynced(1, -1), "next_tick must be after the last tick run")
	# A valid call is accepted (the next tick carries the teleported flag).
	await assert_error(func() -> void: sim.mark_resynced(1, 1)).is_success()
