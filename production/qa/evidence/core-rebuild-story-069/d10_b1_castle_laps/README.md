# Story 069 D10 B1: autopiloted karts complete Castle Circuit laps

Package: the D9 Castle .blend (sha256 9894073f..., working tree, not committed) rebuilt by tools/track_build.sh
castle_circuit: TRACK_IMPORT RESULT PASS 0 fail, 0 not assessed, 2502 warn (b1_track_build.txt). The D10 mesh.slope
face (main 767) is still ground in this package: moving it makes the import FAIL I9 (d10_b3_castle_face/), open.

- tests/integration/race/castle_circuit_laps_test.gd, race_autopilot.gd PROFILES castle_circuit (test_track's gains,
  race_laps 2). 2 autopiloted local slots (launch 120 ticks apart), 10 idle bots.
- b1_laps_first.txt: first run. Both slots laps [0, 1, 2, 3] unmirrored (5842 ticks) and mirrored (5841), 26 m/s
  throughout, through main samples 750..775 on laps 1 and 2 (the D9/D10 faces' stretch); no karts stopped. FAILED
  only on drop == 0: 0.0000052 m one-tick PROG_DISTANCE drop on both slots (float32 progress buffer).
- b1_laps.txt: with DROP_EPS 0.001 (castle_laps_respawn_test.gd BUFFER_EPS): 3/3 PASS.
- b1_race_all.txt: tests/integration/race all suites: 54 cases, 0 failures, 6 skipped (the existing OPEN skips).
