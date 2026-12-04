#!/usr/bin/env bash
# Story 043 review-revision mutants: each edits src/networking/snapshot_codec.gd, runs tests/unit/networking/snapshot_codec_test.gd (alone: story 044 shares the folder) with
# --continue (no fail-fast, every test reports), then the file is restored from HEAD. Results in revise_mutation.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-043
F=src/networking/snapshot_codec.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
echo "head $(git rev-parse --short HEAD) source_diff_lines_before $(git diff -- "$F" | wc -l)" > "$E/revise_mutation.txt"
mutate() {
  python - "$F" "$1" "$2" <<'PY'
import sys
p, old, new = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3].encode().decode('unicode_escape')
s = open(p, encoding='utf-8').read()
assert s.count(old) == 1, ("pattern count", s.count(old))
open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(old, new))
PY
}
run() {
  local name="$1"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/networking/snapshot_codec_test.gd -c --ignoreHeadlessMode > "$E/revise_mutation_$name.txt" 2>&1
  local rc=$?
  echo "mutant $name exit $rc $([ $rc -ne 0 ] && echo killed || echo SURVIVED)" >> "$E/revise_mutation.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_$name.txt" | grep -E 'FAILED [0-9]|Overall Summary' | sed 's/.*snapshot_codec_test.gd > /  /' >> "$E/revise_mutation.txt"
  git checkout -- "$F"
}
mutate ' + ((bits >> HALF_DROPPED_BITS) & 1)) & U32_MASK' ') & U32_MASK' && run drop_odd_lsb_term
mutate '_scratch.encode_float(0, clampf(v, -HALF_MAX, HALF_MAX))' '_scratch.encode_float(0, v)' && run no_half_clamp
mutate '\tif _component(q, dropped) < 0.0:\n\t\tq = -q\n' '' && run no_encoder_dropped_negate
mutate 'return roundi(clampf((p + POS_RANGE) * POS_SCALE, 0.0, float(POS_Q_MAX)))' 'return roundi((p + POS_RANGE) * POS_SCALE) & POS_Q_MAX' && run position_wrap_mask
mutate 'if count < 0 or count > U8_MAX or buf.size() < packet_size(count):' 'if buf.size() < packet_size(count):' && run no_header_count_check
git checkout -- "$F"
echo "restored diff lines $(git diff -- "$F" | wc -l)" >> "$E/revise_mutation.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_mutation.txt"
