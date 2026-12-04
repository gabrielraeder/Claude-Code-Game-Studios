#!/usr/bin/env bash
# Story 045 follow-up (owner decision 2026-12-04, statistical AC 1): the clock_sync suite on the edited test, then
# mutants of src/networking/clock_sync.gd with clock_sync_test.gd run alone with gdUnit --continue. Each mutant is a
# weaker min-RTT filter; the line says whether the new quantile test is among the failures. The source is restored
# from a copy after each mutant and the diff is checked clean at the end. Results in followup_mutation.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-045
SRC=src/networking/clock_sync.gd
TEST=res://tests/unit/networking/clock_sync_test.gd
TARGET=test_converges_seed_sweep_at_least_57_of_60_reach_5ms_by_8s_and_45_of_60_stay_under_to_30s
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/clock_sync.gd.followup.bak"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
cp "$SRC" "$BAK"
mutate() { # old, new (exact, unique; \t and \n escapes)
  python - "$SRC" "$1" "$2" <<'PY'
import sys
p, old, new = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3].encode().decode('unicode_escape')
s = open(p, encoding='utf-8').read()
assert s.count(old) == 1, old
open(p, 'w', encoding='utf-8', newline='').write(s.replace(old, new))
PY
}
fails_of() { sed 's/\x1b\[[0-9;]*m//g' "$1" | grep -E '> test_.* FAILED' | sed 's/.*> \(test_[a-z0-9_]*\) FAILED.*/\1/' | tr '\n' ' '; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
: > "$E/followup_mutation.txt"
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "$TEST" > "$E/followup_parse_test.txt" 2>&1
echo "parse clock_sync_test.gd $?" >> "$E/followup_mutation.txt"
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TEST" --continue --ignoreHeadlessMode > "$E/followup_suite_unmutated.txt" 2>&1
echo "unmutated exit $? failed: $(fails_of "$E/followup_suite_unmutated.txt")" >> "$E/followup_mutation.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/followup_suite_unmutated.txt" | grep 'clock_sync measured sweep' >> "$E/followup_mutation.txt"
run() { # name, old, new
  if ! mutate "$2" "$3"; then echo "$1 MUTATION NOT APPLIED" >> "$E/followup_mutation.txt"; cp "$BAK" "$SRC"; return; fi
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TEST" --continue --ignoreHeadlessMode > "$E/followup_mutation_$1.txt" 2>&1
  code=$?
  fails=$(fails_of "$E/followup_mutation_$1.txt")
  if echo " $fails " | grep -q " $TARGET "; then hit=KILLED_BY_QUANTILE_TEST; else hit=QUANTILE_TEST_DID_NOT_FAIL; fi
  echo "$1 exit $code $hit failed: $fails" >> "$E/followup_mutation.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/followup_mutation_$1.txt" | grep 'clock_sync measured sweep +/-15' | sed "s/^/  $1: /" >> "$E/followup_mutation.txt"
  cp "$BAK" "$SRC"
}
run average_not_min_rtt '\treturn best_offset\n' '\tvar total: float = 0.0\n\tfor k: int in _held:\n\t\ttotal += _offset[(_next - _held + k + _window) % _window]\n\treturn total / _held\n'
run newest_not_min_rtt '\treturn best_offset\n' '\treturn _offset[(_next - 1 + _window) % _window]\n'
run max_rtt_not_min_rtt 'if _rtt[i] <= best_rtt:' 'if _rtt[i] >= best_rtt:'
rmdir "$LOCK"
if git diff --quiet -- "$SRC"; then echo "restored: clean diff (git diff -- $SRC empty)" >> "$E/followup_mutation.txt"; else echo "restored: DIFF NOT CLEAN" >> "$E/followup_mutation.txt"; fi
echo finished >> "$E/followup_mutation.txt"
