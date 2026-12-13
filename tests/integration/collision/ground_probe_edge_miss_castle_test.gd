extends GdUnitTestSuite
## Core-rebuild story 070 AC1 on the Castle Circuit package (file I/O, so an integration suite): the sweep's classify
## reproduces the known I16 miss at main sample 971 (story 042 LP11) with the builder's cast, and the five-cast reference
## reads the deck there. A sweep that cannot find the known miss fails here. Needs the Castle package built
## (tools/track_build.sh castle_circuit): a missing package fails by name.

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const Sweep = preload("res://tools/probe_edge_sweep.gd")
const _Bake = preload("res://tools/legacy_test_bake.gd")
const _Loader = preload("res://src/pipeline/track_loader.gd")
const _Limits = preload("res://src/pipeline/track_import_limits.gd")

## The deck height at the known point (story 042 crack_run.txt: plane y 5.807390) and the tolerance of the check.
const DECK_Y: float = 5.80739
const DECK_EPS: float = 0.001
## max_step_up of the run: the smallest vehicle probe_lift (both vehicles 0.5 m today).
const STEP: float = 0.5

var _track: LoadedTrack = null


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func after_test() -> void:
	if _track != null and _track.query != null:
		_track.query.dispose()
	_track = null


func _castle() -> CollisionQuery:
	_track = LoadedTrack.new()
	var err: Error = _Loader.new().load_track(&"castle_circuit", false, _track)
	assert_int(err).override_failure_message("Castle package did not load (build it: tools/track_build.sh castle_circuit)").is_equal(OK)
	return _track.query


func test_castle_known_sample_971_builder_cast_misses_and_the_reference_reads_the_deck() -> void:
	var q: CollisionQuery = _castle()
	if q == null:
		return
	var off: float = (load(_Limits.CORE_PATH) as _Limits).i16_cast_offset_m
	var s: CourseBuildSettings = _Bake.legacy_settings("castle_circuit")
	var o: Vector3 = Sweep.KNOWN_CASTLE_P + Vector3.UP * s.ground_cast_up_m
	var r: PackedFloat64Array = Sweep.classify(q, QueryCursor.new(), GroundHit.new(), o, Vector3.DOWN,
			s.ground_cast_up_m + s.ground_cast_down_m, off, STEP)
	assert_int(int(r[2])).override_failure_message("single %s top %s" % [r[0], r[1]]).is_equal(Sweep.MISS)
	assert_float(r[1]).is_equal_approx(DECK_Y, DECK_EPS)
