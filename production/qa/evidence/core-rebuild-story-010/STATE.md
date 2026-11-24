# Story 010 state

Review fixes (review-fixes.md): all applied; reviewed finish runs done.

## Code (native/src/kart/kart_body.{h,cpp})
- LP1 airborne: up target and rate come from `grounded`; surface_id, support_id and ground_normal are only written while grounded.
- LP2/A4 zero-gravity guard on the air up target; LP3 feed-forward over the same ray set (mask), along up; LP4/5 header caller contract
  + story 012 note; A1 Math::PI; A2 heading carried through the up rotation, fallback projected; A3 place() refuses a degenerate
  basis, resets ray_hits and hit_valid; A7 float casts + static_assert; A8, A10 docs; A9 is_built() includes the cursor.

## Tests (tests/unit/kart/kart_body_ground_test.gd, kart_fixtures.gd): 30 cases in the suite, 56 in tests/unit/kart
- All LP A-H and engine D1/D2 items; after_test() disposes bodies and queries; one refusal test over every bound method.

## Finish runs (files: final_*.txt, build4.txt)
- build4.txt: rc 0; final_check.txt CHECK PASS (debug, release, bench)
- final_kart_suites.txt: 56 cases, 0 failures
- final_parse_check.txt: godot-parse-check.gd ok on both GDScript files
- final_commands_test.txt: literal commands.test exit 105: story 008's tools/legacy_test_bake.gd fails to preload (generator_bake_test.gd)
- final_tests_unit.txt: res://tests/unit alone: 527 cases, 0 failures
- final_core_greps.txt: 0 FAIL
- final_regression.txt: 9/10 pass; net_stress failed on "ENet: Unable to send packet on channel 0" at host shutdown (frozen game);
  rerun alone (regression3) PASS: intermittent, unrelated to KartBody (not wired into the race)
