# Story 069 D10 B3: mesh.slope height test (tools/track_check_mesh.gd)

ADR-0003 section 5 (as worded 2026-12-11, commit 41946154) and ADR-0005 I16 v3.4: steep ground FAILs only when
its steep run is taller than max_step_up (the smallest vehicle probe_lift, the source I16 uses). The mesh check
measures the run with `steep_run_height` (casts walking down and up the slope, SLOPE_WALK_STEP_M apart).

- run_b3a.sh.txt: the script (parse, the suite, compare waived on the working-tree Castle .glb, the mutant).
- b3_parse.txt: parse check of both changed files (exit 0).
- b3_suite.txt: tests/integration/course/mesh_track_check_test.gd. The two new tests PASS. The two
  real-track retained-output tests FAIL "stale evidence" (tool and builder changed since the story-035 run of
  record; "builder" was already stale before this change): re-run of production/qa/evidence/core-rebuild-story-035/tool/
  is story 069 AC10 work.
- b3_mutant.txt: mutant "no height test" (every steep hit FAILs, the pre-D10 rule): killed by
  test_steep_kerb_no_taller_than_probe_lift_passes_slope. File restored (cmp).
- b3_compare_waived.txt: Castle (rebuilt .glb, D9 slope split) compare --settings=waived: mesh.slope still FAILs at
  main sample 767 lateral -/+9 m, 85.0 deg, steep run measured 9.620 m tall: the face is tall, so per D10 it moves to
  the wall layer.
