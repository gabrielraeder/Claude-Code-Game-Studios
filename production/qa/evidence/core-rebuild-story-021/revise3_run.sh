#!/usr/bin/env bash
# Story 021 revise 2: re-run of mutants R1, R3, R4 after the F1/F2 test fixtures were strengthened, then parse, full unit, core_greps.
# one at a time: built, run against the kart suites with gdUnit --continue, the log grepped for "<killer> FAILED", restored
# with git checkout. Then clean-diff check, rebuild, --check, and the final gates in the brief's order (parse, build, --check,
# core_greps, native_exit_safety, full tests/unit, regression on port 24690; item_net re-run alone on failure, TD-014).
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-021
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
F=native/src/kart/kart_body.cpp
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/revise3_mutation_codes.txt"
: > "$E/revise3_mutation_applied.txt"
while IFS='|' read -r name killer expr; do
  perl -0pi -e "$expr" "$F"
  git diff -U1 "$F" >> "$E/revise3_mutation_applied.txt"
  echo "${name}_diff_lines $(git diff -- "$F" | grep -c '^[-+][^-+]')" >> "$E/revise3_mutation_codes.txt"
  bash tools/build_native.sh > "$E/revise3_mutation_${name}_build.txt" 2>&1; echo "${name}_build $?" >> "$E/revise3_mutation_codes.txt"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/kart --ignoreHeadlessMode --continue > "$E/revise3_mutation_${name}_unit.txt" 2>&1 < /dev/null; echo "${name}_unit $?" >> "$E/revise3_mutation_codes.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise3_mutation_${name}_unit.txt" | grep -E ' FAILED' | sed "s/^/${name} /" >> "$E/revise3_mutation_codes.txt"
  if sed 's/\x1b\[[0-9;]*m//g' "$E/revise3_mutation_${name}_unit.txt" | grep -q "${killer} FAILED"; then echo "${name} KILLED_BY_INTENDED ${killer}" >> "$E/revise3_mutation_codes.txt"; else echo "${name} NOT_KILLED_BY_INTENDED ${killer}" >> "$E/revise3_mutation_codes.txt"; fi
  git checkout -- "$F"; echo "${name}_restore $?" >> "$E/revise3_mutation_codes.txt"
done < "$E/revise3_mutants.pl.txt"
echo "diff_after_restore_lines $(git diff -- native/ | wc -l)" >> "$E/revise3_mutation_codes.txt"
bash tools/build_native.sh > "$E/revise3_mutation_rebuild.txt" 2>&1; echo "rebuild $?" >> "$E/revise3_mutation_codes.txt"
bash tools/build_native.sh --check > "$E/revise3_mutation_recheck.txt" 2>&1; echo "recheck $?" >> "$E/revise3_mutation_codes.txt"
echo finished >> "$E/revise3_mutation_codes.txt"
: > "$E/revise3_codes.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://tests/unit/kart/kart_body_platform_test.gd > "$E/revise3_parse.txt" 2>&1; echo "parse $?" >> "$E/revise3_codes.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit --ignoreHeadlessMode > "$E/revise3_unit.txt" 2>&1; echo "unit $?" >> "$E/revise3_codes.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/revise3_unit.txt" | grep -iE 'Overall Summary| FAILED |golden.* (PASSED|FAILED)' >> "$E/revise3_codes.txt"
bash tools/core_greps.sh > "$E/revise3_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/revise3_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/revise3_codes.txt"
