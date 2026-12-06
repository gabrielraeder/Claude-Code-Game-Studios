extends SceneTree
## Loads tracks through TrackLoader after an --import and writes one line per track to a file (the helper
## for tools/ci/fresh_clone_import.sh; ADR-0005 NV-15). Core-rebuild story 041.
##
## Run:   godot --headless --path <project> -s res://tools/ci/fresh_clone_load_check.gd -- <out file> <id...>
## Writes "FRESH_CLONE LOAD <id> OK visual=<yes|no>" or "FRESH_CLONE LOAD <id> REFUSED <error>: <problem>"
## per id to <out file> (the result lives in the file: a -s run can stall at engine exit after its work, so
## the caller wraps it in a timeout and reads the file). Exit 0 when every line was written, 2 on bad usage
## or an unwritable file. The verdict is the caller's.

const _Loader = preload("res://src/pipeline/track_loader.gd")
const _Loaded = preload("res://src/pipeline/loaded_track.gd")


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	if args.size() < 2:
		print("FRESH_CLONE LOAD usage: -- <out file> <track id...>")
		quit(2)
		return
	var lines: PackedStringArray = PackedStringArray()
	for i: int in range(1, args.size()):
		lines.append(line_for(StringName(args[i])))
	var f: FileAccess = FileAccess.open(args[0], FileAccess.WRITE)
	if f == null:
		print("FRESH_CLONE LOAD cannot write %s: %s" % [args[0], error_string(FileAccess.get_open_error())])
		quit(2)
		return
	f.store_string("\n".join(lines) + "\n")
	f.close()
	quit(0)


## The line for [param track_id]: an unmirrored TrackLoader load and the visual scene instanced.
## Example: [code]line_for(&"test_track")[/code] -> "FRESH_CLONE LOAD test_track OK visual=yes".
static func line_for(track_id: StringName) -> String:
	var out: _Loaded = _Loaded.new()
	var err: Error = _Loader.new().load_track(track_id, false, out)
	var line: String
	if err == OK:
		var visual: Node3D = out.instantiate_visual()
		line = "FRESH_CLONE LOAD %s OK visual=%s" % [track_id, "yes" if visual != null else "no"]
		if visual != null:
			visual.free()
	else:
		line = "FRESH_CLONE LOAD %s REFUSED %s: %s" % [track_id, error_string(err), out.problem]
	out.dispose()
	return line
