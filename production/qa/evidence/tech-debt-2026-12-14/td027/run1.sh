#!/usr/bin/env bash
# TD-027: class cache refresh, parse check, new unit suites, mutants. Runs inside one godot.lock hold.
set -u
cd /c/writechoice/Claude-Code-Game-Studios
SP=/c/Users/gabri/AppData/Local/Temp/claude/s/859668000659/scratchpad
OUT=$SP/td/td027
GODOT=C:/Godot/Godot_v4.8-beta3_win64_console.exe
LOCK=$SP/godot.lock
until mkdir $LOCK 2>/dev/null; do sleep 5; done
echo "lock taken $(date)"
"$GODOT" --headless --path . --import > $OUT/import.log 2>&1; echo "import exit $?"
"$GODOT" --headless --path . -s res://.claude/scripts/godot-parse-check.gd -- res://src/networking/net_link.gd res://src/networking/race_ready_tracker.gd res://src/networking/net_link_connection.gd res://tests/unit/networking/race_ready_tracker_test.gd res://tests/unit/networking/net_link_connection_test.gd > $OUT/parse.log 2>&1; echo "parse exit $?"
run_suite() { # $1 suite file, $2 log
  "$GODOT" --headless -s -d --remote-debug tcp://127.0.0.1:0 res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "res://tests/unit/networking/$1" --ignoreHeadlessMode --continue > "$2" 2>&1
  echo $?
}
echo "baseline tracker exit $(run_suite race_ready_tracker_test.gd $OUT/base_tracker.log)"
echo "baseline conn exit $(run_suite net_link_connection_test.gd $OUT/base_conn.log)"
# mutants: name|file|old|new|suite
while IFS='|' read -r name file old new suite; do
  [ -z "$name" ] && continue
  cp "$file" "$OUT/mut_backup.gd"
  python - "$file" "$old" "$new" <<'PY'
import sys
p,old,new=sys.argv[1],sys.argv[2],sys.argv[3]
old=old.replace('<TAB>','\t').replace('<NL>','\n'); new=new.replace('<TAB>','\t').replace('<NL>','\n')
s=open(p,encoding='utf-8',newline='').read()
assert s.count(old)==1, ('mutant site not unique', s.count(old), old)
open(p,'w',encoding='utf-8',newline='').write(s.replace(old,new))
PY
  if [ $? -ne 0 ]; then echo "mutant $name NOT APPLIED"; cp "$OUT/mut_backup.gd" "$file"; continue; fi
  rc=$(run_suite "$suite" "$OUT/mut_$name.log")
  cp "$OUT/mut_backup.gd" "$file"
  fails=$(grep -oE "test_[a-z0-9_]+[^\n]*FAILED" "$OUT/mut_$name.log" | grep -oE "^test_[a-z0-9_]+" | sort -u | tr '\n' ' ')
  echo "mutant $name exit $rc failed: $fails"
done < $OUT/mutants.txt
git diff --stat -- src/networking/ ; echo "restored check: $(git status --short src/networking tests/unit/networking | tr '\n' ' ')"
rmdir $LOCK
echo "lock released $(date)"
