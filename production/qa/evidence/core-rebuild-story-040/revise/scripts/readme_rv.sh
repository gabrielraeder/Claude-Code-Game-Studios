#!/usr/bin/env bash
# Writes revise/README.md (gate table) and puts the same section at the end of the story 040 evidence README.
E=/c/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-040
V=$E/revise
s() { sed 's/\x1b\[[0-9;]*m//g' "$1" 2>/dev/null | grep -E "Overall Summary" | tail -1 | sed 's/Overall Summary: //; s/ *| *$//'; }
rc() { grep -E "^rc=" "$1" 2>/dev/null | tail -1; }
{
echo "## Revise (2026-12-05, after the LP, QL and engine reviews of 36b80247)"
echo
echo "Each file is headed with HEAD, \`git status --short src tests tools native\` and the native source hash. Scripts: revise/scripts/."
echo
echo "| Gate | Result | File |"
echo "|---|---|---|"
echo "| Fail-first: the new tests against the unfixed code (HEAD 36b80247), --continue | $(s $V/fail_first/track_loader_test.txt); failed: $(sed 's/\x1b\[[0-9;]*m//g' $V/fail_first/track_loader_test.txt | grep -oE '> test_\w+ +FAILED' | sed 's/> //; s/ *FAILED//' | tr '\n' ' ') | revise/fail_first/track_loader_test.txt |"
echo "| Parse check (5 changed .gd) | $(grep -c '^ok:' $V/gates/parse.txt) ok, $(grep -ci 'error' $V/gates/parse.txt) errors | revise/gates/parse.txt |"
echo "| tools/core_greps.sh | $(grep -c '^PASS' $V/gates/core_greps.txt) PASS, $(grep -c '^FAIL' $V/gates/core_greps.txt) FAIL, $(rc $V/gates/core_greps.txt) | revise/gates/core_greps.txt |"
echo "| track_loader_test.gd | $(s $V/gates/track_loader_test.txt) $(rc $V/gates/track_loader_test.txt) | revise/gates/track_loader_test.txt |"
echo "| tests/integration/pipeline | $(s $V/gates/integration_pipeline.txt) $(rc $V/gates/integration_pipeline.txt) | revise/gates/integration_pipeline.txt |"
echo "| tests/unit --continue | $(s $V/gates/unit_full.txt) $(rc $V/gates/unit_full.txt); failing tests: $(sed 's/\x1b\[[0-9;]*m//g' $V/gates/unit_full.txt | grep -oE '[a-z_/]+_test\.gd > test_\w+ +FAILED' | sed 's/ *FAILED//' | tr '\n' ' ') | revise/gates/unit_full.txt |"
echo "| Mutation ($(wc -l < $V/mutation/summary.txt) mutants, all killers named, --continue) | $(grep -c KILLED $V/mutation/summary.txt)/$(wc -l < $V/mutation/summary.txt) killed | revise/mutation/summary.txt |"
echo "| track_build.sh on real files (Blender export + --import, scratch project) | see below | revise/track_build/summary.txt |"
echo "| PORT=24690 tools/regression.sh (last; HEAD's copy run from the scratchpad with ROOT set to the repo, attempt 3) | $(rc $V/regression_run.txt); $(grep -cE '^PASS ' $V/regression_run.txt) PASS, $(grep -cE '^FAIL ' $V/regression_run.txt) FAIL; native source hash before/after: $(grep 'native source hash' $V/regression_run.txt | awk '{print substr($NF,1,12)}' | tr '
' ' '); attempt 1 broke on a syntax error because another agent edited the working-tree tools/regression.sh mid-run (3/3 checks passed before it); attempt 2 was this agent's harness path error (nothing ran) | revise/regression_run.txt, revise/regression2/, revise/regression_run_attempt1_regression_sh_edited_mid_run.txt |"
echo
echo "### Mutants"
echo
echo '```'
cat $V/mutation/summary.txt
echo '```'
echo
echo "### Real track_build runs"
echo
echo '```'
grep -E '^(== |\$ |TRACK_BUILD|exit=|RESULT lines|LOAD|CACHE|deleted|absent)' $V/track_build/summary.txt | cut -c1-260
echo '```'
} > C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040/kit/../rv/section.md
{ echo "# Story 040 revise evidence"; echo; cat C:/Users/gabri/AppData/Local/Temp/claude/25b18857ae796cc5/961fdd0e-dfb8-45ed-b4f1-eb5c3c260843/scratchpad/s040/kit/../rv/section.md; } > $V/README.md
R=$E/README.md
if grep -q '^## Revise (2026-12-05' $R; then bash /c/writechoice/Claude-Code-Game-Studios/.claude/scripts/md-section.sh replace $R "Revise (2026-12-05, after the LP, QL and engine reviews of 36b80247)" < <(tail -n +4 $V/README.md)
else { echo; tail -n +3 $V/README.md; } >> $R; fi
mkdir -p $V/scripts; cp $(dirname $0)/revise.sh $(dirname $0)/mutate_rv.py $(dirname $0)/readme_rv.sh $(dirname $0)/regress2.sh $V/scripts/
