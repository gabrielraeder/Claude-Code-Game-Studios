import subprocess, sys, re, os
D = sys.argv[1]
R = "C:/writechoice/Claude-Code-Game-Studios"
G = "C:/Godot/Godot_v4.8-beta3_win64_console.exe"
M = [
 ("M1_no_mirror", "src/pipeline/track_loader.gd", "pkg.collision.mirrored() if mirrored else pkg.collision", "pkg.collision"),
 ("M2_no_sha_check", "src/pipeline/track_loader.gd", "if sha != pkg.source_sha256:", "if false:"),
 ("M3_no_scene_check", "src/pipeline/track_loader.gd", "var scene_problem: String = imported_scene_problem(glb)", "var scene_problem: String = \"\""),
 ("M4_no_schema_check", "src/pipeline/track_loader.gd", "if pkg.schema != expected:", "if false:"),
 ("M5_unanchored_result", "tools/track_build.sh", "/^TRACK_IMPORT RESULT / { if (cur == f) print }", "/TRACK_IMPORT RESULT / { if (cur == f) print }"),
 ("M6_no_attribution", "tools/track_build.sh", "{ if (cur == f) print }", "{ print }"),
 ("M7_no_package_check", "tools/track_build.sh", "[ -f \"$PKG\" ] || fail", "true || fail"),
 ("M8_mirror_mutates_cache", "src/pipeline/track_loader.gd", "var course: _CourseData = pkg.course.mirrored() if mirrored else pkg.course", "var course: _CourseData = pkg.course\n\tif mirrored:\n\t\tpkg.course.lap_length += 1.0"),
]
out = []
for name, f, a, b in M:
    p = os.path.join(R, f)
    orig = open(p, "rb").read()
    s = orig.decode()
    assert s.count(a) >= 1, name
    open(p, "wb").write(s.replace(a, b, 1).encode())
    try:
        r = subprocess.run([G, "--headless", "--path", R, "-s", "-d", "--remote-debug", "tcp://127.0.0.1:24690", "res://addons/gdUnit4/bin/GdUnitCmdTool.gd", "-a", "res://tests/integration/pipeline/track_loader_test.gd", "--ignoreHeadlessMode"], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900, cwd=R)
        txt = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    finally:
        open(p, "wb").write(orig)
    open(os.path.join(D, name + ".txt"), "w", encoding="utf-8").write(txt)
    failed = sorted(set(re.findall(r"> (test_\w+)\s+FAILED", txt)))
    out.append("%s rc=%d %s killers=%s" % (name, r.returncode, "KILLED" if failed or r.returncode != 0 else "SURVIVED", ",".join(failed)))
open(os.path.join(D, "summary.txt"), "w").write("\n".join(out) + "\n")
print("\n".join(out))
