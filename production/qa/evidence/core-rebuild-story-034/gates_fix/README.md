# Story 034 fix pass, 2026-12-05 (D1 waiver implemented, D2 fork fix stopped)

Native source shipped = HEAD (no native change); the D2 variants are in `proposed_fork_fix/`. job*.done are run markers.

| Gate | Result | File |
|---|---|---|
| parse (legacy_test_bake, course_equivalence, equivalence test) | PASS, no error | final_parse.txt |
| build_native.sh --check | PASS | final_build_check.txt |
| core_greps.sh | PASS | final_core_greps.txt |
| tests/integration/course | 12 cases, 3 failures: the 2 intended (fixture branch drive; bots Dungeon lap count), D2-blocked | final_integration_course.txt |
| tests/unit/course | 184 cases, 0 failures | final_unit_course.txt |
| oracle run of record (waiver, no --measure-despite) | AC1 PASS both tracks; solo within 3.22 m; bots Dungeon laps not exact | final_oracle_run.log |
| baseline on unmodified native (control) | identical numbers | oracle_nofix.log |
| variant 1 / variant 2 builds and unit tests | v1: 3 of 4 new tests fail before, all pass after, solo oracle regressed; v2: no oracle effect | new_tests_before_fix.txt, new_tests_after_fix.txt, build_fix*.txt |
| native_exit_safety, full unit, collision, regression | NOT RUN: native, src and golden paths unchanged from HEAD | |
| mutation re-run | NOT RUN (no fix to mutate; waiver tests added instead) | |
