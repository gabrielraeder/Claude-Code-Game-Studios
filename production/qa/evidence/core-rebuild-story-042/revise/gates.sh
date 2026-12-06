#!/usr/bin/env bash
# Story 042 revise gates (agent rules, 2026-12-06): parse, build check, core greps, exit safety, the story suite, full unit, regression.
# Each output under production/qa/evidence/core-rebuild-story-042/<gate>/ is headed with HEAD and the short status.
# Godot steps take the shared lock (LOCK; unset = no lock). Usage: LOCK=<dir> bash .../gates.sh [gate ...]
cd "$(dirname "$0")/../../../../.." || exit 2
E=production/qa/evidence/core-rebuild-story-042/revise
G=${GODOT:-C:/Godot/Godot_v4.8-beta3_win64_console.exe}
lock() { [ -z "$LOCK" ] || until mkdir "$LOCK" 2>/dev/null; do sleep 5; done; }
unlock() { [ -z "$LOCK" ] || rmdir "$LOCK"; }
head_of() { mkdir -p "$E/$1"; { echo "# HEAD $(git rev-parse HEAD) $(date '+%Y-%m-%d %H:%M:%S')"; git status --short src tests tools native; echo "# ---"; } > "$E/$1/$1.txt"; }
gdunit() { "$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$@" --ignoreHeadlessMode; }
gates=${*:-parse build_check core_greps exit_safety pipeline unit regression}
for g in $gates; do
	head_of $g; o="$E/$g/$g.txt"
	case $g in
	parse)
		lock
		for f in tests/integration/pipeline/castle_bootstrap_test.gd tests/unit/pipeline/legacy_blend_source_test.gd tools/legacy_blend_compare.gd tools/legacy_blend_source.gd; do
			"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://$f 2>&1 | grep -E "^(ok|ERROR|SCRIPT ERROR|FAIL)" >> "$o"
		done
		unlock
		for f in tools/core_greps.sh $E/../run_of_record/run_of_record.sh $E/gates.sh $E/mutation/mutation.sh $E/mutation/mutation_p5b.sh; do bash -n "$f" && echo "ok: bash -n $f" >> "$o"; done
		for f in tools/blender/legacy_to_blend.py tools/blender/legacy_blend_audit.py; do python -c "import ast,sys; ast.parse(open(sys.argv[1],encoding='utf-8').read())" "$f" && echo "ok: python ast $f" >> "$o"; done ;;
	build_check) lock; bash tools/build_native.sh --check >> "$o" 2>&1; echo "rc $?" >> "$o"; unlock ;;
	core_greps) bash tools/core_greps.sh >> "$o" 2>&1; echo "rc $?" >> "$o" ;;
	exit_safety) lock; bash tools/native_exit_safety.sh "$E/exit_safety/out" >> "$o" 2>&1; echo "rc $?" >> "$o"; unlock ;;
	pipeline) lock; gdunit res://tests/integration/pipeline >> "$o" 2>&1; echo "rc $?" >> "$o"; unlock ;;
	unit) lock; gdunit res://tests/unit --continue >> "$o" 2>&1; echo "rc $?" >> "$o"; unlock ;;
	regression) lock; PORT=24690 bash tools/regression.sh "$E/regression/out" >> "$o" 2>&1; echo "rc $?" >> "$o"; unlock ;;
	esac
	echo "GATE $g: $(tail -n 1 "$o")"
done
