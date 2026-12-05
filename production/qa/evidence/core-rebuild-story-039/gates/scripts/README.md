# Story 039 gate scripts (2026-12-05)

- `gates2.sh`: every gate on HEAD into `gates/` (parse, build_native --check, core_greps, native_exit_safety,
  full tests/unit, tests/integration/pipeline, regression.sh, the fixture run and the mutation pass). It ran
  `runfix2.sh` (superseded: `../fixture_import/README.md`).
- `runfix3.sh` -> `runfix4.sh`: the fixture run that counts, `../fixture_import_v4/` (run by hand after gates2.sh,
  same HEAD). Adds the passing test_track (`make_pass_glb.gd.txt`), the NV-10 phases (`deps_read.gd.txt`,
  `pck_read.gd.txt`, the selective export) and the explicit expectation (`expect.py`).
- `mutate2.py`: 24 mutants, lock first, file restored byte for byte before the lock is released.
- `dev_run.sh`: the dev run of tests/unit/pipeline (`../../dev/unit_pipeline_fix_dev.txt`).
- `.gd.txt` files are the helper SceneTree scripts, renamed so the project does not load them.
