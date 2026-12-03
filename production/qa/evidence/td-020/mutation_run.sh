#!/usr/bin/env bash
# TD-020 mutation sanity: skip RaceSim's set_wall_attrs call in a scratch build, run the race suites (gdUnit --continue),
# restore race_sim.cpp with git checkout, confirm a clean diff, rebuild and --check. Under the shared lock throughout.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/td-020
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/mutation_codes.txt"
sed -i 's|^\t\t\tsim->bodies\[(size_t)s\]->set_wall_attrs(walls);|\t\t\t// MUTATION: set_wall_attrs skipped|' native/src/race/race_sim.cpp
git diff -U1 native/src/race/race_sim.cpp > "$E/mutation_applied.txt"; echo "mutation_lines $(grep -c '^-.*set_wall_attrs(walls)' "$E/mutation_applied.txt")" >> "$E/mutation_codes.txt"
bash tools/build_native.sh > "$E/mutation_build.txt" 2>&1; echo "mutation_build $?" >> "$E/mutation_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/race --ignoreHeadlessMode --continue > "$E/mutation_unit.txt" 2>&1; echo "mutation_unit $?" >> "$E/mutation_codes.txt"
git checkout -- native/src/race/race_sim.cpp; echo "restore $?" >> "$E/mutation_codes.txt"
echo "diff_after_restore_lines $(git diff -- native/ | wc -l)" >> "$E/mutation_codes.txt"
bash tools/build_native.sh > "$E/mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/mutation_codes.txt"
bash tools/build_native.sh --check > "$E/mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/mutation_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/mutation_codes.txt"
