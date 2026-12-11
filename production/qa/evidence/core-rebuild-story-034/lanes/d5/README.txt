Story 034, coordinator decision D5 (2026-12-11): the corrected merge-sector growth bound.
Run in a clean worktree of HEAD 61d5ab9d plus the D5 test edit (story 069's uncommitted CourseBuilder edits in the
main checkout make the fixture course fail its build with a lane_key_separation FAIL, so the suite cannot measure 034 there).
Native DLL: the main checkout's build, copied in (native sources byte-identical after copying the CRLF surface_params.cpp).
Exits: parse 0; mutA 100; mutB 100; mutC 100; suite 100.
- ../equivalence_suite_d5.txt: all 12 tests PASS. The exit 100 is the suite's before() stale-DLL check, from the worktree's
  LF checkout of native/src/drive/surface_params.cpp (main has CRLF bytes; git sees no change); not a test failure.
  D5 test: 29 merge ticks, metric [0.900, 1.100], linear branch r 0.8941 /m, worst excess -0.0139 m (tick 233).
- mutA.txt  r forced to 1 (the D4 bound):                 KILLED, excess 0.078 m at tick 237.
- mutB.txt  max() dropped, keeps r - sector_metric_min:  KILLED, excess 0.437 m at tick 246.
- mutC.txt  max() dropped, keeps sector_metric_max - r:  SURVIVES (equivalent here: r <= 1 on every merge step, so
  sector_metric_max - r >= r - sector_metric_min whenever min + max >= 2r; 0.9 + 1.1 = 2.0 >= 1.79).
