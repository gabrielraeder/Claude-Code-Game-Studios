#!/usr/bin/env bash
# Story 029: re-run of the gates the grep-rule fix touches (core_greps, native_negative, with native_check), under the
# shared lock. The source, the unit suite and the other regression checks are unchanged since final_run.sh.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-029
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/fix_codes.txt"
echo "head $(git rev-parse --short HEAD) tools_diff_lines $(git diff HEAD -- tools/core_greps.sh tools/native_negative_checks.sh | wc -l)" >> "$E/fix_codes.txt"
bash tools/core_greps.sh > "$E/fix_core_greps.txt" 2>&1; echo "core_greps $?" >> "$E/fix_codes.txt"
PORT=24690 CHECKS="native_check core_greps native_negative" bash tools/regression.sh "$E/fix_regression" > "$E/fix_regression.txt" 2>&1; echo "regression $?" >> "$E/fix_codes.txt"
grep -E '^(PASS|FAIL)' "$E/fix_regression.txt" >> "$E/fix_codes.txt"
grep -E 'greps_course' "$E/fix_regression/native_negative.txt" >> "$E/fix_codes.txt"
rmdir "$LOCK"
echo finished >> "$E/fix_codes.txt"
