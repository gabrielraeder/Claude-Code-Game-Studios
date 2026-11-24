extends SceneTree
## Release-DLL evidence for core-rebuild story 068 (engine and QL reviews). Run it with the bench DLL in the debug slot
## (`bash tools/build_native.sh --bench`, then `--restore`):
##   godot --headless --path . -s res://production/qa/evidence/core-rebuild-story-068/release_race_probe.gd
## A gdUnit4 suite cannot run there cleanly (native_test_guard refuses while bench.lock exists), so this script checks
## what must hold on the template_release build: the stage-order refusal for every stage, the refusal of every bound method
## on an unbuilt object, the stage timers (sum above zero), no debug_* seam bound, the begin_tick tick check, the place
## write into the published snapshot, and a flat heap over 600 ticks. Prints PASS/FAIL lines; exit 0 only when all pass.
## The ERROR lines it provokes (stage called out of order, not built) are the refusals being observed.

const SLOT_ROLES: PackedInt32Array = [0, 1, 2]
const WARM_TICKS: int = 20
const HEAP_TICKS: int = 600
## Static memory growth allowed over the heap run, bytes.
const HEAP_TOLERANCE: int = 256

var _failures: int = 0


## Collects the messages the engine's error handler delivers while a call runs.
class Capture extends Logger:
	var messages: Array[String] = []

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool, _error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		messages.append(code)
		messages.append(rationale)


func _check(name: String, ok: bool, detail: String = "") -> void:
	print(("PASS " if ok else "FAIL ") + name + ((" (" + detail + ")") if not detail.is_empty() else ""))
	if not ok:
		_failures += 1


## True when running [param call] made the engine report an error containing [param fragment].
func _refused(call: Callable, fragment: String) -> bool:
	var capture: Capture = Capture.new()
	OS.add_logger(capture)
	call.call()
	OS.remove_logger(capture)
	for text: String in capture.messages:
		if text.contains(fragment):
			return true
	return false


func _setup() -> Dictionary:
	return {"schema_version": 1, "slot_count": 3, "slot_roles": SLOT_ROLES, "seeds": PackedInt64Array([1, 2]), "event_capacity": 4}


func _driver() -> PackedFloat32Array:
	var rows: PackedFloat32Array = PackedFloat32Array()
	rows.resize(6)
	rows.fill(0.0)
	return rows


func _remote() -> PackedFloat32Array:
	var rows: PackedFloat32Array = PackedFloat32Array()
	rows.resize(16)
	rows.fill(0.0)
	rows[3] = 1.0
	rows[7] = 1.0
	rows[11] = 1.0
	return rows


func _stage(sim: RaceSim, stage: int, tick: int) -> void:
	match stage:
		0: sim.begin_tick(tick)
		1: sim.apply_events(PackedInt32Array(), PackedFloat32Array())
		2: sim.step_drive(_driver())
		3: sim.step_bodies()
		4: sim.set_remote(_remote(), 0)
		5: sim.step_contact()
		6: sim.step_progress_items_hazards()
		7: sim.end_tick()


func _tick(sim: RaceSim, tick: int) -> void:
	for stage in 8:
		_stage(sim, stage, tick)


func _init() -> void:
	_check("the loaded DLL is the bench (template_release) build", DogworksCore.build_target() == "bench", "build_target=" + str(DogworksCore.build_target()))
	var seams: PackedStringArray = PackedStringArray()
	for entry: Dictionary in ClassDB.class_get_method_list(&"RaceSim", true):
		if String(entry["name"]).begins_with("debug_"):
			seams.append(entry["name"])
	_check("no debug_ seam is bound on the release DLL", seams.is_empty(), "bound: %s" % [seams])
	# One refusal per stage, from a fresh sim, then the tick completes.
	for stage in 8:
		var sim: RaceSim = RaceSim.create(_setup())
		if stage == 0:
			sim.begin_tick(0)
		var refused: bool = _refused(func() -> void: _stage(sim, stage, 1), "out of order")
		_check("stage %d called out of order is refused" % stage, refused)
		for rest in range(1 if stage == 0 else 0, 8):
			_stage(sim, rest, 0)
		_check("stage %d refusal left the tick completable (snapshot tick 0)" % stage, int(sim.snapshots()[19]) == 0)
		sim.dispose()
	# Every bound instance method refuses on an unbuilt object (arguments built from the declared types).
	var unbuilt: int = 0
	var missed: PackedStringArray = PackedStringArray()
	for entry: Dictionary in ClassDB.class_get_method_list(&"RaceSim", true):
		var name: String = entry["name"]
		if (entry["flags"] as int) & METHOD_FLAG_STATIC or name == "is_built" or name == "dispose":
			continue
		var args: Array = []
		for arg: Dictionary in entry["args"]:
			args.append(type_convert(null, arg["type"]) if arg["type"] != TYPE_PACKED_FLOAT32_ARRAY else PackedFloat32Array())
		var target: RaceSim = RaceSim.new()
		unbuilt += 1
		if not _refused(Callable(target, name).bindv(args), "not built"):
			missed.append(name)
	_check("every bound method refuses on an unbuilt object", unbuilt > 0 and missed.is_empty(), "%d methods, missed: %s" % [unbuilt, missed])
	# begin_tick tick check and the place write into the published snapshot.
	var s1: RaceSim = RaceSim.create(_setup())
	_tick(s1, 5)
	_check("a repeated tick is refused", _refused(func() -> void: s1.begin_tick(5), "greater than the last tick"))
	s1.place(0, PackedFloat32Array([1, 2, 3, 1, 0, 0, 0, 1, 0, 0, 0, 1]))
	_check("place writes the published snapshot row (position and teleported)", s1.snapshot_position(0) == Vector3(1, 2, 3) and (s1.snapshot_flags(0) & 1) == 1)
	s1.dispose()
	# Stage timers on the release DLL: the sum is above zero.
	var s2: RaceSim = RaceSim.create(_setup())
	_tick(s2, 0)
	var total: float = 0.0
	for value: float in s2.stage_usec():
		total += value
	_check("stage timers record a positive total on the release DLL", total > 0.0, "total %f usec over %d stages" % [total, s2.stage_usec().size()])
	# Heap flat over 600 ticks with a refreshing consumer.
	var snaps: PackedFloat32Array
	var progress: PackedFloat32Array
	var usec: PackedFloat64Array
	var heads: PackedInt32Array
	for t in range(1, 1 + WARM_TICKS):
		_tick(s2, t)
		snaps = s2.snapshots()
	var before: int = OS.get_static_memory_usage()
	for t in range(1 + WARM_TICKS, 1 + WARM_TICKS + HEAP_TICKS):
		_tick(s2, t)
		snaps = s2.snapshots()
		progress = s2.progress()
		usec = s2.stage_usec()
		heads = s2.event_headers()
	var growth: int = OS.get_static_memory_usage() - before
	_check("heap is flat over %d ticks on the release DLL" % HEAP_TICKS, growth <= HEAP_TOLERANCE, "growth %d bytes" % growth)
	s2.dispose()
	print("RELEASE_RACE_PROBE failures=%d" % _failures)
	quit(1 if _failures > 0 else 0)
