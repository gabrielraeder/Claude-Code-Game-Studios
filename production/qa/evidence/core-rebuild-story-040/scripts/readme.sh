#!/usr/bin/env bash
# Writes the story 040 evidence README gate table from the retained outputs.
E=/c/writechoice/Claude-Code-Game-Studios/production/qa/evidence/core-rebuild-story-040
s() { sed 's/\x1b\[[0-9;]*m//g' "$1" 2>/dev/null | grep -E "Overall Summary" | tail -1 | sed 's/Overall Summary: //'; }
rc() { grep -E "^rc=" "$1" 2>/dev/null | tail -1; }
{
echo "# Story 040 evidence: TrackLoader and tools/track_build.sh"
echo
echo "HEAD at the runs: $(head -1 $E/gates/parse.txt | cut -d' ' -f2) (story files uncommitted at run time; each file is headed with HEAD and git status)."
echo
echo "| Gate | Result | File |"
echo "|---|---|---|"
echo "| Parse check (3 changed .gd) | $(grep -c '^ok:' $E/gates/parse.txt) ok, $(grep -ci 'error' $E/gates/parse.txt) errors | gates/parse.txt |"
echo "| tests/integration/pipeline/track_loader_test.gd | $(s $E/gates/track_loader_test.txt) $(rc $E/gates/track_loader_test.txt) | gates/track_loader_test.txt |"
echo "| tests/integration/pipeline (all) | $(s $E/gates/integration_pipeline.txt) $(rc $E/gates/integration_pipeline.txt) | gates/integration_pipeline.txt |"
echo "| tests/unit --continue | $(s $E/gates/unit_full.txt) $(rc $E/gates/unit_full.txt) | gates/unit_full.txt |"
echo "| tools/core_greps.sh | $(grep -c '^PASS' $E/gates/core_greps.txt) PASS, $(grep -c '^FAIL' $E/gates/core_greps.txt) FAIL, $(rc $E/gates/core_greps.txt) | gates/core_greps.txt |"
echo "| tools/build_native.sh --check | $(rc $E/gates/build_native_check.txt) | gates/build_native_check.txt |"
echo "| tools/native_exit_safety.sh | $(grep -cE '^PASS' $E/gates/native_exit_safety.txt) PASS, $(rc $E/gates/native_exit_safety.txt) | gates/native_exit_safety.txt |"
echo "| Mutation (8 mutants, killer tests named) | $(grep -c KILLED $E/mutation/summary.txt 2>/dev/null)/8 killed | mutation/summary.txt |"
echo "| PORT=24690 tools/regression.sh | $(rc $E/regression_run.txt); golden: $(grep -rhoE '49451054b9eb8ce1e683984bdd8916f4ef2b5f54fb8022c187bc5cf16ee39226' $E/regression 2>/dev/null | head -1 | cut -c1-16)... | regression_run.txt, regression/ |"
echo "| track_build.sh on real files (Blender export + --import, scratch project) | see below | track_build/summary.txt |"
echo
echo "## track_build.sh runs (scratch project from git archive HEAD plus the story files; never the repo's assets)"
echo
echo '```'
grep -E '^(== |\$ |TRACK_BUILD|exit=|RESULT lines|LOAD|CACHE)' $E/track_build/summary.txt | cut -c1-330
echo '```'
echo
echo "## Mutants"
echo
echo '```'
cat $E/mutation/summary.txt 2>/dev/null
echo '```'
echo
echo "Scripts: scripts/ (run_all.sh, mutate.py, load_check.gd, make_pass_glb.gd, readme.sh)."
} > $E/README.md
mkdir -p $E/scripts; cp $(dirname $0)/run_all.sh $(dirname $0)/mutate.py $(dirname $0)/readme.sh $E/scripts/; cp $(dirname $0)/load_check.gd $E/scripts/load_check.gd.txt; cp $(dirname $0)/make_pass_glb.gd $E/scripts/make_pass_glb.gd.txt
