extends SceneTree
## Test helper for drive_test_package_test.gd (core-rebuild story 041): runs the story-027 drive scene's package mode
## in a project whose test track was baked by its own --import, and writes one line per step to a file.
##
## Run:   godot --headless --path <project> -s res://tests/integration/drive_test/package_drive_check.gd -- <out file>
## Steps (each writes "PKG_CHECK <step> <OK|FAIL> <details>"):
##   legacy         start(castle_circuit, cart), TICKS ticks
##   package        start_package(test_track, cart), TICKS ticks with the player on autopilot (full throttle along
##                  the main road): speed, the distance along the main road at spawn and at the end, the surfaces
##   vehicle        set_vehicle(bike) stays in package mode
##   legacy_again   start(castle_circuit, cart) after the package, TICKS ticks
##   refused        start_package(no_such_track, cart): the problem, and whether a package stayed loaded
##   refused_vehicle set_vehicle(cart) after the refusal: the problem (must name the package, not a legacy track)
## then frees the scene and quits 0; "PKG_CHECK done" is the last line. The verdict is the caller's: the result lives
## in the file because a -s run can stall at engine exit after its work (see tools/ci/fresh_clone_load_check.gd).

const DriveTestScene = preload("res://tools/drive_test/drive_test.tscn")

## Ticks stepped per step (5 s at 60 Hz): long enough to leave the spawn at full throttle.
const TICKS: int = 300
const LEGACY_TRACK: String = "castle_circuit"
const PACKAGE_TRACK: String = "test_track"
const MISSING_TRACK: String = "no_such_track"
const PLAYER: int = 0

var _lines: PackedStringArray = PackedStringArray()
var _ran: bool = false


# The work runs in the first frame, not in _initialize: run from _initialize, the drive scene added to root had not run
# its _ready yet (no camera, no input actions; seen in the first run of drive_test_package_test.gd).
func _process(_delta: float) -> bool:
	if _ran:
		return false
	_ran = true
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() != 1:
		print("PKG_CHECK usage: -- <out file>")
		quit(2)
		return false
	var scene: Node = DriveTestScene.instantiate()
	scene.autostart = false
	scene.manual_step = true
	root.add_child(scene)
	run_steps(scene)
	scene.queue_free()
	_lines.append("PKG_CHECK done")
	var f: FileAccess = FileAccess.open(args[0], FileAccess.WRITE)
	if f == null:
		print("PKG_CHECK cannot write %s: %s" % [args[0], error_string(FileAccess.get_open_error())])
		quit(2)
		return false
	f.store_string("
".join(_lines) + "
")
	f.close()
	quit(0)
	return false


## The six steps on [param scene] (a drive scene with autostart and stepping off), in order.
func run_steps(scene: Node) -> void:
	_legacy(scene, "legacy")
	var problem: String = scene.start_package(PACKAGE_TRACK, "cart")
	if problem.is_empty():
		var s0: float = scene.route_distance(PLAYER)
		scene.autopilot = true
		for i in TICKS:
			scene.step_tick()
		scene.autopilot = false
		_lines.append("PKG_CHECK package OK speed %.2f s_start %.1f s_end %.1f length %.1f y %.2f surfaces %s" % [
				scene.kart_speed(PLAYER), s0, scene.route_distance(PLAYER), scene.route_length(),
				scene.kart_position(PLAYER).y, ",".join(scene.track_surface_kinds())])
	else:
		_lines.append("PKG_CHECK package FAIL %s" % problem)
	problem = scene.set_vehicle("bike")
	_lines.append("PKG_CHECK vehicle %s track %s vehicle %s package_loaded %s" % ["OK" if problem.is_empty() else "FAIL " + problem,
			scene.track_name(), scene.vehicle_name(), scene.package_loaded()])
	_legacy(scene, "legacy_again")
	problem = scene.start_package(MISSING_TRACK, "cart")
	_lines.append("PKG_CHECK refused %s package_loaded %s" % ["FAIL accepted" if problem.is_empty() else "OK " + problem,
			scene.package_loaded()])
	problem = scene.set_vehicle("cart")
	_lines.append("PKG_CHECK refused_vehicle %s" % ("FAIL accepted" if problem.is_empty() else "OK " + problem))


func _legacy(scene: Node, step: String) -> void:
	var problem: String = scene.start(LEGACY_TRACK, "cart")
	if not problem.is_empty():
		_lines.append("PKG_CHECK %s FAIL %s" % [step, problem])
		return
	for i in TICKS:
		scene.step_tick()
	_lines.append("PKG_CHECK %s OK track %s ticks %d package_loaded %s" % [step, scene.track_name(), scene.tick_count(),
			scene.package_loaded()])
