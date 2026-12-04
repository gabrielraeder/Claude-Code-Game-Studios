#!/usr/bin/env bash
# Story 044 review-revision mutation sanity: each mutant edits one story source file, runs tests/unit/networking, then the file is
# restored from HEAD. A mutant is "killed" when the suite exits non-zero. Results in revise_mutation.txt.
cd "$(dirname "$0")/../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-044
EC=src/networking/net_event_codec.gd
RC=src/networking/race_config.gd
LOCK="C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock"
G="C:/Godot/Godot_v4.8-beta3_win64_console.exe"
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
echo "head $(git rev-parse --short HEAD)" > "$E/revise_mutation.txt"
mutate() {
  python - "$1" "$2" "$3" <<'PY'
import sys
p, old, new = sys.argv[1], sys.argv[2].encode().decode('unicode_escape'), sys.argv[3].encode().decode('unicode_escape')
s = open(p, encoding='utf-8').read()
assert s.count(old) == 1, ("pattern count", s.count(old))
open(p, 'w', encoding='utf-8', newline='\n').write(s.replace(old, new))
PY
}
run() {
  local name="$1" file="$2"
  "$G" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/unit/networking --ignoreHeadlessMode > "$E/revise_mutation_$name.txt" 2>&1
  local rc=$?
  echo "mutant $name exit $rc $([ $rc -ne 0 ] && echo killed || echo SURVIVED)" >> "$E/revise_mutation.txt"
  sed 's/\x1b\[[0-9;]*m//g' "$E/revise_mutation_$name.txt" | grep -E 'FAILED [0-9]|Overall Summary' | sed 's/.*networking\///' >> "$E/revise_mutation.txt"
  git checkout -- "$file"
}
# check_package: bake_key checked before source_sha256
mutate "$RC" '\tif pkg_source_sha256.is_empty() or pkg_source_sha256 != source_sha256:\n\t\treturn ReadyCode.SOURCE_MISMATCH\n\tif pkg_bake_key != bake_key:\n\t\treturn ReadyCode.BAKE_MISMATCH\n' '\tif pkg_bake_key != bake_key:\n\t\treturn ReadyCode.BAKE_MISMATCH\n\tif pkg_source_sha256.is_empty() or pkg_source_sha256 != source_sha256:\n\t\treturn ReadyCode.SOURCE_MISMATCH\n' && run bake_before_source "$RC"
# check_package: an empty source hash matches an empty config hash
mutate "$RC" 'if pkg_source_sha256.is_empty() or pkg_source_sha256 != source_sha256:' 'if pkg_source_sha256 != source_sha256:' && run empty_source_matches "$RC"
# owner_slot: BUMP returns the victim (to_slot) instead of from_slot
mutate "$EC" '\t\t\treturn bytes.decode_u8(OFF_BUMP_FROM_SLOT)\n' '\t\t\treturn bytes.decode_u8(OFF_BUMP_TO_SLOT)\n' && run bump_owner_victim "$EC"
# kind_of: != SIZE becomes < SIZE
mutate "$EC" '\tif size < 0 or bytes.size() != size:\n' '\tif size < 0 or bytes.size() < size:\n' && run size_less_than "$EC"
# slot range check dropped (any byte is a slot)
mutate "$EC" '\treturn v >= 0 and v < RaceLayout.MAX_SLOTS\n' '\treturn v >= 0 and v <= SnapshotCodec.U8_MAX\n' && run no_slot_range "$EC"
# two same-width (u32) offsets swapped: ITEM_HIT seq and tick
mutate "$EC" 'const OFF_ITEM_SEQ: int = 1\n' 'const OFF_ITEM_SEQ: int = 7\n' && mutate "$EC" 'const OFF_ITEM_TICK: int = 7\n' 'const OFF_ITEM_TICK: int = 1\n' && run swap_item_seq_tick "$EC"
# RaceConfig: decode accepts any version >= VERSION (!= becomes <)
mutate "$RC" 'bytes.decode_u8(0) != (SnapshotCodec.VERSION' 'bytes.decode_u8(0) < (SnapshotCodec.VERSION' && run version_less_than "$RC"
# RaceConfig: bot rows need not be host-owned
mutate "$RC" ' or (is_bot and owner_peer != HOST_PEER)' '' && run bot_any_owner "$RC"
# RaceConfig: mirror never written
mutate "$RC" '\tout.encode_u8(at + OFF_MIRROR, 1 if mirror else 0)\n' '\tout.encode_u8(at + OFF_MIRROR, 0)\n' && run mirror_dropped "$RC"
# RaceConfig: seed written as u32 (high bits lost)
mutate "$RC" '\tout.encode_s64(at + OFF_SEED, race_seed)\n' '\tout.encode_u32(at + OFF_SEED, race_seed & 0xFFFFFFFF)\n' && run seed_u32 "$RC"
git checkout -- "$EC" "$RC"
echo "restored diff lines $(git diff -- "$EC" "$RC" | wc -l)" >> "$E/revise_mutation.txt"
rmdir "$LOCK"
echo finished >> "$E/revise_mutation.txt"
