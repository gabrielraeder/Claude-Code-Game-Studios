#!/usr/bin/env bash
# TD-058 re-record: story 071 gates.sh real (test_track Blender export + build + load, then story 042 run_of_record.sh).
# gates.sh and run_of_record.sh take and release the shared godot.lock themselves (per step), as in cf18e9a1.
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
O=$S/td/td058b/out
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
{ echo "rerecord start $(date '+%Y-%m-%d %H:%M:%S') HEAD $(git rev-parse HEAD)"; git status --short; } > "$O/rerecord_info.txt"
t0=$SECONDS
LOCK=$S/godot.lock bash production/qa/evidence/core-rebuild-story-071/gates.sh real > "$O/gates_real.txt" 2>&1
echo "gates.sh real exit $? after $((SECONDS - t0)) s" >> "$O/rerecord_info.txt"
{ echo "rerecord end $(date '+%Y-%m-%d %H:%M:%S')"; echo "# git status after:"; git status --short
  echo "# .blend / .blend1 modified or untracked:"; git status --short --untracked-files=all | grep -E '\.blend1?$' || echo none; } >> "$O/rerecord_info.txt"
