#!/usr/bin/env bash
# Story 043 mutation sanity: each mutant edits src/networking/snapshot_codec.gd, runs tests/unit/networking, then the
# file is restored from HEAD. A mutant is "killed" when the suite exits non-zero. Results in mutation.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-043
F=src/networking/snapshot_codec.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
echo "head $(git rev-parse --short HEAD)" > "$E/mutation.txt"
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
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/networking --ignoreHeadlessMode > "$E/mutation_$name.txt" 2>&1
  local rc=$?
  echo "mutant $name exit $rc $([ $rc -ne 0 ] && echo killed || echo SURVIVED)" >> "$E/mutation.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/mutation_$name.txt" | grep -E 'FAILED [0-9]|Overall Summary' | sed 's/.*snapshot_codec_test.gd > /  /' >> "$E/mutation.txt"
  git checkout -- "$F"
}
mutate '\tbits = (bits + HALF_ROUND_BIAS + ((bits >> HALF_DROPPED_BITS) & 1)) & U32_MASK\n' '\tbits = bits & U32_MASK\n' && run truncate_half
mutate '\tq = q.normalized()\n\tif q.w < 0.0:\n\t\tq = -q\n' '\tq = q.normalized()\n' && run no_decode_w_flip
mutate '\t\tflags |= FLAG_POSITION_CLAMPED\n' '\t\tpass\n' && run no_clamp_flag
mutate '\tif buf.decode_u8(0) != (VERSION & U8_MAX):\n\t\treturn -1\n' '' && run no_version_check
mutate '\tif not (velocity.is_finite() and is_finite(speed) and is_finite(distance)):\n\t\treturn false\n' '' && run no_finite_check
git checkout -- "$F"
echo "restored diff lines $(git diff -- "$F" | wc -l)" >> "$E/mutation.txt"
rmdir "$LOCK"
echo finished >> "$E/mutation.txt"
