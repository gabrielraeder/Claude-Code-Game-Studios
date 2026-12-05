extends GdUnitTestSuite
## Parity gate of the rebuilt kart (core-rebuild story 026; Driving & Drift AC-P2; Kart Physics AC-P1; ADR-0003 Validation
## Criteria and Risks). The adapter's own parts (frozen course frame, lap counter, yaw convention, steering model, trace row,
## guard counters) and the diagnostics are tested in process; the three criteria read the retained gate run
## (tools/parity/run_parity.sh <dir> new-kart) in EVIDENCE_DIR:
##   criterion 1 (timing)       test_timing_gate_lap_time_sector_splits_top_speed_within_tolerance
##   criterion 2 (counts)       test_counts_gate_boosts_air_laps_and_stuck_within_tolerance
##   criterion 3 (diagnostics)  test_diagnostics_count_depenetrated_per_track_and_bot_spread_is_advisory
## and the contract checks that keep the run honest: test_gate_run_follows_the_adapter_contract.
## Story 026 revise (owner decision 2026-12-05): the golden start boost, spins and pads are injected through DriveState
## (EventInjector); test_injector_* and test_golden_* pin the injection, test_gate_report_prints_injection_matching_the_golden_plan
## checks it ran in the retained gate run. Sector 4 finding (owner request 2026-12-05): a golden spin is the frozen mover hit
## (hit, the mover's hit slowdown profile, hit immunity); test_injector_spin_* and test_spin_* pin it. Sector waivers
## (parity_waivers.json, owner decision 2026-12-05): parity_waiver_test.gd; test_gate_report_applies_every_waiver_in_the_file
## checks the retained run used each one.

const Adapter := preload("res://tests/integration/parity/new_kart_adapter.gd")
const Diag := preload("res://tools/parity/new_kart_diagnostics.gd")
const GOLDEN_DIR: String = "res://production/qa/evidence/core-rebuild-story-001/golden"
## The retained new-kart gate run this suite checks.
const EVIDENCE_DIR: String = "res://production/qa/evidence/core-rebuild-story-026/gate-final"
const CONFIG_PATH: String = "res://tools/parity/parity_config.json"
const WAIVERS_PATH: String = "res://tools/parity/parity_waivers.json"
const PILOT_PATH: String = "res://tools/parity/trace_pilot.gd"
## The adapter whose raw-byte sha1 each gate run records (meta.json "sha1").
const ADAPTER_PATH: String = "res://tests/integration/parity/new_kart_adapter.gd"
const TRACK_JSON: String = "res://build/legacy_tracks/castle_circuit.json"
## The four solo traces of AC-P2 and the two tracks.
const SOLO: PackedStringArray = ["solo_castle_circuit_bike", "solo_castle_circuit_cart",
		"solo_dungeon_depths_bike", "solo_dungeon_depths_cart"]
const TRACKS: PackedStringArray = ["castle_circuit", "dungeon_depths"]
const TIMING: PackedStringArray = ["lap_time", "sector_splits", "top_speed"]
const COUNTS: PackedStringArray = ["drift_boosts", "takeoffs", "landings", "laps", "stuck_intervals"]
## Frozen-frame projection bound (m) at the golden checkpoint and line crossings (what sector splits and laps read): one tick
## of travel at the cart's boosted top speed (35.1 m/s / 60), so a crossing is timed within a tick. Away from the crossings the
## frame may differ more (the frozen road choice has hysteresis near a branch entry; see the story 026 parity report).
const FRAME_TOL_M: float = 0.585
## Rows on each side of a crossing that are projected too.
const FRAME_ROW_PAD: int = 2
## Synthetic loop for the lap counter: length and checkpoints (m).
const LOOP: float = 100.0
const CPS: PackedFloat64Array = [25.0, 50.0, 75.0]
const DT: float = 1.0 / 60.0
const Pilot := preload("res://tools/parity/trace_pilot.gd")
## Golden events per solo trace (story 001 logs and traces): start level, spins, pads.
const GOLDEN_EVENTS: Dictionary = {
	"solo_castle_circuit_bike": [3, 2, 1], "solo_castle_circuit_cart": [3, 1, 1],
	"solo_dungeon_depths_bike": [3, 0, 3], "solo_dungeon_depths_cart": [3, 0, 3],
}
## Golden pad seconds (the onset boost values of the golden traces).
const CASTLE_PAD_S: float = 1.1
const DUNGEON_PAD_S: float = 0.8
const PAD_EPS: float = 1e-6
## Frozen track resources (the spin movers' hit_profile) and the extractor JSON of Dungeon Depths.
const CASTLE_RES: String = "res://assets/tracks/castle_circuit/castle_circuit.tres"
const DUNGEON_RES: String = "res://assets/tracks/dungeon_depths/dungeon_depths.tres"
const DUNGEON_JSON: String = "res://build/legacy_tracks/dungeon_depths.json"
## Castle Circuit's golden Bike spins (frozen frame, golden rows at the logged hits) and the barrels' profile (1 = medium).
const CASTLE_BIKE_SPIN_S: PackedFloat64Array = [445.7, 467.6]
const SPIN_S_TOL_M: float = 0.1
const BARREL_PROFILE: int = 1


## A DriveState stand-in that records the injector's calls.
class FakeDrive extends RefCounted:
	var calls: Array = []
	## What is_hit_immune answers.
	var immune: bool = false

	func apply_start(level: int, stalled: bool) -> void:
		calls.append(["start", level, stalled])

	func is_hit_immune() -> bool:
		return immune

	func hit() -> bool:
		calls.append(["hit"])
		return true

	func apply_hit_slowdown(index: int) -> void:
		calls.append(["slowdown", index])

	func start_hit_immunity() -> void:
		calls.append(["immunity"])

	func take_pad(grounded: bool, on_pad: bool, seconds: float) -> void:
		calls.append(["pad", grounded, on_pad, seconds])


func _named(drive: FakeDrive, kind: String) -> Array:
	return drive.calls.filter(func(c: Array) -> bool: return c[0] == kind)


func _golden(n: String) -> Array:
	return Pilot.parse_trace_csv(FileAccess.get_file_as_string(GOLDEN_DIR.path_join(n + ".csv")))


func _golden_log(n: String) -> String:
	return FileAccess.get_file_as_string(GOLDEN_DIR.path_join(n + ".log"))


func test_golden_start_level_spins_and_tricks_parse_from_the_golden_log() -> void:
	var log_text: String = _golden_log("solo_castle_circuit_bike")
	assert_int(Adapter.parse_start_level(log_text)).is_equal(3)
	assert_array(Array(Adapter.parse_log_times(log_text, Adapter.SPIN_TAG))).is_equal([16.47, 19.07])
	assert_array(Array(Adapter.parse_log_times(log_text, Adapter.TRICK_TAG))).is_equal([37.85])
	assert_int(Adapter.parse_start_level("[debug] finished: laps [1.0] boosts [0, 0, 0]")).is_equal(0)


func test_golden_plan_finds_the_start_spins_and_pads_of_each_solo_trace() -> void:
	for n: String in GOLDEN_EVENTS:
		var inj: Adapter.EventInjector = Adapter.event_injector(_golden(n), _golden_log(n))
		var want: Array = GOLDEN_EVENTS[n]
		assert_int(inj.start_level).override_failure_message(n).is_equal(want[0])
		assert_int(inj.spin_d.size()).override_failure_message(n).is_equal(want[1])
		assert_int(inj.pads.size()).override_failure_message(n).is_equal(want[2])
		var pad_s: float = CASTLE_PAD_S if n.contains("castle") else DUNGEON_PAD_S
		for p: Vector3 in inj.pads:
			assert_float(p.z).is_equal_approx(pad_s, PAD_EPS)
			assert_float(p.y).is_greater(p.x)


func test_golden_spin_distance_is_the_row_of_the_logged_hit() -> void:
	var rows: Array = _golden("solo_castle_circuit_cart")
	var row_d: PackedFloat64Array = Adapter.golden_row_distances(rows)
	var d: PackedFloat64Array = Adapter.golden_spin_distances(rows, row_d, PackedFloat64Array([17.93]))
	var i: int = -1
	for k in rows.size():
		if float(rows[k]["race_time"]) >= 17.925:
			i = k
			break
	assert_float(d[0]).is_equal(row_d[i])
	assert_float(row_d[i]).is_greater(row_d[i - 1])


func test_injector_applies_the_golden_start_level_only_after_a_countdown_press() -> void:
	var inj := Adapter.EventInjector.new()
	inj.start_level = 3
	var pressed := FakeDrive.new()
	inj.start(pressed, true)
	assert_array(pressed.calls).is_equal([["start", 3, false]])
	assert_int(inj.counters()["start_level"]).is_equal(3)
	var idle := FakeDrive.new()
	var inj2 := Adapter.EventInjector.new()
	inj2.start_level = 3
	inj2.start(idle, false)
	assert_array(idle.calls).is_empty()
	assert_int(inj2.counters()["start_level"]).is_equal(0)


func test_injector_fires_each_spin_once_at_its_golden_distance() -> void:
	var inj := Adapter.EventInjector.new()
	inj.spin_d = PackedFloat64Array([100.0, 200.0])
	var drive := FakeDrive.new()
	inj.after_tick(drive, 99.9, true)
	assert_int(_named(drive, "hit").size()).is_equal(0)
	inj.after_tick(drive, 100.0, true)
	assert_int(_named(drive, "hit").size()).is_equal(1)
	inj.after_tick(drive, 150.0, true)
	assert_int(_named(drive, "hit").size()).is_equal(1)
	inj.after_tick(drive, 200.5, true)
	assert_int(_named(drive, "hit").size()).is_equal(2)
	assert_int(inj.counters()["spins_fired"]).is_equal(2)


func test_injector_spin_is_the_frozen_mover_hit_then_slowdown_then_immunity() -> void:
	# Arrange
	var inj := Adapter.EventInjector.new()
	inj.spin_d = PackedFloat64Array([100.0, 200.0])
	inj.spin_profile = PackedInt32Array([1, 2])
	var drive := FakeDrive.new()
	# Act
	inj.after_tick(drive, 100.0, true)
	inj.after_tick(drive, 200.0, true)
	# Assert: the order of src/legacy kart_sim.gd _mover_hit, each spin with its own profile.
	var spin_calls: Array = drive.calls.filter(func(c: Array) -> bool: return c[0] != "pad")
	assert_array(spin_calls).is_equal([["hit"], ["slowdown", 1], ["immunity"], ["hit"], ["slowdown", 2], ["immunity"]])
	var c: Dictionary = inj.counters()
	assert_int(int(c["spin_slowdowns"])).is_equal(2)
	assert_int(int(c["spin_immunities"])).is_equal(2)
	assert_array(c["spin_profiles"]).is_equal([1, 2])


func test_injector_spin_while_hit_immune_does_nothing() -> void:
	# Arrange
	var inj := Adapter.EventInjector.new()
	inj.spin_d = PackedFloat64Array([100.0])
	inj.spin_profile = PackedInt32Array([1])
	var drive := FakeDrive.new()
	drive.immune = true
	# Act
	inj.after_tick(drive, 100.0, true)
	# Assert: the spin is used up (frozen: an immune kart is not hit) and nothing is called.
	assert_array(drive.calls.filter(func(c: Array) -> bool: return c[0] != "pad")).is_empty()
	assert_int(int(inj.counters()["spins_fired"])).is_equal(0)
	drive.immune = false
	inj.after_tick(drive, 101.0, true)
	assert_int(_named(drive, "hit").size()).is_equal(0)


func test_spin_mover_profiles_read_every_spin_mover_of_the_track_resource() -> void:
	# Act
	var castle: Dictionary = Adapter.spin_mover_profiles(FileAccess.get_file_as_string(CASTLE_RES))
	var dungeon: Dictionary = Adapter.spin_mover_profiles(FileAccess.get_file_as_string(DUNGEON_RES))
	# Assert: the barrels (medium); Dungeon's bursts (medium) and mine cart (heavy); no sink or stop mover.
	assert_dict(castle).is_equal({"barrel_0": 1, "barrel_1": 1, "barrel_2": 1})
	assert_dict(dungeon).is_equal({"burst_shore_a": 1, "burst_shore_b": 1, "burst_bridge": 1, "mine_cart": 2})
	assert_dict(Adapter.spin_mover_profiles("[sub_resource]\nid = &\"x\"\nhit_effect = &\"spin\"\n")).is_equal({"x": -1})


func test_spin_profile_is_the_nearest_spin_mover_span_and_ties_must_agree() -> void:
	# Arrange
	var castle_doc: Dictionary = _json(TRACK_JSON)
	var castle: Adapter.FrozenFrame = Adapter.frozen_frame(castle_doc)
	var profiles: Dictionary = Adapter.spin_mover_profiles(FileAccess.get_file_as_string(CASTLE_RES))
	var rows: Array = _golden("solo_castle_circuit_bike")
	# Act
	var spin_s: PackedFloat64Array = Adapter.golden_spin_track_s(castle, rows,
			Adapter.parse_log_times(_golden_log("solo_castle_circuit_bike"), Adapter.SPIN_TAG))
	# Assert: both golden Bike spins are barrel hits (the first 0.7 m before the barrels' span: the hit radius).
	assert_int(spin_s.size()).is_equal(2)
	for i in spin_s.size():
		assert_float(spin_s[i]).is_equal_approx(CASTLE_BIKE_SPIN_S[i], SPIN_S_TOL_M)
		assert_int(Adapter.spin_profile_at(castle, spin_s[i], castle_doc["movers"], profiles)).is_equal(BARREL_PROFILE)
	# Dungeon Depths: inside burst_shore_a's span (medium); two movers on one span: they must agree, else -1.
	var dungeon_doc: Dictionary = _json(DUNGEON_JSON)
	var dungeon: Adapter.FrozenFrame = Adapter.frozen_frame(dungeon_doc)
	var dprof: Dictionary = Adapter.spin_mover_profiles(FileAccess.get_file_as_string(DUNGEON_RES))
	assert_int(Adapter.spin_profile_at(dungeon, 345.0, dungeon_doc["movers"], dprof)).is_equal(1)
	var tied: Array = [{"id": "a", "hit_effect": "spin", "path": -1, "path_from": 10.0, "path_to": 20.0},
			{"id": "b", "hit_effect": "spin", "path": -1, "path_from": 10.0, "path_to": 20.0}]
	assert_int(Adapter.spin_profile_at(dungeon, 15.0, tied, {"a": 1, "b": 2})).is_equal(-1)
	assert_int(Adapter.spin_profile_at(dungeon, 15.0, tied, {"a": 1, "b": 1})).is_equal(1)
	assert_int(Adapter.spin_profile_at(dungeon, 15.0, [], {})).is_equal(-1)


func test_injector_takes_the_pad_inside_a_golden_stretch_and_clears_it_outside() -> void:
	var inj := Adapter.EventInjector.new()
	inj.pads = [Vector3(50.0, 52.0, 0.8)]
	var drive := FakeDrive.new()
	for d in [49.5, 50.0, 51.0, 52.0, 52.5]:
		inj.after_tick(drive, d, true)
	var pads: Array = _named(drive, "pad")
	assert_int(pads.size()).is_equal(5)
	assert_array(pads.map(func(c: Array) -> bool: return c[2])).is_equal([false, true, true, true, false])
	assert_float(float(pads[1][3])).is_equal_approx(0.8, PAD_EPS)
	assert_int(inj.counters()["pad_ticks"]).is_equal(3)
	assert_int(inj.counters()["pad_onsets"]).is_equal(1)
	# Airborne over the pad: take_pad is told so (DriveState ignores it) and no pad tick is counted.
	inj.after_tick(drive, 51.0, false)
	assert_bool(bool(_named(drive, "pad")[5][1])).is_false()
	assert_int(inj.counters()["pad_ticks"]).is_equal(3)


func test_gate_report_prints_injection_matching_the_golden_plan() -> void:
	var rep: Dictionary = _report()
	for n: String in GOLDEN_EVENTS:
		var want: Array = GOLDEN_EVENTS[n]
		var got: Dictionary = rep["traces"][n]["injection"]
		assert_int(int(got["start_level"])).override_failure_message(n).is_equal(want[0])
		assert_int(int(got["spins_planned"])).is_equal(want[1])
		assert_int(int(got["spins_fired"])).override_failure_message(n).is_equal(want[1])
		assert_int(int(got["spin_slowdowns"])).override_failure_message(n).is_equal(want[1])
		assert_int(int(got["spin_immunities"])).override_failure_message(n).is_equal(want[1])
		assert_int(int(got["pads_planned"])).is_equal(want[2])
		assert_int(int(got["pad_onsets"])).override_failure_message(n).is_equal(want[2])
		assert_float(float(got["start_press_time_to_go"])).is_greater(0.0)
	var md: String = FileAccess.get_file_as_string(EVIDENCE_DIR.path_join("report.md"))
	assert_bool(md.contains("## Injected golden events")).is_true()
## JSON round trip of a checkpoint position (float text), metres: a float compare tolerance, not tuning.
const CP_EPS: float = 1e-6


func _json(path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


# Golden rows of trace [param n] as {x, height, z, track_s} floats (the pilot's parser keeps only the columns it reads).
func _golden_positions(n: String) -> Array[Dictionary]:
	var lines: PackedStringArray = FileAccess.get_file_as_string(GOLDEN_DIR.path_join(n + ".csv")).strip_edges().split("\n")
	var head: PackedStringArray = lines[0].split(",")
	var out: Array[Dictionary] = []
	for i in range(1, lines.size()):
		var f: PackedStringArray = lines[i].split(",")
		var row: Dictionary = {}
		for k in ["x", "height", "z", "track_s"]:
			row[k] = float(f[head.find(k)])
		out.append(row)
	return out


func _counter() -> Adapter.FrozenLapCounter:
	var c := Adapter.FrozenLapCounter.new()
	c.checkpoint_s = CPS
	c.track_length = LOOP
	c.wrap_share = Adapter.WRAP_SHARE
	return c


# Drives the counter from s0 forward by step metres per tick for n ticks; returns the ticks that completed a lap.
func _drive(c: Adapter.FrozenLapCounter, s0: float, step: float, n: int) -> Array[int]:
	var out: Array[int] = []
	var prev: float = s0
	for i in n:
		var s: float = fposmod(prev + step, LOOP)
		if c.step(prev, s, float(i + 1) * DT):
			out.append(i)
		prev = s
	return out


func test_frozen_frame_projects_golden_rows_onto_golden_track_s() -> void:
	var frame: Adapter.FrozenFrame = Adapter.frozen_frame(_json(TRACK_JSON))
	var worst: float = 0.0
	for n in ["solo_castle_circuit_cart", "solo_castle_circuit_bike"]:
		var rows: Array[Dictionary] = _golden_positions(n)
		var picks: Array[int] = []
		for i in range(1, rows.size()):
			var a: float = float(rows[i - 1]["track_s"])
			var b: float = float(rows[i]["track_s"])
			var crossed: bool = absf(b - a) > frame.main_length * Adapter.WRAP_SHARE
			for c in frame.checkpoint_s:
				crossed = crossed or (a < c and c <= b)
			if crossed:
				for k in range(maxi(i - FRAME_ROW_PAD, 0), mini(i + FRAME_ROW_PAD + 1, rows.size())):
					picks.append(k)
		assert_int(picks.size()).is_greater(frame.checkpoint_s.size() * (FRAME_ROW_PAD * 2 + 1))
		for i in picks:
			var r: Dictionary = rows[i]
			var s: float = frame.track_s(Vector3(float(r["x"]), float(r["height"]), float(r["z"])))
			var e: float = absf(fposmod(s - float(r["track_s"]) + frame.main_length * 0.5, frame.main_length) - frame.main_length * 0.5)
			worst = maxf(worst, e)
	assert_float(worst).is_less_equal(FRAME_TOL_M)
	assert_float(frame.main_length).is_greater(0.0)


func test_frozen_frame_maps_branch_distance_onto_main_span() -> void:
	var frame: Adapter.FrozenFrame = Adapter.frozen_frame(_json(TRACK_JSON))
	var branch: Dictionary = {"main": false, "length": 10.0, "s_in": 100.0, "s_out": 140.0}
	assert_float(frame.to_main(branch, 5.0)).is_equal_approx(120.0, 1e-9)
	assert_float(frame.to_main({"main": true}, 5.0)).is_equal_approx(5.0, 1e-9)


func test_lap_counter_counts_a_lap_only_after_every_checkpoint() -> void:
	var c := _counter()
	# Start 10 m before the line: the first crossing (tick 9) starts lap 1 and is not a lap; the lap is timed from it.
	var laps: Array[int] = _drive(c, 90.0, 1.0, 110)
	assert_array(laps).is_equal([109])
	assert_int(c.lap_times.size()).is_equal(1)
	assert_float(c.lap_times[0]).is_equal_approx(100.0 * DT, 1e-9)
	assert_int(c.lap).is_equal(2)


func test_lap_counter_first_crossing_starts_lap_one_without_a_lap_time() -> void:
	var c := _counter()
	assert_int(c.lap).is_equal(0)
	assert_bool(c.step(99.0, 0.5, 0.5)).is_false()
	assert_int(c.lap).is_equal(1)
	assert_int(c.lap_times.size()).is_equal(0)
	# A wrap with checkpoints still to pass (here the last one) does not complete the lap.
	assert_bool(c.step(10.0, 55.0, 1.0)).is_false()
	assert_int(c.next_checkpoint).is_equal(2)
	assert_bool(c.step(99.0, 0.5, 2.0)).is_false()
	assert_int(c.lap).is_equal(1)
	assert_int(c.lap_times.size()).is_equal(0)


func test_lap_counter_ignores_backward_moves_and_backward_wraps() -> void:
	var c := _counter()
	assert_bool(c.step(10.0, 30.0, DT)).is_false()
	assert_int(c.next_checkpoint).is_equal(1)
	assert_bool(c.step(30.0, 20.0, DT)).is_false()
	assert_bool(c.step(1.0, 99.0, DT)).is_false()
	assert_int(c.next_checkpoint).is_equal(1)
	# The checkpoint exactly at the new s counts (a < c <= b, parity_report.py split_times).
	assert_bool(c.step(49.0, 50.0, DT)).is_false()
	assert_int(c.next_checkpoint).is_equal(2)


func test_lap_counter_second_lap_time_is_measured_from_the_first_finish() -> void:
	var c := _counter()
	var laps: Array[int] = _drive(c, 99.0, 1.0, 201)
	assert_array(laps).is_equal([100, 200])
	assert_float(c.lap_times[0]).is_equal_approx(100.0 * DT, 1e-9)
	assert_float(c.lap_times[1]).is_equal_approx(100.0 * DT, 1e-9)


func test_yaw_convention_zero_faces_minus_z_and_positive_turns_left() -> void:
	assert_float(Adapter.yaw_of(Basis.IDENTITY)).is_equal_approx(0.0, 1e-6)
	var left: Basis = Adapter.basis_of_yaw(PI / 2.0)
	assert_vector(-left.z).is_equal_approx(Vector3(-1.0, 0.0, 0.0), Vector3.ONE * 1e-6)
	for yaw in [-3.0, -1.5707963267948966, 0.4, 2.9]:
		assert_float(Adapter.yaw_of(Adapter.basis_of_yaw(yaw))).is_equal_approx(yaw, 1e-6)
	assert_float(Adapter.basis_of_yaw(0.7).determinant()).is_equal_approx(1.0, 1e-6)


func test_full_steer_yaw_rate_follows_drive_state_law() -> void:
	var st: VehicleStats = KartDataLoader.load_vehicle(KartDataLoader.CART_PATH)
	assert_float(Adapter.full_steer_yaw_rate(st, 0.0)).is_equal_approx(0.0, 1e-9)
	var half: float = st.full_steer_speed * 0.5
	assert_float(Adapter.full_steer_yaw_rate(st, half)).is_equal_approx(
			st.turn_rate * 0.5 * (1.0 - st.high_speed_steer_damp * half / st.max_speed), 1e-9)
	assert_float(Adapter.full_steer_yaw_rate(st, st.max_speed)).is_equal_approx(
			st.turn_rate * (1.0 - st.high_speed_steer_damp), 1e-9)
	assert_float(Adapter.full_steer_yaw_rate(st, -st.max_speed)).is_equal_approx(st.turn_rate, 1e-9)


func test_race_time_reads_zero_in_countdown_and_one_tick_on_the_first_racing_tick() -> void:
	assert_float(Adapter.race_time_of(179, 180, DT)).is_equal(0.0)
	assert_float(Adapter.race_time_of(180, 180, DT)).is_equal_approx(DT, 1e-12)
	assert_float(Adapter.race_time_of(2715, 180, DT)).is_equal_approx(2536.0 * DT, 1e-9)


func test_row_text_uses_the_capture_header_columns_and_number_text() -> void:
	var text: String = Adapter.row_text({"tick": 7, "race_time": 0.5, "pos": Vector3(1.5, 2.5, -3.5), "speed": 4.0,
			"yaw": -0.25, "track_s": 12.0, "drifting": true, "drift_dir": -1, "drift_tier": 2, "boost": 0.75, "lap": 1,
			"lap_times": PackedFloat64Array([42.25])})
	var head: PackedStringArray = preload("res://tools/capture_traces.gd").TRACE_HEADER.split(",")
	var f: PackedStringArray = text.split(",")
	assert_int(f.size()).is_equal(head.size())
	var want: Dictionary = {"tick": "7", "kart": "0", "x": "1.5", "z": "-3.5", "height": "2.5", "speed": "4",
			"yaw": "-0.25", "track_s": "12", "drifting": "1", "drift_dir": "-1", "drift_tier": "2", "lap": "1",
			"lap_times": String.num_scientific(42.25)}
	for k: String in want:
		assert_str(f[head.find(k)]).is_equal(want[k])


func test_guard_counter_counts_depenetrated_and_its_causes_per_tick() -> void:
	var d: Dictionary = {}
	Adapter.count_guard_events(d, KartBody.EV_DEPENETRATED)
	Adapter.count_guard_events(d, KartBody.EV_DEPENETRATED | KartBody.EV_DEPEN_GUARD)
	Adapter.count_guard_events(d, KartBody.EV_DEPENETRATED | KartBody.EV_DEPEN_GUARD)
	Adapter.count_guard_events(d, KartBody.EV_DEPENETRATED | KartBody.EV_DEPEN_MOVER)
	Adapter.count_guard_events(d, KartBody.EV_LANDED)
	assert_int(int(d.get("depenetrated_ticks", 0))).is_equal(4)
	assert_int(int(d.get("depen_guard_ticks", 0))).is_equal(2)
	assert_int(int(d.get("depen_mover_ticks", 0))).is_equal(1)


func test_diagnostics_sum_counters_per_track_over_vehicles() -> void:
	var metas: Dictionary = {
		"solo_castle_circuit_cart": {"diagnostics": {"depenetrated_ticks": 2, "unusable_face_count": 1}},
		"solo_castle_circuit_bike": {"diagnostics": {"depenetrated_ticks": 3}},
		"solo_dungeon_depths_cart": {"diagnostics": {"depen_guard_ticks": 4}},
	}
	var by: Dictionary = Diag.depenetrated_by_track(metas)
	assert_array(by.keys()).contains_exactly_in_any_order(["castle_circuit", "dungeon_depths"])
	assert_int(int(by["castle_circuit"]["depenetrated_ticks"])).is_equal(5)
	assert_int(int(by["castle_circuit"]["unusable_face_count"])).is_equal(1)
	assert_int(int(by["dungeon_depths"]["depen_guard_ticks"])).is_equal(4)
	assert_int(int(by["dungeon_depths"]["depenetrated_ticks"])).is_equal(0)
	assert_str(Diag.track_of("solo_dungeon_depths_bike")).is_equal("dungeon_depths")


func test_diagnostics_finish_spread_over_finished_karts_only() -> void:
	var csv: String = "tick,kart,race_time,lap,lap_times\n0,0,1,0,\n0,1,1,0,\n0,2,1,0,\n" \
			+ "9,0,50,1,20;21\n9,1,50,1,20;23.5\n9,2,50,1,30\n"
	var g: Dictionary = Diag.finish_spread(csv)
	assert_int(int(g["karts"])).is_equal(3)
	assert_int(int(g["finished"])).is_equal(2)
	assert_float(float(g["spread_s"])).is_equal_approx(2.5, 1e-9)
	assert_bool(bool(g["gating"])).is_false()


func test_gate_run_follows_the_adapter_contract() -> void:
	var cps: Dictionary = {}
	for t in TRACKS:
		cps[t] = _json("res://build/legacy_tracks/%s.json" % t)["checkpoint_s"]
	for n in SOLO:
		for ext in [".csv", ".log", ".meta.json"]:
			assert_bool(FileAccess.file_exists(EVIDENCE_DIR.path_join(n + ext))).override_failure_message(n + ext).is_true()
		var meta: Dictionary = _json(EVIDENCE_DIR.path_join(n + ".meta.json"))
		for k in ["track_length", "checkpoint_s", "pilot", "config_warnings", "sha1", "diagnostics"]:
			assert_bool(meta.has(k)).override_failure_message("%s lacks %s" % [n, k]).is_true()
		assert_str(str(meta["adapter"])).is_equal("new_kart")
		var want: Array = cps[Diag.track_of(n)]
		assert_int((meta["checkpoint_s"] as Array).size()).is_equal(want.size())
		for i in want.size():
			assert_float(float(meta["checkpoint_s"][i])).is_equal_approx(float(want[i]), CP_EPS)
		assert_array(meta["config_warnings"]).is_empty()
		assert_str(str(meta["sha1"]["trace_pilot.gd"])).is_equal(Adapter.file_sha1(PILOT_PATH))
		assert_str(str(meta["sha1"]["parity_config.json"])).is_equal(Adapter.file_sha1(CONFIG_PATH))
		assert_str(str(meta["sha1"]["new_kart_adapter.gd"])).override_failure_message(
				"%s was captured with another new_kart_adapter.gd: re-run tools/parity/run_parity.sh" % n) \
				.is_equal(Adapter.file_sha1(ADAPTER_PATH))
		var head: String = FileAccess.get_file_as_string(EVIDENCE_DIR.path_join(n + ".csv")).get_slice("\n", 0)
		assert_str(head).is_equal(preload("res://tools/capture_traces.gd").TRACE_HEADER)


# Report entry of trace [param n] (report.json of the gate run).
func _report() -> Dictionary:
	return _json(EVIDENCE_DIR.path_join("report.json"))


func test_timing_gate_lap_time_sector_splits_top_speed_within_tolerance() -> void:
	var rep: Dictionary = _report()
	for n in SOLO:
		for m in TIMING:
			assert_bool(bool(rep["traces"][n]["within"][m])).override_failure_message(
					"%s %s error %s" % [n, m, rep["traces"][n]["error"][m]]).is_true()


func test_gate_report_applies_every_waiver_in_the_file() -> void:
	# Arrange
	var waivers: Dictionary = _json(WAIVERS_PATH)
	# Act
	var got: Array = _report().get("waivers", [])
	# Assert: one WAIVED entry per waiver in the file (a stale waiver shows as NO-SECTOR / NO-TRACE / ABOVE-CAP here).
	assert_int(got.size()).is_equal((waivers["waivers"] as Array).size())
	for e: Dictionary in got:
		assert_str(str(e["status"])).override_failure_message("%s" % e).is_equal("WAIVED")
		assert_float(float(e["error"])).is_less_equal(float(e["max"]))


func test_counts_gate_boosts_air_laps_and_stuck_within_tolerance() -> void:
	var rep: Dictionary = _report()
	for n in SOLO:
		for m in COUNTS:
			assert_bool(bool(rep["traces"][n]["within"][m])).override_failure_message(
					"%s %s error %s" % [n, m, rep["traces"][n]["error"][m]]).is_true()


func test_diagnostics_count_depenetrated_per_track_and_bot_spread_is_advisory() -> void:
	var doc: Dictionary = _json(EVIDENCE_DIR.path_join("diagnostics.json"))
	var by: Dictionary = doc["depenetrated_by_track"]
	assert_array(by.keys()).contains_exactly_in_any_order(Array(TRACKS))
	for t in TRACKS:
		for k in Diag.DIAG_KEYS:
			assert_bool(by[t].has(k)).is_true()
	var bots: Dictionary = doc["bot_finish_spread"]
	assert_array(bots.keys()).contains_exactly_in_any_order(["bots_castle_circuit", "bots_dungeon_depths"])
	for n: String in bots:
		assert_bool(bool(bots[n]["golden"]["gating"])).is_false()
		assert_int(int(bots[n]["golden"]["finished"])).is_greater(1)
	# Advisory: the report's gate verdict does not read the bot traces (only solo_ entries).
	for n: String in _report()["traces"]:
		assert_bool(n.begins_with("solo_")).is_true()
