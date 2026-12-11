# Story 069 AC9: Castle import rules suite and the run of record after D12 (successor 10, 2026-12-11)

D12 changed src/pipeline/track_checks_bake.gd, so the story-042 run of record's inputs hash was stale. Re-run:
run_d.sh.txt (LOCK=godot.lock bash production/qa/evidence/core-rebuild-story-042/run_of_record/run_of_record.sh).

| Item | Result | Output |
|---|---|---|
| run_of_record.sh | chain exit 0; step codes blend_source 0, legacy_to_blend 0, track_build 0, compare_waived 0, compare_shipped 1, audit 0, planted_save 0, audit_planted 1 (the two 1s are the expected refusals, unchanged) | d_chain.txt, d_status.txt |
| track_build (inside the run) | TRACK_BUILD RESULT PASS castle_circuit: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 2503 warn; .glb bytes unchanged; the .blend re-saved (new sha a9aaff9d, Blender's save bytes) | story-042 run_of_record/track_build.txt |
| castle_bootstrap_test.gd on the new run | 9/9 | d_bootstrap.txt (before the import-log escape strip), e_suites.txt (after) |
| tests/integration/pipeline/castle_import_rules_test.gd (new, the story's required evidence file) | 3/3 | e_suites.txt |
| mutant 1: a planted "TRACK_IMPORT FAIL I18" line in the retained import log | killed (exit 100) | e_mut_1.txt |
| mutant 2: the first-corner PASS line reads 30.000 m | killed (exit 100) | e_mut_2.txt |
| parse of the new suite | ok | e_parse.txt |

The retained import log lost 3215 terminal escape bytes (ANSI colour codes from Godot's import progress lines) after
the run: no TRACK_IMPORT line changed, and the stamp covers the .blend, .glb and inputs, not the log. The import log
was restored byte for byte after the mutants (e_status.txt "restored ok").
