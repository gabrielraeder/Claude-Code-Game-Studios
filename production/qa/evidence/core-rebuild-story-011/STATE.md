# Story 011 state

IN BUILD SLOT: full regression.sh running (regression.txt). "011 machine free" is written below when it ends.

Done
- [x] .wip files renamed back, DriveState registered in register_types.cpp, `#include <godot_cpp/classes/ref.hpp>` added to drive_state.h
      (the earlier "incomplete Ref<DriveState>" and "1 argument" errors came from that missing include)
- [x] build_native.sh (debug, release, bench) + --check: CHECK PASS (build.txt)
- [x] tests/unit/drive: 27 cases, 0 failures (drive_test_run5.txt). Earlier runs failed on test mistakes only
      (grass ease bound 0.3 -> 0.5, packed-array mutation copies, error-message text); no native bug found.
- [x] tests/unit (all): 511 cases, 0 failures (unit_all.txt)
- [x] measured numbers: measured_numbers.txt
- [x] core_greps.sh: 0 FAIL, 18 PASS (core_greps.txt), after fixing drive_fixtures.gd (it named DogworksCore in a comment)
- [x] native_negative: first regression run FAILED greps_real_call_passes (my two new greps rules fail on a scratch tree with no
      native/src/drive). Fixed in tools/native_negative_checks.sh (drive stub in mk_tree + 2 new negative cases); rechecked in the rerun.
- [x] story file Files and Test Evidence updated (status left In Progress)

Blocked, not mine
- [ ] literal commands.test (res://tests, includes integration): aborts with parse errors. tools/legacy_test_bake.gd (story 008's, uncommitted
      edit, last written 04:47) has an indentation error at line 561: `else:` is one tab too deep under `if step.is_empty():`.
      Every script that preloads it fails to load (tests/integration/collision/generator_bake_test.gd). I did not touch it.
      commands_test.txt holds the failing run; unit_all.txt is the same suite on res://tests/unit (green).

Regression
- regression_run1_cut_by_timeout.txt: first run, cut by my own `timeout 580` after bot_race_test; native_negative failed there (cause above).
- regression.txt: second, full run (see the end of this file once done).

Final (regression.txt, second full run): all checks PASS, rc 0 (native_check, native_exit, native_negative, core_greps, track_check x2,
bot_race, item_net, bump, net_stress (passed first time, no rerun needed), trace capture, trace compare vs golden).
commands.test rerun (commands_test2.txt): still aborts on the tools/legacy_test_bake.gd parse error (story 008's file, unchanged since 04:47).

011 machine free
