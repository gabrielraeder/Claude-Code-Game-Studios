#!/usr/bin/env bash
# Story 042 review fixes (2026-12-11): the gates whose inputs changed. Parse of the two changed .gd files, bash -n of
# run_of_record.sh, python ast of the audit tool, the pipeline integration suite. Outputs and exits.txt beside this
# script, each headed with HEAD and the short status. Godot steps inside the shared lock (LOCK; unset = no lock).
# Usage: [LOCK=<dir>] bash production/qa/evidence/core-rebuild-story-042/unblocked/review/gates.sh
cd "$(dirname "$0")/../../../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-042/unblocked/review
G=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
lock() { [ -z "$LOCK" ] || until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { [ -z "$LOCK" ] || rmdir "$LOCK"; }
head_of() { { echo "# HEAD $(git rev-parse HEAD) $(date '+%Y-%m-%d %H:%M:%S')"; git status --short src tests tools native; echo "# ---"; } > "$E/$1.txt"; }
: > "$E/exits.txt"
head_of parse; o="$E/parse.txt"
lock
for f in tools/legacy_blend_compare.gd tests/integration/pipeline/castle_bootstrap_test.gd; do
	"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://$f 2>&1 | grep -E "^(ok|ERROR|SCRIPT ERROR|FAIL)" >> "$o"
done
unlock
bash -n production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh && bash -n "$E/gates.sh" && echo "ok: bash -n run_of_record.sh gates.sh" >> "$o"
python -c "import ast,sys; ast.parse(open(sys.argv[1],encoding='utf-8').read())" tools/blender/legacy_blend_audit.py && echo "ok: python ast tools/blender/legacy_blend_audit.py" >> "$o"
! grep -qE "^(ERROR|SCRIPT ERROR|FAIL)" "$o"; rc=$?
echo "rc $rc" >> "$o"; echo "parse rc $rc $(date +%T)" >> "$E/exits.txt"
head_of pipeline; o="$E/pipeline.txt"
lock
"$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a res://tests/integration/pipeline --ignoreHeadlessMode --continue >> "$o" 2>&1; rc=$?
unlock
sed -i 's/\x1b\[[0-9;]*[A-Za-z]//g; s/\x1b//g' "$o"
echo "rc $rc" >> "$o"; echo "pipeline rc $rc gdunit $(grep -m1 '^Exit code:' "$o" | cut -d' ' -f3) $(date +%T)" >> "$E/exits.txt"
