# Story 027 gates

Each file is headed with `git rev-parse HEAD` and `git status --short src tests tools native` at the time of the run
(other agents' work in progress shows there too; this story's own change is `tools/drive_test/drive_test.gd`).
All runs inside the shared Godot lock, gdUnit on port 24690.

## Run 1 (`gates/0*.txt`, HEAD 8358aa67; drive_test.gd with the snapshot-only rewrite and the largest-triangle picker)

| Gate | File | Result |
|---|---|---|
| Parse (drive_test.gd, drive_test_scene_test.gd) | `01-parse.txt` | ok, rc 0 |
| `tools/core_greps.sh` | `02-core_greps.txt` | rc 0 (the story 068 "debug_ seams" rule passes: no RaceSim test seam in tools/) |
| `tools/build_native.sh --check` | `03-build_native_check.txt` | CHECK PASS |
| Full gdUnit `tests/unit --continue` | `04-unit_full.txt` | 1515 test cases, 0 errors, 0 failures |
| New suite `tests/integration/drive_test` | `05-drive_test.txt` | 3/3 PASS |
| `PORT=24690 tools/regression.sh gates/regression` | `06-regression.txt`, `regression/` | RESULT PASS (11/11 checks), warnings=0, incl. core_greps, native_negative and trace compare vs golden; no flake rerun needed. Git status and the DLL sha256 before and after are in the file (unchanged; no native source touched, so the golden hash 49451054... cannot change). |

## Run 2 (`gates/final/`, the final drive_test.gd: walkable-face picker and the raised surface-shot camera)

Only drive_test.gd changed after run 1 (tool code; nothing under src/, native/ or tests/unit), so the full unit suite and
regression were not repeated.

| Gate | File | Result |
|---|---|---|
| Parse (drive_test.gd) | `final/01-parse.txt` | ok |
| `tools/core_greps.sh` | `final/02-core_greps.txt` | rc 0, 34 PASS, 0 FAIL |
| New suite `tests/integration/drive_test` | `final/05-drive_test.txt` | 3/3 PASS, rc 0 |
