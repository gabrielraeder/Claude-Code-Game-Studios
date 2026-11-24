# Snapshot layout amendment applied (story 010), 2026-11-24

Spec: `proposed-layout-amendment.md` (owner approved 2026-11-24; sub-choice: `SNAP_FLAGS` kept as approved, `SNAP_EVENTS` carries the full event set).

## What changed

| Where | Change |
|---|---|
| `native/src/race/race_layout.h` | `SNAP_STRIDE` 20 -> 22, `SNAP_SURFACE` = 20, `SNAP_EVENTS` = 21, `SNAP_TICK` stays 19; `static_assert`s now `SNAP_EVENTS + 1 == SNAP_STRIDE`, `SNAP_SURFACE == SNAP_TICK + 1`, `SNAP_EVENTS == SNAP_SURFACE + 1` |
| `native/src/race/race_sim.cpp` and `.h` | `SlotState` holds `surface` and `events` floats; `take_body_row` reads them from the body row; `write_snapshot_row` publishes them; `SNAP_SURFACE` and `SNAP_EVENTS` bound as constants on `RaceSim` |
| `native/src/kart/kart_body.cpp` and `.h` | `write_row` writes `(float)surface_id` and `(float)events` as fields 20 and 21 |
| `src/core/race_layout.gd` | mirror: `SNAP_STRIDE` 22, `SNAP_SURFACE`, `SNAP_EVENTS` |
| `tests/unit/race/race_layout_test.gd`, `tests/unit/kart/kart_types_and_pack_native_test.gd` | pins updated; the fields-fill-the-stride test now lists 10 fields |
| `tests/unit/kart/kart_body_ground_test.gd` | two new tests: surface id of two surfaces in the row; takeoff bit in the row and cleared on the next tick, same as the accessor |
| `tests/unit/race/race_sim_drive_wiring_test.gd` | new test: published row carries the grass surface id and the takeoff bit, the next tick clears it; golden hash re-pinned |
| `docs/architecture/adr-0003-kart-physics-model.md` | dated amendment note (2026-11-24, owner approved) after the story-068 amendment; the table row updated |

Consumers checked (grep for `SNAP_STRIDE`, `SNAP_`, `RaceLayout`, hard-coded 20 near snapshots): `tools/bench_first_slice.gd`, `tools/race_sim_exit_probe.gd`,
`tools/bench_collision.gd` use the constants or do not read rows; every test indexes by `RaceLayout.SNAP_*` and `SNAP_STRIDE`. No consumer hard-coded 20
except the two pins above. `REMOTE_STRIDE` (16) and `set_remote` are unchanged (remote slots publish 0 in both new fields).

## Proof: the first 20 fields of every row are bit-identical to the old run

One-off comparison (script kept in the scratchpad, output in `layout-amendment-old-run.txt` and `layout-amendment-compare.txt`): the scripted 4-slot,
300-tick run of `race_sim_drive_wiring_test.gd` (local, bot, remote, local; steer pattern; cart on flat road), every published `snapshots()` array
dumped before the change (stride 20, DLL of commit f0105e7) and after it (stride 22), compared as raw 4-byte patterns.

```
old: RUN stride=20 floats=24000 sha256=9db535ee3966f1f35d37d47d1323c5a9dd9577a91e07da16fb2ddfde1373d437
new: RUN stride=22 floats=26400 sha256=e657fbd792faedb0c509a4bb2fb176802cadc609f7bf4f66c6ace4d89055ee28
COMPARE old_rows=1200 new_rows=1200 old_stride=20 new_stride=22 fields_compared=24000 bit_mismatches=0 IDENTICAL
```

The old script reproduced story 013's and phase B's golden `9db535ee...`, so the one-off run is the same run as the test's. The new golden
`GOLDEN_RUN_SHA256` in `race_sim_drive_wiring_test.gd` is `e657fbd7...` (the hash changes only because the row grew). In this run every row has surface 0 and
events 0 (flat road, no takeoff), so the two new fields add zeros here; the new tests cover non-zero values.

## Runs after the change

- `build_native.sh` build and `--check`: PASS (`layout-amendment-build.txt`, `layout-amendment-check.txt`).
- `tests/unit`: 600 of 600 pass (`layout-amendment-unit.txt`).
- `core_greps`, native exit safety, the 10-check regression: see the lines appended below.

- `core_greps`: PASS, no FAIL line (`layout-amendment-core_greps.txt`).
- Native exit safety: all 5 runs PASS (`layout-amendment-native_exit.txt`).
- 10-check regression, port 24690: `RESULT PASS (10/10 checks) warnings=0` (`layout-amendment-regression.txt`, folder `layout-amendment-regression/`).
- Choices not in the spec: `RaceSim` owns the two fields in `SlotState` (copied from the body row each body step; a remote slot, a held slot's untouched row and a body-less sim publish 0 or the last stepped row); `KartBody::write_row` still writes its own flags field, which `RaceSim` overrides as before; the golden hash is a same-machine golden.
