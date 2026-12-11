# Story 069 AC9 tail after D12 (successor 10, 2026-12-11)

Script: run_b.sh.txt (each Godot step takes and releases godot.lock). Status: b_status.txt.

| Item | Result | Output |
|---|---|---|
| tests/integration/race (all suites), on the test_track package rebuilt by D12's track_build (PASS 0 fail, 62 warn) | 54 passed, 6 skipped, 0 failed (exit 0) | b_race.txt |
| tests/integration/course/course_sector_coverage_test.gd | FAIL 2/2 (exit 100): stale since 7e0da896 (story 069 AC6 rewrote tools/track_sector_check.gd to take only --track=<id>; the test still passes --restore-corners=1 --metric-lo/--metric-hi/--outside-max and parses the story-050 RESULT format). Not caused by D12; open for the coordinator | b_coverage.txt |
| tools/ci/fresh_clone_import.sh on a clean clone of HEAD 631a5005 (+ the gitignored native dlls) | FRESH_CLONE RESULT PASS: castle_circuit PASS 0 fail 0 NA 2503 warn, test_track PASS 0 fail 0 NA 62 warn, one --import, both load | b_fresh.txt, import_1_first.track_lines.txt |
