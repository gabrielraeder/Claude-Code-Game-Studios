extends RefCounted
## Shared by the core-rebuild story 037 pipeline suites (exporter_round_trip_test.gd, blender_export_test.gd):
## the external tool paths (one place for the BLENDER / GIT_BASH defaults), a process runner with a
## deadline, scratch-tree removal and the .glb normaliser of the byte-for-byte test. Preloaded by path.

## Environment variable naming blender.exe, and the pinned default (ADR-0005 platform layer).
const BLENDER_ENV: String = "BLENDER"
const DEFAULT_BLENDER: String = "C:/Program Files/Blender Foundation/Blender 5.3/blender.exe"
## Environment variable naming Git Bash's bash.exe, and its default. A plain "bash" on Windows can be
## WSL's, which cannot open C:/ paths.
const GIT_BASH_ENV: String = "GIT_BASH"
const DEFAULT_GIT_BASH: String = "C:/Program Files/Git/bin/bash.exe"
## Environment variable through which --python-expr code finds tools/blender/ (never interpolated into code).
const TOOLS_DIR_ENV: String = "DW_TOOLS_BLENDER_DIR"
## Poll interval of run() while the process has nothing to read, ms.
const POLL_MS: int = 20
## After the process exits, run() keeps reading until the pipes have been quiet this long, ms: on Windows
## (4.8-beta3, probed) the exit can be seen before its last output reaches the pipe.
const DRAIN_QUIET_MS: int = 500
## Bytes read from a pipe per poll.
const READ_CHUNK: int = 65536
## GLB layout (glTF 2.0 binary): 12-byte header, then chunks of [length u32, type u32, data].
const GLB_HEADER_BYTES: int = 12
const GLB_CHUNK_HEADER_BYTES: int = 8


## The path in environment variable [param env], else [param fallback].
static func tool_path(env: String, fallback: String) -> String:
	var path: String = OS.get_environment(env)
	return path if not path.is_empty() else fallback


static func blender() -> String:
	return tool_path(BLENDER_ENV, DEFAULT_BLENDER)


## Environment variable that marks a CI run when set and non-empty (owner decision 2026-12-05).
const CI_ENV: String = "CI"
## What a suite that needs Blender does: run its tests, skip them (dev machine without Blender), or fail
## them (CI without Blender).
enum BlenderPolicy { RUN, SKIP, FAIL }


## The one place the Blender-missing policy is decided (owner decision 2026-12-05). [param env] is called
## with a variable name and returns its value ("" when unset); [param exists] is called with a path and
## returns whether the file is there. Blender's path is BLENDER_ENV, else DEFAULT_BLENDER. Returns
## {policy (BlenderPolicy), path, message}: RUN when Blender exists; otherwise FAIL when CI_ENV is
## non-empty and SKIP when it is empty, with a message naming the missing executable.
static func blender_decision(env: Callable, exists: Callable) -> Dictionary:
	var override: String = str(env.call(BLENDER_ENV))
	var path: String = override if not override.is_empty() else DEFAULT_BLENDER
	if bool(exists.call(path)):
		return {"policy": BlenderPolicy.RUN, "path": path, "message": ""}
	var ci: String = str(env.call(CI_ENV))
	if not ci.is_empty():
		return {"policy": BlenderPolicy.FAIL, "path": path, "message":
				"Blender not found at '%s' and %s is set: on CI a missing Blender fails these tests. Install Blender 5.3 there or set the %s environment variable to blender.exe" % [path, CI_ENV, BLENDER_ENV]}
	return {"policy": BlenderPolicy.SKIP, "path": path, "message":
			"WARNING: Blender not found at '%s'; the Blender tests are SKIPPED (%s is unset, so this is a dev machine; on CI they fail). Install Blender 5.3 there or set the %s environment variable to blender.exe" % [path, CI_ENV, BLENDER_ENV]}


## blender_decision() on the real environment and file system.
static func blender_status() -> Dictionary:
	return blender_decision(func(name: String) -> String: return OS.get_environment(name),
			func(path: String) -> bool: return FileAccess.file_exists(path))


## For a suite's before(do_skip := ...): true when the Blender tests skip, after printing the warning that
## names the missing executable (stdout and push_warning, so the console and the editor both show it).
static func skip_without_blender() -> bool:
	var status: Dictionary = blender_status()
	if status["policy"] != BlenderPolicy.SKIP:
		return false
	print(status["message"])
	push_warning(status["message"])
	return true


static func git_bash() -> String:
	return tool_path(GIT_BASH_ENV, DEFAULT_GIT_BASH)


## The Godot a test runs as a child: this executable, or on Windows its "_console.exe" sibling when this one is the
## GUI build (a GUI exe's output may not reach the pipes, and a child --import would then print nothing to parse).
## "" when this is a Windows GUI build without a console sibling (core-rebuild story 041).
static func console_godot() -> String:
	var exe: String = OS.get_executable_path()
	if OS.get_name() != "Windows" or exe.ends_with("_console.exe"):
		return exe
	var sibling: String = exe.get_basename() + "_console.exe"
	return sibling if FileAccess.file_exists(sibling) else ""


## Runs [param path] with [param args] through pipes (OS.execute_with_pipe, non-blocking), reading stdout
## and stderr until the process has exited and the pipes have been quiet for DRAIN_QUIET_MS, or killing it
## after [param timeout_ms]. Sets PYTHONUNBUFFERED, PYTHONIOENCODING and the tools-dir variable for the child. Returns {code (-1 when it did not start or
## was killed), lines (stdout then stderr, CR stripped), timed_out, error}.
static func run(path: String, args: PackedStringArray, timeout_ms: int) -> Dictionary:
	var result: Dictionary = {"code": -1, "lines": PackedStringArray(), "timed_out": false, "error": ""}
	if not FileAccess.file_exists(path):
		result["error"] = "%s does not exist" % path
		return result
	OS.set_environment("PYTHONUNBUFFERED", "1")
	OS.set_environment("PYTHONIOENCODING", "utf-8")
	OS.set_environment(TOOLS_DIR_ENV, ProjectSettings.globalize_path("res://tools/blender"))
	var info: Dictionary = OS.execute_with_pipe(path, args, false)
	if info.is_empty() or not info.has("pid"):
		result["error"] = "%s could not be started" % path
		return result
	var pid: int = info["pid"]
	var io: FileAccess = info["stdio"]
	var err: FileAccess = info["stderr"]
	var out: PackedByteArray = PackedByteArray()
	var errs: PackedByteArray = PackedByteArray()
	var deadline: int = Time.get_ticks_msec() + timeout_ms
	var quiet_since: int = Time.get_ticks_msec()
	while true:
		var running: bool = OS.is_process_running(pid)
		var chunk: PackedByteArray = io.get_buffer(READ_CHUNK)
		var echunk: PackedByteArray = err.get_buffer(READ_CHUNK)
		out.append_array(chunk)
		errs.append_array(echunk)
		if running or not chunk.is_empty() or not echunk.is_empty():
			quiet_since = Time.get_ticks_msec()
		elif not running and Time.get_ticks_msec() - quiet_since >= DRAIN_QUIET_MS:
			break
		if Time.get_ticks_msec() > deadline:
			OS.kill(pid)
			result["timed_out"] = true
			result["error"] = "%s timed out after %d ms and was killed" % [path, timeout_ms]
			break
		if chunk.is_empty() and echunk.is_empty():
			OS.delay_msec(POLL_MS)
	io.close()
	err.close()
	if not result["timed_out"]:
		result["code"] = OS.get_process_exit_code(pid)
	var text: String = (out.get_string_from_utf8() + "\n" + errs.get_string_from_utf8()).replace("\r", "")
	result["lines"] = text.split("\n", false)
	return result


## Removes [param path] (a scratch folder this suite made) with everything under it.
static func remove_tree(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		return
	for sub: String in DirAccess.get_directories_at(path):
		remove_tree(path.path_join(sub))
	for f: String in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(f))
	DirAccess.remove_absolute(path)


## A .glb with its glTF "generator" string blanked: [JSON chunk text, BIN chunk bytes], or [] when the bytes
## are not a two-chunk GLB. Lets the byte test ignore only the exporter version line.
static func normalised_glb(bytes: PackedByteArray) -> Array:
	if bytes.size() < GLB_HEADER_BYTES + GLB_CHUNK_HEADER_BYTES:
		return []
	var json_len: int = bytes.decode_u32(GLB_HEADER_BYTES)
	var json_start: int = GLB_HEADER_BYTES + GLB_CHUNK_HEADER_BYTES
	var bin_start: int = json_start + json_len + GLB_CHUNK_HEADER_BYTES
	if bin_start > bytes.size():
		return []
	var text: String = bytes.slice(json_start, json_start + json_len).get_string_from_utf8().strip_edges()
	var generator: RegEx = RegEx.create_from_string("\"generator\":\"[^\"]*\"")
	return [generator.sub(text, "\"generator\":\"*\"", true), bytes.slice(bin_start)]


## The manifest text with its "blender" version value blanked and CR removed.
static func normalised_manifest(text: String) -> String:
	var version: RegEx = RegEx.create_from_string("\"blender\": \"[^\"]*\"")
	return version.sub(text.replace("\r", ""), "\"blender\": \"*\"", true)
