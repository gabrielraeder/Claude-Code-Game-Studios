#!/usr/bin/env bash
# TD-058 validation: one godot.lock hold; draft applied, suites, mutants, originals restored before rmdir.
S=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
T=$S/td/td058
O=$T/out; mkdir -p "$O"
LOCK=$S/godot.lock
G=C:/Godot/Godot_v4.8-beta3_win64_console.exe
cd /c/writechoice/Claude-Code-Game-Studios || exit 2
SH=tools/track_build.sh; TG=tests/integration/pipeline/track_build_load_test.gd
strip() { sed 's/\x1b\[[0-9;]*m//g' | tr -d '\r'; }
gdunit() { "$G" --headless --path . -s -d --remote-debug tcp://127.0.0.1:24690 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$1" --continue --ignoreHeadlessMode; }
until mkdir "$LOCK" 2>/dev/null; do sleep 5; done
echo "lock taken $(date '+%H:%M:%S')" > "$O/run_info.txt"
restore() {
	cp "$T/orig/track_build.sh" "$SH"; cp "$T/orig/track_build_load_test.gd" "$TG"
	{ cmp "$T/orig/track_build.sh" "$SH" && cmp "$T/orig/track_build_load_test.gd" "$TG" && echo "restored originals: cmp identical"; } >> "$O/run_info.txt" 2>&1
	git status --short >> "$O/run_info.txt"
	echo "lock released $(date '+%H:%M:%S')" >> "$O/run_info.txt"
	rmdir "$LOCK"
}
if ! cmp -s "$T/orig/track_build.sh" "$SH" || ! cmp -s "$T/orig/track_build_load_test.gd" "$TG"; then
	echo "TREE CHANGED since orig copy: abort" >> "$O/run_info.txt"; rmdir "$LOCK"; exit 3
fi
trap restore EXIT
# fail before: original script, draft tests
cp "$T/draft/track_build_load_test.gd" "$TG"
gdunit res://$TG 2>&1 | strip > "$O/fail_before_orig_script.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/fail_before_orig_script.txt"
# the fix
cp "$T/draft/track_build.sh" "$SH"
{ bash -n "$SH"; echo "bash -n $SH exit $?"; } > "$O/parse.txt" 2>&1
"$G" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- "res://$TG" 2>&1 | strip >> "$O/parse.txt"; echo "parse $TG exit ${PIPESTATUS[0]}" >> "$O/parse.txt"
gdunit res://$TG 2>&1 | strip > "$O/track_build_load_after.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/track_build_load_after.txt"
gdunit res://tests/integration/pipeline 2>&1 | strip > "$O/pipeline_after.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/pipeline_after.txt"
bash tools/core_greps.sh 2>&1 | strip > "$O/core_greps_after.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/core_greps_after.txt"
for m in m058a_export_unlimited m058b_preset_unlimited; do
	cp "$T/mut/$m.sh" "$SH"
	diff "$T/draft/track_build.sh" "$SH" > "$O/$m.diff"
	gdunit res://$TG 2>&1 | strip > "$O/$m.txt"; echo "exit ${PIPESTATUS[0]}" >> "$O/$m.txt"
	cp "$T/draft/track_build.sh" "$SH"
	cmp "$T/draft/track_build.sh" "$SH" && echo "restored draft: cmp identical" >> "$O/$m.txt"
done
echo "done $(date '+%H:%M:%S')" >> "$O/run_info.txt"
