Story 024 revise: grep mutation pass over the revised kart rules of tools/core_greps.sh (2026-12-05).
Method: gm2.py applies one mutant at a time to the story 024 block only (a copy of core_greps.sh, never the repo file) and runs the
kart cases of tools/native_negative_checks.sh (extracted to mini.sh: case_run, the mk_tree scratch trees, the kart block) with
Git Bash against it. KILLED = at least one kart case failed. summary.txt is the 35-mutant pass (48 cases); after it, the
G28 survivor got a new case (greps_kart_unclosed_comment_next_file) and summary_g28.txt re-runs the baseline (49 cases, all pass)
and G28 (killed).
Result: 34 of 35 killed. G3 (drop the get_(physics_)?process_delta_time alternative) SURVIVES as an EQUIVALENT mutant: the
p?_?delta alternative already matches "_delta" inside get_physics_process_delta_time, so the alternative is redundant (kept as
documentation of the GDScript form; no case can tell the two apart).
outputs/: each mutant's harness output.
