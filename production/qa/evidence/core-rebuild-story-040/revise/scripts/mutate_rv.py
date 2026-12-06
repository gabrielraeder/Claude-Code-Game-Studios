# Story 040 revise mutation pass: each mutant is applied to the repo file, track_loader_test runs, the file is
# restored. The caller holds the Godot lock for the whole pass.
import subprocess, sys, re, os
D = sys.argv[1]
R = "C:/writechoice/Claude-Code-Game-Studios"
G = "C:/Godot/Godot_v4.8-beta3_win64_console.exe"
TL = "src/pipeline/track_loader.gd"
SH = "tools/track_build.sh"
M = [
 ("M1_no_mirror", TL, "pkg.collision.mirrored() if mirrored else pkg.collision", "pkg.collision"),
 ("M2_no_sha_check", TL, "if sha != pkg.source_sha256:", "if false:"),
 ("M3_no_scene_check", TL, "var scene_problem: String = imported_scene_problem(glb)", "var scene_problem: String = \"\""),
 ("M4_no_schema_check", TL, "if pkg.schema != expected:", "if false:"),
 ("M5_unanchored_result", SH, "/^TRACK_IMPORT RESULT / { if (cur == f) print }", "/TRACK_IMPORT RESULT / { if (cur == f) print }"),
 ("M6_no_attribution", SH, "{ if (cur == f) print }", "{ print }"),
 ("M7_no_package_check", SH, "[ -f \"$PKG\" ] || fail", "true || fail"),
 ("M8_mirror_mutates_cache", TL, "var course: _CourseData = pkg.course.mirrored() if mirrored else pkg.course", "var course: _CourseData = pkg.course\n\tif mirrored:\n\t\tpkg.course.lap_length += 1.0"),
 ("M9_LP2_no_cache_bypass_reload", TL, "pkg = ResourceLoader.load(out.package_path, \"\", ResourceLoader.CACHE_MODE_IGNORE) as _Package", "pass"),
 ("M10_LP10_import_rc_ignored", SH, "[ \"$rc\" -eq 0 ] || fail \"--import exited", "true || fail \"--import exited"),
 ("M11_G2_export_last_line_of_whole_log", SH, "| grep -E '^(EXPORT_TRACK|EXPORTED) ' | tail -n 1)", "| tail -n 1)"),
 ("M12_LP9_cache_name_pinned", SH, ".godot/editor/filesystem_cache*; do", ".godot/editor/filesystem_cache10; do"),
 ("M13_LP4_no_collision_format_check", TL, "if pkg.collision_format_version != _CollisionData.FORMAT_VERSION:", "if false:"),
 ("M14_LP8_no_visual_check", TL, "if pkg.visual_scene == null:", "if false:"),
 ("M15_LP7_no_track_id_check", TL, "if not id_problem.is_empty():", "if false:"),
]
out = []
for name, f, a, b in M:
    p = os.path.join(R, f)
    orig = open(p, "rb").read()
    s = orig.decode()
    assert s.count(a) == 1, name
    open(p, "wb").write(s.replace(a, b, 1).encode())
    try:
        r = subprocess.run([G, "--headless", "--path", R, "-s", "-d", "--remote-debug", "tcp://127.0.0.1:24690", "res://addons/gdUnit4/bin/GdUnitCmdTool.gd", "-a", "res://tests/integration/pipeline/track_loader_test.gd", "--ignoreHeadlessMode", "--continue"], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900, cwd=R)
        txt = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    finally:
        open(p, "wb").write(orig)
    open(os.path.join(D, name + ".txt"), "w", encoding="utf-8").write("mutant %s: %s\n  - %s\n  + %s\n\n%s" % (name, f, a, b, txt))
    failed = sorted(set(re.findall(r"> (test_\w+)\s+FAILED", txt)))
    out.append("%s rc=%d %s killers=%s" % (name, r.returncode, "KILLED" if failed or r.returncode != 0 else "SURVIVED", ",".join(failed)))
open(os.path.join(D, "summary.txt"), "w").write("\n".join(out) + "\n")
print("\n".join(out))
