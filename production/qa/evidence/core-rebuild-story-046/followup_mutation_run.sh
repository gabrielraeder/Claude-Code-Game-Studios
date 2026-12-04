#!/usr/bin/env bash
# Story 046 follow-up (owner decision 2026-12-04: HELD contact eligibility capped at contact_extrapolation_max). Parse
# of the two changed scripts, the remote_kart_view suite on the edit, then mutants of src/networking/remote_kart_view.gd
# with remote_kart_view_test.gd run alone with gdUnit --continue. Each mutant names its intended killer; the line says
# whether that test is among the failures. The source is restored from a copy after each mutant and checked against
# the pre-mutation copy at the end. Results in followup_mutation.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-046
SRC=src/networking/remote_kart_view.gd
TEST=res://tests/unit/networking/remote_kart_view_test.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
BAK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/remote_kart_view.gd.followup.bak"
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
for f in res://$SRC "$TEST"; do
  "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "$f" >> "$E/followup_parse.txt" 2>&1
  echo "parse $f $?" >> "$E/followup_mutation.txt"
done
"$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TEST" --continue --ignoreHeadlessMode > "$E/followup_suite_unmutated.txt" 2>&1
echo "unmutated exit $? failed: $(fails_of "$E/followup_suite_unmutated.txt")" >> "$E/followup_mutation.txt"
sed 's/\x1b\[[0-9;]*m//g' "$E/followup_suite_unmutated.txt" | grep -E 'Overall Summary|test cases' | tail -1 >> "$E/followup_mutation.txt"
run() { # name, target test, old, new
  if ! mutate "$3" "$4"; then echo "$1 MUTATION NOT APPLIED" >> "$E/followup_mutation.txt"; cp "$BAK" "$SRC"; return; fi
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TEST" --continue --ignoreHeadlessMode > "$E/followup_mutation_$1.txt" 2>&1
  code=$?
  fails=$(fails_of "$E/followup_mutation_$1.txt")
  if echo " $fails " | grep -q " $2 "; then hit=KILLED_BY_TARGET; else hit=TARGET_DID_NOT_FAIL; fi
  echo "$1 exit $code $hit target=$2 failed: $fails" >> "$E/followup_mutation.txt"
  cp "$BAK" "$SRC"
}
run held_cap_strict_less test_held_before_oldest_is_eligible_at_exactly_the_cap_and_not_2_pow_minus_10_past_it 'and held_for <= _contact_extrapolation_max' 'and held_for < _contact_extrapolation_max'
run held_uncapped test_held_for_a_teleport_is_eligible_at_exactly_the_cap_and_not_2_pow_minus_10_past_it ' and held_for <= _contact_extrapolation_max' ''
run held_before_oldest_signed test_held_before_oldest_is_eligible_at_exactly_the_cap_and_not_2_pow_minus_10_past_it 'held_for = ta - t' 'held_for = t - ta'
run teleport_hold_not_aged test_held_for_a_teleport_is_eligible_at_exactly_the_cap_and_not_2_pow_minus_10_past_it '\t\t\theld_for = t - ta\n' ''
run held_for_not_reset_per_sample test_contact_eligibility_returns_when_the_hold_ends_and_clear_resets_the_hold_age '\theld_for = 0.0\n\tteleported = false\n\tif consumer' '\tteleported = false\n\tif consumer'
run clear_keeps_hold_age test_contact_eligibility_returns_when_the_hold_ends_and_clear_resets_the_hold_age '\theld_for = 0.0\n\tteleported = false\n\tlast_push_teleported' '\tteleported = false\n\tlast_push_teleported'
rmdir "$LOCK"
if cmp -s "$SRC" "$BAK"; then echo "restored: identical to the pre-mutation copy" >> "$E/followup_mutation.txt"; else echo "restored: NOT IDENTICAL" >> "$E/followup_mutation.txt"; fi
echo finished >> "$E/followup_mutation.txt"
