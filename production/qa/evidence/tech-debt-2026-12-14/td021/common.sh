#!/usr/bin/env bash
set -u
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
LOCK=$S/godot.lock; W=$S/td/td021
E=production/qa/evidence/tech-debt-2026-12-14/td021
EW=C:/writechoice/Claude-Code-Game-Studios/$E
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
mkdir -p "$E" "$W/full"
strip() { sed 's/\x1b\[[0-9;]*m//g' | tr -d '\r'; }
gdunit() { "$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$1" --continue --ignoreHeadlessMode; }
lock() { until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; echo "lock $(date +%T)"; }
unlock() { rmdir "$LOCK"; echo "unlock $(date +%T)"; }
retain() { # retain <name>: copy W/full/name.txt to E, trimmed above 1 MB
  if [ "$(wc -c < "$W/full/$1.txt")" -gt 1000000 ]; then local n; n=$(wc -l < "$W/full/$1.txt"); { head -n 400 "$W/full/$1.txt"; echo "... [$((n-800)) lines trimmed; full copy $W/full/$1.txt] ..."; tail -n 400 "$W/full/$1.txt"; } > "$E/$1.txt"; else cp "$W/full/$1.txt" "$E/$1.txt"; fi; }
run_suite() { gdunit "$1" 2>&1 | strip > "$W/full/$2.txt"; local rc=${PIPESTATUS[0]}; echo "exit $rc" >> "$W/full/$2.txt"; retain "$2"; echo "$2 exit $rc"; }
# hashes <phase>: every hash line the determinism outputs print, sorted-stable by source
hashes() { { for f in "$W"/full/*_"$1".txt; do grep -hoE "(OFFLINE_STREAM_SHA256|RACE050_TRACE_SHA256|RACE050_CASTLE_TRACE_SHA256|SIMHASH).*" "$f" | sed "s|^|$(basename "$f" _"$1".txt): |"; done; } > "$E/hashes_$1.txt"; }
drive() { timeout 3000 "$G" --headless --path . -s res://tests/integration/collision/ground_probe_drive_record.gd -- --out="$EW/drive_norecord_$1.txt" --record=0 2>&1 | strip > "$W/full/drive_log_$1.txt"; echo "drive $1 exit ${PIPESTATUS[0]}"; grep '^SIMHASH' "$E/drive_norecord_$1.txt" > "$W/full/drivehash_$1.txt"; }
