# Story 009 state (implementation)

Step 1 (done): read story, ADR-0003/0007 sections, GDDs, rules, existing patterns.
Step 2 (done, unbuilt): VehicleStats additive fields + pack_native + layout_error; KartPhysicsConfig; KartDataLoader;
  native/src/kart/{kart_intent.h, vehicle_params.h/.cpp, kart_data_check.h/.cpp}; register_types.cpp; core forks + kart_physics.tres;
  tests in tests/unit/kart/.
Step 3 (pending): wait for no Godot process, then build_native.sh, --import, gdUnit, regression, core_greps.
# Story 009 state
All steps done. build ok, --check PASS, kart suites 19/19, full commands.test 472 cases 1 failure (story 008 generator_bake_test seam, not this story), core_greps PASS, regression 10/10.

Review round: edits applied (vehicle_stats, native parse/struct table, tests, core_greps rule + plants, story Files/Evidence lines). Pending: gated build, import, tests, regression.

Round 2: build ok after retries; 2 of my own tests failed (fresh VehicleStats has no profiles; header comment word Variant) - fixed; round3 rerun pending. native_negative NOT RUN in round2 because another agent had Godot open.
