# Story 039 mutation pass (gates run: M14 match fixed to the file's backslash-r, M18 follows the vehicle inputs, M19-M24 new). Lock first, apply one mutant (an exact, unique replacement), run the story suites,
# record which tests fail, restore the file byte for byte, release the lock. Usage: python mutate.py <out>
import os, re, subprocess, sys, time
R = "C:/writechoice/Claude-Code-Game-Studios"
L = "C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G = "C:/Godot/Godot_v4.8-beta3_win64_console.exe"
B = "src/pipeline/track_checks_bake.gd"; K = "src/pipeline/track_baker.gd"; P = "src/pipeline/track_post_import.gd"; C = "src/pipeline/track_checks.gd"; PK = "src/pipeline/track_package.gd"
M = [
 ("M01 I9 front half-space sign", B, "front = front or d.dot(nrm) > 0.0", "front = front or d.dot(nrm) < 0.0"),
 ("M02 I9 flat-wall WARN off", B, "if not (absf(nrm.y) <= limits.wall_flat_normal_y):", "if not (absf(nrm.y) <= 1.0):"),
 ("M03 I10 count_min off by one", B, "if count < lo:", "if count < lo - 1:"),
 ("M04 I10 grid slots not checked", B, "_contiguous(r, \"%s %s\" % [TYPE_GRID, KEY_SLOT]", "pass # (r, \"%s %s\" % [TYPE_GRID, KEY_SLOT]"),
 ("M05 I11 face-index check inverted", B, "if physics[_BootCheck.FACE_INDEX_SETTING] != expected:", "if physics[_BootCheck.FACE_INDEX_SETTING] == expected:"),
 ("M06 I12 fail boundary >=", B, "if total > limits.collision_tris_fail:", "if total >= limits.collision_tris_fail:"),
 ("M07 I13 duplicate ids not checked", B, "\tfor dup: String in _duplicates(_ints(root, _Checks.TYPE_MOVER, KEY_MOVER_ID)):\n\t\tr[_Checks.FAIL].append(\"%s %s is used by more than one mover\" % [KEY_MOVER_ID, dup])\n\tr[_Checks.PASS] = \"%d movers", "\tr[_Checks.PASS] = \"%d movers"),
 ("M08 I13 Blender axes not converted", B, "return Vector3(b.x, b.z, -b.y)", "return Vector3(b.x, b.y, b.z)"),
 ("M09 I13 rotation gap ignored", B, "if not (angle <= limits.mover_key_rot_tol_deg):", "if false:"),
 ("M10 I14 CollisionShape3D allowed", B, "[\"CollisionShape3D\", \"CollisionObject3D\", \"NavigationRegion3D\"]", "[\"CollisionObject3D\", \"NavigationRegion3D\"]"),
 ("M11 I15 builder verdicts not counted", B, "if r.has(v) and v != _Checks.PASS:", "if false:"),
 ("M12 I16 step limit loosened", B, "if rise > step:", "if rise > step + 0.5:"),
 ("M13 I16 max_step_up takes the largest", B, "stats.probe_lift < out", "stats.probe_lift > out"),
 ("M14 bake_key keeps carriage returns", K, ".replace(\"\\r\", \"\").to_utf8_buffer()", ".to_utf8_buffer()"),
 ("M15 nodes visited in tree order", C, "\tout.sort_custom(func(a: Node, b: Node) -> bool: return String(root.get_path_to(a)) < String(root.get_path_to(b)))\n", ""),
 ("M16 stale package not deleted", P, "\tremove_package(package_path)\n\tvar report", "\tvar report"),
 ("M17 sub-resource ids not set", K, "data.resource_scene_unique_id = \"collision\"", "pass"),
 ("M18 bake_key skips a text input", K, "\tfor name: String in KEY_TEXTS + vehicle_key_names(texts):\n\t\t_frame(", "\tfor name: String in KEY_TEXTS.slice(1) + vehicle_key_names(texts):\n\t\t_frame("),
 ("M19 visual scene not referenced", K, "\tpkg.visual_scene = _Package.visual_reference(pkg.source_glb)\n", ""),
 ("M20 visual reference goes through the cache", PK, "ref.set_path_cache(glb_path)", "ref.take_over_path(glb_path)"),
 ("M21 bake_key skips the vehicle files", K, "for name: String in KEY_TEXTS + vehicle_key_names(texts):", "for name: String in KEY_TEXTS:"),
 ("M22 vehicle names not sorted", K, "\tout.sort()\n\treturn out\n\n\nstatic func _frame", "\treturn out\n\n\nstatic func _frame"),
 ("M23 no vehicle bake_key input accepted", K, "\tif vehicles.is_empty():\n", "\tif false:\n"),
 ("M24 key_texts drops the vehicle prefix", P, "out[_Baker.KEY_VEHICLE_PREFIX + f] =", "out[f] ="),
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
