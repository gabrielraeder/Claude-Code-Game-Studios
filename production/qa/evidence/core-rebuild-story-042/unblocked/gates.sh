#!/usr/bin/env bash
# Story 042 unblocked gates (copy of story 069 gates.sh) (agent rules): parse of every .gd the story changed, build check, core greps, exit safety, full unit,
# integration race/kart/course/networking/drive_test/pipeline, regression. Each output under
# production/qa/evidence/core-rebuild-story-042/unblocked/ is headed with HEAD and the short status; exit codes go to
# exits.txt (gdUnit also prints its own "Exit code:" line). Godot steps take the shared lock one step at a time
# (LOCK; unset = no lock). Usage: LOCK=<dir> bash .../gates.sh [gate ...]
cd "$(dirname "$0")/../../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-042/unblocked
G=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
lock() { [ -z "$LOCK" ] || until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { [ -z "$LOCK" ] || rmdir "$LOCK"; }
head_of() { { echo "# HEAD $(git rev-parse HEAD) $(date '+%Y-%m-%d %H:%M:%S')"; git status --short src tests tools native; echo "# ---"; } > "$E/$1.txt"; }
gdunit() { "$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$@" --ignoreHeadlessMode --continue; }
gates=${*:-parse build_check core_greps exit_safety unit race kart course networking drive_test pipeline regression}
for g in $gates; do
	head_of $g; o="$E/$g.txt"
	case $g in
	parse)
		files=$( { git log --format= --name-only --grep="Story: core-rebuild story 042"; git diff --name-only HEAD; } | sort -u | grep "\.gd$")
		lock
		for f in $files; do
			[ -f "$f" ] && "$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://$f 2>&1 | grep -E "^(ok|ERROR|SCRIPT ERROR|FAIL)" >> "$o"
		done
		unlock
		bash -n "$E/gates.sh" && bash -n production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh && echo "ok: bash -n gates.sh run_of_record.sh" >> "$o"
		for f in tools/blender/legacy_blend_audit.py tools/blender/legacy_to_blend.py; do python -c "import ast,sys; ast.parse(open(sys.argv[1],encoding='utf-8').read())" "$f" && echo "ok: python ast $f" >> "$o"; done
		! grep -qE "^(ERROR|SCRIPT ERROR|FAIL)" "$o"; rc=$? ;;
	build_check) lock; bash tools/build_native.sh --check >> "$o" 2>&1; rc=$?; unlock ;;
	core_greps) bash tools/core_greps.sh >> "$o" 2>&1; rc=$? ;;
	exit_safety) lock; bash tools/native_exit_safety.sh "$E/out/exit_safety" >> "$o" 2>&1; rc=$?; unlock ;;
	unit) lock; gdunit res://tests/unit >> "$o" 2>&1; rc=$?; unlock ;;
	race|kart|course|networking|drive_test|pipeline) lock; gdunit res://tests/integration/$g >> "$o" 2>&1; rc=$?; unlock ;;
	regression) lock; PORT=24690 bash tools/regression.sh "$E/out/regression" >> "$o" 2>&1; rc=$?; unlock ;;
	esac
	sed -i 's/\x1b\[[0-9;]*[A-Za-z]//g; s/\x1b//g' "$o"
	echo "rc $rc" >> "$o"
	echo "$g rc $rc gdunit $(grep -m1 '^Exit code:' "$o" | cut -d' ' -f3) $(date +%T)" >> "$E/exits.txt"
done
