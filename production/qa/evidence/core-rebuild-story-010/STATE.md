# Story 010 state

HOLD (coordinator, builds collided): no build_native.sh and no Godot until the coordinator sends "010 build". Story 009 builds first
and compiles kart_body.cpp in the shared tree.

Done
- [x] native/src/kart/kart_body.{h,cpp} written, registered in native/src/register_types.cpp (GDREGISTER_CLASS(KartBody))
- [x] tests/unit/kart/kart_fixtures.gd, tests/unit/kart/kart_body_ground_test.gd (14 cases)
- [x] proposed-layout-amendment.md (race_layout.h / RaceLayout untouched)
- [x] Build (debug, release, bench) passed once, `build_native.sh --check` CHECK PASS (build.txt) on the tree as of 03:2x
- [x] kart_body_ground_test.gd: 14 cases, 0 failures, exit 0 (kart_test_run3.txt)
- [x] measured numbers in measured_numbers.txt (slope loss 0.00434120, flat speed exactly 12.5, spring offset 0 by tick 9,
      bank first tick 6.2433 deg, settled up diff 6e-8, orthonormal worst 1.2e-7 over 36,000 ticks every tick)

Remaining (all need Godot or a build, so wait for "010 build")
- [ ] rebuild + `build_native.sh --check` (the tree changed under story 009's build)
- [ ] literal commands.test (report any story-008 failure separately)
- [ ] one full tools/regression.sh
- [ ] parse check
- [x] tools/core_greps.sh: 0 FAIL (grep only; fixed kart_fixtures.gd naming native classes in comments)
- [ ] story file: update Files list, Test Evidence status (not edited yet: story 010 file is the coordinator's/dev-story's to close)

## 010 build slot (after "010 build")
BLOCKED: the rebuild fails on native/src/drive/drive_state.cpp (untracked, not mine: story 011 work in progress in the shared tree;
errors: Ref<DriveState> incomplete type, parse_vehicle and parse_surfaces called with 1 argument). build2.txt has the log.
kart_body.cpp compiled in the same run with no error. Not touching native/src/drive/. Waiting for it to compile or be moved aside.

## Finish runs (after "010 build")
- build3.txt: build rc=0, --check PASS (debug, release, bench).
- kart_suites_final.txt: tests/unit/kart 40 cases, 0 failures.
- commands_test.txt: literal commands.test exit 105: parse errors in story 011's untracked tests/unit/drive (DriveState not registered). Not story 008, not 010.
- commands_test_without_drive.txt: same command with every test dir except tests/unit/drive: 496 cases, 0 failures, exit 0.
- regression_run.txt: RESULT FAIL 3 of 10 (native_negative, core_greps, net_stress); see report. 7 pass.
- parse check (--check-only) on both new GDScript files: clean.
- Story 010 Files and Test Evidence lines updated.
