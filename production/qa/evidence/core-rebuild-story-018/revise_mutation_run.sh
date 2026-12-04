#!/usr/bin/env bash
# Story 018 revise mutations (review batch 2026-12-04): each is applied by revise_mutate.py, built, and the story suite run
# with gdUnit --continue; the source is restored with git checkout after each, then rebuilt and checked.
# Results in revise_mutation_codes.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-018
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/drive/drive_state.cpp
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise_mutation_codes.txt"
echo "head $(git rev-parse --short HEAD) drive_diff_lines_before $(git diff -- "$F" | wc -l)" >> "$E/revise_mutation_codes.txt"
for m in boost_zeroed_only_when_drifting start_level_reads_3 hit_checks_immunity every_index_reads_profile_2 pending_events_dropped; do
  if ! python "$E/revise_mutate.py" "$m" >> "$E/revise_mutation_codes.txt" 2>&1; then echo "$m APPLY_FAILED" >> "$E/revise_mutation_codes.txt"; git checkout -- "$F"; continue; fi
  bash tools/build_native.sh > "$E/revise_mutation_${m}_build.txt" 2>&1; echo "$m build $?" >> "$E/revise_mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/drive/drive_hits_start_test.gd --continue --ignoreHeadlessMode > "$E/revise_mutation_${m}_unit.txt" 2>&1; echo "$m unit $?" >> "$E/revise_mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_${m}_unit.txt" | grep -E ' FAILED |Overall Summary' | sed "s/^/$m /" >> "$E/revise_mutation_codes.txt"
  git checkout -- "$F"
done
echo "restored_diff_lines $(git diff -- "$F" | wc -l)" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh > "$E/revise_mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/revise_mutation_codes.txt"
bash tools/build_native.sh --check > "$E/revise_mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/revise_mutation_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_mutation_codes.txt"
