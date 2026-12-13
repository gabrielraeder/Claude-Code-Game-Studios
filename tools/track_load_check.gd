extends SceneTree
## Loads one track's baked package through TrackLoader.load_track, unmirrored and then mirrored, the race's own
## load (ADR-0005 section 6), and prints the result: the last step of tools/track_build.sh (ADR-0005 section 4,
## Course Data AC1). Core-rebuild story 071.
##
## Run:   godot --headless --path . -s res://tools/track_load_check.gd -- --track=<track_id> [--root=<dir>]
## --root (default TrackLoader.TRACKS_ROOT) exists for the tool's tests, as in tools/track_import_preset.gd.
## Prints one "TRACK_LOAD <unmirrored|mirrored> OK ... mirrored=<true|false>" or "TRACK_LOAD <side> REFUSED ..." line
## per load tried (the first refusal stops it), then exactly one anchored result line:
##   "TRACK_LOAD RESULT PASS <track_id>: loads unmirrored and mirrored"
##   "TRACK_LOAD RESULT FAIL <track_id>: <side>: <the loader's problem>"
## Exit 0 pass, 1 refused, 2 bad usage. The verdict of the build is track_build.sh's (it reads the RESULT line
## and the exit code). The OK line's mirrored= field is the loaded track's own LoadedTrack.mirrored (observed, not the
## side asked for); a load that comes back with the other side is a refusal, so an OK line's side and its mirrored=
## always agree (story 071 review, mutant M4).

const _Loader = preload("res://src/pipeline/track_loader.gd")
const _Loaded = preload("res://src/pipeline/loaded_track.gd")

const EXIT_PASS: int = 0
const EXIT_REFUSED: int = 1
const EXIT_USAGE: int = 2
## The anchored prefix of the one result line track_build.sh decides from.
const RESULT_PREFIX: String = "TRACK_LOAD RESULT "


func _initialize() -> void:
	var args: Dictionary = {"track": "", "root": _Loader.TRACKS_ROOT}
	for arg: String in OS.get_cmdline_user_args():
		var parts: PackedStringArray = arg.trim_prefix("--").split("=", true, 1)
		if not arg.begins_with("--") or parts.size() != 2 or not args.has(parts[0]):
			_finish(EXIT_USAGE, PackedStringArray([RESULT_PREFIX + "FAIL : unknown argument %s (usage: -- --track=<track_id> [--root=<dir>])" % arg]))
			return
		args[parts[0]] = parts[1]
	if String(args["track"]).is_empty():
		_finish(EXIT_USAGE, PackedStringArray([RESULT_PREFIX + "FAIL : no track id (usage: -- --track=<track_id> [--root=<dir>])"]))
		return
	var lines: PackedStringArray = check(StringName(args["track"]), _Loader.new(String(args["root"])))
	_finish(EXIT_PASS if lines[lines.size() - 1].begins_with(RESULT_PREFIX + "PASS ") else EXIT_REFUSED, lines)


func _finish(code: int, lines: PackedStringArray) -> void:
	for line: String in lines:
		print(line)
	quit(code)


## Loads [param track_id] through [param loader] unmirrored, then mirrored (stopping at the first refusal), and
## returns one line per load tried and the result line last (class doc). Never throws: a refusal is a line.
## [param loader] is typed with the preloaded script _Loader, which is TrackLoader itself: ADR-0005 NV-7 loads the
## scripts the loader touches by path, so this tool does not depend on the global class cache (a fresh clone).
## [codeblock]
## var lines: PackedStringArray = TrackLoadCheck.check(&"test_track", TrackLoader.new())
## # [..., "TRACK_LOAD RESULT PASS test_track: loads unmirrored and mirrored"]
## [/codeblock]
static func check(track_id: StringName, loader: _Loader) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	var loaded: _Loaded = _Loaded.new()
	for mirrored: bool in [false, true]:
		var side: String = "mirrored" if mirrored else "unmirrored"
		var err: Error = loader.load_track(track_id, mirrored, loaded)
		if err != OK:
			lines.append("TRACK_LOAD %s REFUSED %s %s: %s" % [side, loader.package_path(track_id), error_string(err), loaded.problem])
			lines.append(RESULT_PREFIX + "FAIL %s: %s: %s" % [track_id, side, loaded.problem])
			loaded.dispose()
			return lines
		if loaded.mirrored != mirrored:
			var problem: String = "asked for a %s load, the loader returned mirrored=%s" % [side, loaded.mirrored]
			lines.append("TRACK_LOAD %s REFUSED %s: %s" % [side, loader.package_path(track_id), problem])
			lines.append(RESULT_PREFIX + "FAIL %s: %s: %s" % [track_id, side, problem])
			loaded.dispose()
			return lines
		lines.append("TRACK_LOAD %s OK %s: %d ground triangles, %d wall shapes, %d gates, bake_key %s, mirrored=%s" % [
				side, loaded.package_path, loaded.collision.ground_triangle_count(),
				loaded.collision.wall_faces.size(), loaded.course.gate_count(), loaded.package.bake_key.left(16), loaded.mirrored])
	loaded.dispose()
	lines.append(RESULT_PREFIX + "PASS %s: loads unmirrored and mirrored" % track_id)
	return lines
