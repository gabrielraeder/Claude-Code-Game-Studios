# Story 012 working state

- [x] Step 1: read story, RaceSim, KartBody, DriveState, layout, bench_collision + fixture, ADR-0007 s3 (2026-11-24). No scons/Godot running at start.
- Decisions: setup gains optional keys slot_vehicles (Array, one entry per slot, null for remote), config, surfaces, query (CollisionQuery); all four or none (none = old skeleton mode, existing tests unchanged).
- Constraint found: DriveState yaw is 0 until story 016 and walls are stubs, so a closed-loop lap is impossible; bench re-places karts every SEGMENT_TICKS along the lap (place() between ticks).
- [x] Step 2: C++ edits done (race_sim.h/.cpp, kart_body.h/.cpp collision timer). OWN CALL (coordinator accepted): karts re-placed per segment because yaw is 0 until story 016.
- [x] Step 3: build exit 0 (waited for story 008 bake godot to exit; fixed one String+literal ambiguity), --check PASS. Log build.txt
- [x] Step 4: wiring tests (race_sim_drive_wiring_test.gd, 20 tests) pass; tests/unit/race 167/167 (race_tests_2.txt); first run failed one test (my degenerate basis was not degenerate), fixed.
- [x] Step 5: bench done: bench DLL 3 runs (runs/bench-dll-*) and debug DLL 3 runs; first bench attempt was refused (another Godot opened right after the swap), restored, retried OK; bench DLL restored, --check PASS.
- [x] Step 6: done. Final: --check PASS, parse PASS, tests/unit 566/566, commands.test 588/588, core_greps PASS (18), full regression 7/10 first time (3 FAIL: bench-label debug_ literal, fixed; item_net 1/2 clients agree flake), rerun of those 3 all PASS (regression_rerun). Nothing staged or committed.
- Step 5 progress: smoke run on debug DLL OK (3 segments: whole tick p95 55 us, 0 airborne). Another agent's Godot was open several times; bench script refuses while one is open, waiting loop used. Full debug-DLL 3 runs started in background (runs/debug-dll-*), then: tools/build_native.sh --bench, 3 runs (runs/bench-dll-*), --restore, --check.
