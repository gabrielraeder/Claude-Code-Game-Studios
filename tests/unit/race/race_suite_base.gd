extends GdUnitTestSuite
## Shared base of the race-tick suites (core-rebuild story 068). It names no native class: each suite that does
## preloads native_test_guard.gd and calls it in before(). Holds the refusal helper (an ERR_FAIL is an engine
## error: the logger sees its text, and gdUnit4 needs assert_error to accept it) and the tick driver.

const SIM_HZ_DT: float = 1.0 / 60.0


## Collects the messages the engine's error handler delivers while a call runs.
class ErrorCapture extends Logger:
	var messages: Array[String] = []

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		messages.append(code)
		messages.append(rationale)


## Runs [param call] once with the logger attached and asserts that the engine reported an error whose text contains
## [param fragment]. The call runs ONCE: gdUnit4's own error monitor sees the same engine error and would fail the test,
## so the entries this call added to the monitor are erased after the capture proved the refusal (the monitor is the one
## gdUnit4 itself uses in assert_error). Refusals must leave the state unchanged: see refuses_unchanged().
func refuses(call: Callable, fragment: String) -> void:
	var monitor: Object = GdUnitThreadManager.get_current_context().get_execution_context().error_monitor
	var known: int = monitor.log_entries().size()
	var capture: ErrorCapture = ErrorCapture.new()
	OS.add_logger(capture)
	call.call()
	OS.remove_logger(capture)
	var fresh: Array = monitor.log_entries().slice(known)
	for entry in fresh:
		monitor.erase_log_entry(entry)
	assert_bool(capture.messages.is_empty()).override_failure_message("the call was not refused: no engine error").is_false()
	var found: bool = false
	for text: String in capture.messages:
		if text.contains(fragment):
			found = true
	assert_bool(found).override_failure_message("no engine error contains '%s'; got %s" % [fragment, capture.messages]).is_true()


## Everything a caller can read from [param sim] (the sim under test, typed Object so this base names no native class), as copies: the full before/after comparison key set.
func state_of(sim: Object) -> Dictionary:
	return {
		"tick": sim.call(&"tick"),
		"tick_time": sim.call(&"tick_time"),
		"snapshots": sim.call(&"snapshots").duplicate(),
		"progress": sim.call(&"progress").duplicate(),
		"stage_usec": sim.call(&"stage_usec").duplicate(),
		"event_count": sim.call(&"event_count"),
		"event_headers": sim.call(&"event_headers").duplicate(),
		"event_payload": sim.call(&"event_payload").duplicate(),
		"overflowed": sim.call(&"events_overflowed"),
	}


## Asserts that two state_of() results are equal key by key (values compared by content).
func assert_state_equal(before_state: Dictionary, after_state: Dictionary) -> void:
	for key: String in before_state:
		assert_bool(before_state[key] == after_state[key]).override_failure_message("a refused call changed %s: %s -> %s" % [key, before_state[key], after_state[key]]).is_true()


## refuses() plus a full before/after comparison of snapshots(), progress(), event_count() and the rest of state_of().
func refuses_unchanged(sim: Object, call: Callable, fragment: String) -> void:
	var before_state: Dictionary = state_of(sim)
	refuses(call, fragment)
	assert_state_equal(before_state, state_of(sim))


## Zero rows for [param local] driver rows.
func driver_rows(local: int, steer: float = 0.0) -> PackedFloat32Array:
	var rows: PackedFloat32Array = PackedFloat32Array()
	rows.resize(local * RaceLayout.DRIVER_STRIDE)
	rows.fill(0.0)
	for i in local:
		rows[i * RaceLayout.DRIVER_STRIDE + RaceLayout.DRIVER_STEER] = steer
	return rows


## Zero rows (identity basis) for [param remote] remote rows.
func remote_rows(remote: int) -> PackedFloat32Array:
	var rows: PackedFloat32Array = PackedFloat32Array()
	rows.resize(remote * RaceLayout.REMOTE_STRIDE)
	rows.fill(0.0)
	for i in remote:
		var base: int = i * RaceLayout.REMOTE_STRIDE + RaceLayout.SNAP_BASIS
		rows[base] = 1.0
		rows[base + 4] = 1.0
		rows[base + 8] = 1.0
	return rows


## A valid setup dictionary for [param roles].
func setup_for(roles: PackedInt32Array, capacity: int = 4) -> Dictionary:
	return {
		"schema_version": RaceLayout.SETUP_SCHEMA_VERSION,
		"slot_count": roles.size(),
		"slot_roles": roles,
		"seeds": PackedInt64Array([11, 22, 33]),
		"event_capacity": capacity,
	}
