# Story 039 revise mutation pass: one or more mutants per new test (N01-N14). Lock first, apply one mutant (an exact, unique replacement), run the story suites,
# record which tests fail, restore the file byte for byte, release the lock. Usage: python mutate.py <out>
import os, re, subprocess, sys, time
R = "C:/writechoice/Claude-Code-Game-Studios"
L = "C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G = "C:/Godot/Godot_v4.8-beta3_win64_console.exe"
B = "src/pipeline/track_checks_bake.gd"; K = "src/pipeline/track_baker.gd"; P = "src/pipeline/track_post_import.gd"; C = "src/pipeline/track_checks.gd"; PK = "src/pipeline/track_package.gd"
M = [
 ("N01 visual reference goes through the cache", PK, "ref.set_path_cache(glb_path)", "ref.take_over_path(glb_path)"),
 ("N02 ground nodes concatenated in tree order", K, "\tfor n: Node in _Checks.nodes_of(root):\n\t\tvar mi: MeshInstance3D = n as MeshInstance3D\n\t\tvar layer: Variant = _Checks.extras_of(n).get(_Checks.KEY_LAYER)\n\t\tif mi == null or mi.mesh == null or (layer != _Checks.LAYER_GROUND", "\tfor n: Node in root.find_children(\"*\", \"\", true, false):\n\t\tvar mi: MeshInstance3D = n as MeshInstance3D\n\t\tvar layer: Variant = _Checks.extras_of(n).get(_Checks.KEY_LAYER)\n\t\tif mi == null or mi.mesh == null or (layer != _Checks.LAYER_GROUND"),
 ("N03 wall attributes in first-seen order", K, "\tattr_ids.sort()\n", ""),
 ("N04 mover sub-resource ids not set", K, "\t\tdata.movers[i].resource_scene_unique_id = \"mover_%d\" % i\n", "\t\tpass\n"),
 ("N05 I15 cap removed", B, "if v == _Checks.PASS or int(shown.get(v, 0)) < _Checks.MAX_LINES:", "if true:"),
 ("N06 I15 counts only printed lines", B, "if v != _Checks.PASS and r.has(v):", "if v != _Checks.PASS and r.has(v) and int(shown.get(v, 0)) < _Checks.MAX_LINES:"),
 ("N07 I15 overflow line dropped", B, "\t\tif hidden.has(v):\n", "\t\tif false:\n"),
 ("N08 I16 boundary >=", B, "if rise > step:", "if rise >= step:"),
 ("N09 I16 boundary loosened by 1 mm", B, "if rise > step:", "if rise > step + 0.001:"),
 ("N10 wall faces baked as ground too", K, "\t\t\t\tby_attr[attr].append_array(tri)\n", "\t\t\t\tby_attr[attr].append_array(tri)\n\t\t\t\tground.append_array(tri)\n\t\t\t\tfor _w: int in tri.size() / 3:\n\t\t\t\t\tsurface_of.append(0)\n"),
 ("N11 I9 nearest-behind WARN off", B, "elif not nearest_front:", "elif false:"),
 ("N12 failed save not recounted", P, "counts[_Checks.FAIL] = int(counts.get(_Checks.FAIL, 0)) + 1", "counts[_Checks.FAIL] = int(counts.get(_Checks.FAIL, 0))"),
 ("N13 missing key input line reworded", K, "return \"bake_key input %s did not load\" % name\n\tvar vehicles", "return \"bake_key input %s is missing\" % name\n\tvar vehicles"),
 ("N14 RESULT ignores NOT_ASSESSED", C, "var refused: bool = int(counts.get(FAIL, 0)) > 0 or int(counts.get(NOT_ASSESSED, 0)) > 0", "var refused: bool = int(counts.get(FAIL, 0)) > 0"),
]
out = open(sys.argv[1], "w", encoding="utf-8")
def run():
    cmd = [G, "--headless", "--path", R, "-s", "-d", "--remote-debug", "tcp://127.0.0.1:24690", "res://addons/gdUnit4/bin/GdUnitCmdTool.gd",
           "-a", "res://tests/unit/pipeline/import_checks_i9_i16_test.gd", "-a", "res://tests/unit/pipeline/track_bake_test.gd",
           "-a", "res://tests/unit/pipeline/import_checks_i1_i8_test.gd", "--ignoreHeadlessMode", "--continue"]
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900)
    text = re.sub(r"\x1b\[[0-9;]*m", "", p.stdout + p.stderr)
    return sorted(set(re.findall(r"> (test_\w+) FAILED", text))), ("SCRIPT ERROR" in text or "Parse Error" in text)
for name, rel, old, new in M:
    path = os.path.join(R, rel)
    while True:
        try: os.mkdir(L); break
        except FileExistsError: time.sleep(5)
    try:
        raw = open(path, "rb").read()
        s = raw.decode("utf-8")
        if s.count(old) != 1:
            out.write(f"{name}: NOT APPLIED ({s.count(old)} matches)\n"); out.flush(); continue
        open(path, "wb").write(s.replace(old, new).encode("utf-8"))
        try:
            failed, err = run()
        finally:
            open(path, "wb").write(raw)
        verdict = "KILLED" if failed else "SURVIVED"
        out.write(f"{name} [{rel}]: {verdict} by {', '.join(failed) if failed else '-'}{' (script error seen)' if err else ''}\n"); out.flush()
    finally:
        os.rmdir(L)
out.close()
