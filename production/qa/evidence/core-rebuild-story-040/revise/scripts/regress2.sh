#!/usr/bin/env bash
L=C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/godot.lock
cd /c/writechoice/Claude-Code-Game-Studios
source <(sed -n '/^nhash()/p;/^head_of()/p' C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040/kit/revise.sh); R=/c/writechoice/Claude-Code-Game-Studios
E=/c/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-040/revise
w=0; until [ -z "$(git status --short native)" ] || [ $w -ge 60 ]; do sleep 60; w=$((w + 1)); done
until mkdir $L 2>/dev/null; do sleep 5; done
{ echo "Attempt 3: tools/regression.sh as committed at HEAD (git show HEAD:tools/regression.sh), because the working-tree copy was edited by another agent during attempt 1 (attempt 1 kept as regression_run_attempt1_regression_sh_edited_mid_run.txt; attempt 2 was a harness path error of this agent, nothing ran)"; echo "BEFORE (waited $w min for a clean native tree)"; head_of; echo "tools/regression.sh in the working tree: $(git status --short tools/regression.sh)"; PORT=24690 bash C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040/rv/regression_head.sh $E/regression2; echo "rc=$?"; echo "AFTER"; head_of; } > $E/regression_run.txt 2>&1
rmdir $L
echo REGRESS2_DONE
