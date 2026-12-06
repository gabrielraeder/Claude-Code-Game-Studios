extends GdUnitTestSuite
## Core-rebuild story 027 smoke test of the debug drive scene (tools/drive_test/, a tool, not shipping): the scene loads the
## baked Castle Circuit and Dungeon Depths (build/legacy_tracks/, tools/legacy_track_export.gd), spawns both karts, steps
## TICKS ticks through the native RaceSim without errors, switches the vehicle, and its capture-mode argument parser rejects
## unknown shots and arguments.
##   test_parse_args_accepts_known_shots
##   test_parse_args_rejects_unknown_shot_and_argument
##   test_scene_loads_both_tracks_steps_and_switches_vehicle
## Story 041 (package mode, --package=<id>):
##   test_parse_args_accepts_a_package_track_and_rejects_a_bad_id
##   test_parse_args_rejects_an_empty_package_and_package_with_track
##   (the package-mode drive itself: drive_test_package_test.gd)

const _GUARD = preload("res://tests/unit/native/native_test_guard.gd")
const DriveTestScene = preload("res://tools/drive_test/drive_test.tscn")
const DriveTest = preload("res://tools/drive_test/drive_test.gd")

## Ticks stepped per track and vehicle (2 s at 60 Hz).
const TICKS: int = 120
## The scripted kart must have moved at least this far (m) in TICKS ticks.
const MIN_BOT_TRAVEL: float = 1.0


func before() -> void:
	assert_str(_GUARD.problem()).is_empty()


func test_parse_args_accepts_known_shots() -> void:
	for shot: String in ["drift_t3", "wall_impact", "landing", "drive", "surface:grass", "surface:boost_pad"]:
		var args: Dictionary = DriveTest.parse_args(PackedStringArray(["--capture=" + shot, "--track=dungeon_depths",
				"--vehicle=bike"]))
		assert_str(args["problem"]).override_failure_message("shot %s: %s" % [shot, args["problem"]]).is_empty()
		assert_str(args["shot"]).is_equal(shot)
	var plain: Dictionary = DriveTest.parse_args(PackedStringArray())
	assert_str(plain["problem"]).is_empty()
	assert_str(plain["track"]).is_equal("castle_circuit")
	assert_str(plain["vehicle"]).is_equal("cart")


func test_parse_args_rejects_unknown_shot_and_argument() -> void:
	for args: Array in [["--capture=barrel_roll"], ["--capture=surface:lava"], ["--capture=surface:"], ["--bogus=1"],
			["--track=rainbow_road"], ["--vehicle=boat"]]:
		var parsed: Dictionary = DriveTest.parse_args(PackedStringArray(args))
		assert_str(parsed["problem"]).override_failure_message("%s was accepted" % str(args)).is_not_empty()


## Story 041: --package=<id> selects a pipeline track (TrackLoader); an invalid track id is refused.
func test_parse_args_accepts_a_package_track_and_rejects_a_bad_id() -> void:
	var args: Dictionary = DriveTest.parse_args(PackedStringArray(["--package=test_track", "--capture=surface:road"]))
	assert_str(args["problem"]).is_empty()
	assert_str(args["package"]).is_equal("test_track")
	var bad: Dictionary = DriveTest.parse_args(PackedStringArray(["--package=Test Track"]))
	assert_str(bad["problem"]).starts_with("package: ")


## Story 041: an empty --package= is refused (it would silently mean the legacy track), and so is --package with
## --track (package mode would ignore the track).
func test_parse_args_rejects_an_empty_package_and_package_with_track() -> void:
	var empty: Dictionary = DriveTest.parse_args(PackedStringArray(["--package="]))
	assert_str(empty["problem"]).starts_with("package: ")
	var both: Dictionary = DriveTest.parse_args(PackedStringArray(["--package=test_track", "--track=castle_circuit"]))
	assert_str(both["problem"]).contains("exclusive")


func test_scene_loads_both_tracks_steps_and_switches_vehicle() -> void:
	var scene: Node = auto_free(DriveTestScene.instantiate())
	scene.autostart = false
	scene.manual_step = true
	add_child(scene)
	for track: String in ["castle_circuit", "dungeon_depths"]:
		for vehicle: String in ["cart", "bike"]:
			var problem: String = scene.start(track, vehicle) if vehicle == "cart" else scene.set_vehicle(vehicle)
			assert_str(problem).override_failure_message("%s %s: %s" % [track, vehicle, problem]).is_empty()
			assert_str(scene.track_name()).is_equal(track)
			assert_str(scene.vehicle_name()).is_equal(vehicle)
			var bot_start: Vector3 = scene.kart_position(1)
			for i in TICKS:
				scene.step_tick()
			assert_int(scene.tick_count()).is_equal(TICKS)
			for slot in 2:
				var p: Vector3 = scene.kart_position(slot)
				assert_bool(p.is_finite()).override_failure_message("%s %s slot %d at %s" % [track, vehicle, slot, p]).is_true()
			assert_float(scene.kart_position(1).distance_to(bot_start)).is_greater(MIN_BOT_TRAVEL)
		assert_bool(scene.track_surface_kinds().has("road")).is_true()
