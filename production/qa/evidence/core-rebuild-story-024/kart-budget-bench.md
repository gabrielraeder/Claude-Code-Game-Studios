# Kart budget: 12 karts, every feature on, debug DLL (story 024, Kart Physics AC-28)

Core-rebuild story 024. Observations only; the verdict belongs to the owner and `/story-done`. Numbers from the 2026-12-05 revise
rerun (`revise_bench/`); the first pass (`bench/`) is kept and summarised at the end.

Budgets (`architecture.md` Performance Budgets, p95 per tick, host, 12 karts): **kart physics and driving 0.3 ms** (here: `step_drive` +
`step_bodies`, the RaceSim stages that run `drive()` and the 12 bodies), **kart-vs-kart contact 0.2 ms** (`step_contact`). The debug DLL
is the accepted upper bound until 4.8 export templates exist (story text; story 012 measured the release-flag bench DLL instead).

## Setup

| Item | Value |
|---|---|
| Machine | the owner's PC: AMD Ryzen 7 7800X3D, Windows 11 Pro 10.0.26200 (`revise_cpu.txt`; same machine as story 012's report) |
| Engine | Godot 4.8-beta3 official, headless, the editor binary (`editor_binary=true`, `editor_debug=true` in every header) |
| Native build | the **debug** DLL (`DogworksCore.build_target()` = `debug`); every run printed `dll=debug`, and `tools/bench_first_slice.sh` refuses a run that does not (`REQUIRE_DLL=debug`). `tools/build_native.sh --check` passed at the start of the lock hold (`revise_check.txt`). |
| Lock | all six runs inside one hold of the shared Godot lock (05:57 to 06:29, 2026-12-05, `revise_codes.txt`), so no other agent's Godot run competed; the script also refuses to start while any Godot process is open |
| Mesh | story 007's `tools/bench_track_fixture.gd`: 48,006 ground triangles, banked figure eight, 1200 m, walls both sides, grass / sand strips, trick ramp at 960 m; plus 6 spinning platform discs (`add_platform_discs`, one every 200 m at lateral -4.5 m, radius 3 m) and 6 sweeper boxes (`add_sweepers`, at 80 m + every 200 m, sliding across +-6 m in 3 s each way): 12 movers |
| Karts | 12 local slots (driven; bots have no decisions before story 054, so a driven kart is the heavier case), the cart (core fork), core `KartPhysicsConfig`, `SurfaceSet`, `WallAttrSet` |
| Features (`--full`) | contact: kart i on lane -8.25 + 1.5 i m, neighbours 1.5 m apart (inside the 1.7 m contact reach); surfaces: lanes past 7 m are grass / sand; walls: steering karts reach the walls; air: the middle lanes run over the ramp; platforms: karts placed over a disc start on it; mover pushes: the sweepers push the karts in their path; drift: karts 2, 6, 10 drive straight, press drift at tick 60 of a segment and hold it, steering, to tick 148 (the release fires the tier-1 drift boost the counter reads) |
| Feature check | the run exits 4 and names the counter when any of bumped, wall, offroad, landed, mover_depen, airborne, disc_starts, drift reads 0 over the timed ticks; all six runs exited 0 |
| Broadphase | progress distance is not wired before story 050, so every kart has the same key and every pair is a broadphase candidate (66 pairs): the worst case for the contact stage |
| Run | 1 lap = 30 segments x 150 ticks = 4,500 timed ticks after 150 warm-up ticks, at 60 Hz from `_physics_process` of a Hook node in the running tree; karts re-placed every 40 m as in story 012 |
| Layouts | **spread**: pair p starts at segment 5p; **cluster**: all twelve side by side in one segment |
| Timers | `RaceSim.stage_usec()` per stage; `collision_usec()` for the CollisionQuery time inside `step_bodies` |

Commands (inside `revise.sh`, one lock hold):

```
bash tools/build_native.sh --check
REQUIRE_DLL=debug bash tools/bench_first_slice.sh production/qa/evidence/core-rebuild-story-024/revise_bench spread 3 --full
REQUIRE_DLL=debug bash tools/bench_first_slice.sh production/qa/evidence/core-rebuild-story-024/revise_bench cluster 3 --full --cluster
```

Raw runs: `revise_bench/{spread,cluster}-{1,2,3}.txt|.log`; aggregates `revise_bench/{spread,cluster}-aggregate.txt`.

## Result: debug DLL, 3 runs per layout (microseconds per tick)

p50 and p95 are the median across the three runs; the p99 and max columns list each run. Ratio = the worst run's max / 300 us.

| Measure | spread p50 | spread p95 | spread p99 (runs) | spread max (runs) | cluster p50 | cluster p95 | cluster p99 (runs) | cluster max (runs) | Budget p95 |
|---|---|---|---|---|---|---|---|---|---|
| **Body + drive()** (`step_drive` + `step_bodies`, collision included) | 62.2 | **82.6** | 93.3, 93.7, 96.2 | 248.8, 252.7, 532.6 | 60.6 | **80.3** | 104.3, 101.9, 101.3 | 406.2, 595.2, 270.2 | **300** |
| Body + drive(): max / 300 us | | | | 1.78 | | | | 1.98 | |
| Body + drive() without the collision queries | 8.5 | 10.1 | 13.2, 14.3, 13.3 | 48.4, 33.9, 26.4 | 8.7 | 11.3 | 15.4, 15.3, 16.5 | 42.6, 143.2, 87.3 | |
| **Body + drive(), air ticks only** (`AIR_SUBSET`: some kart airborne or landing; n = 65 of 4,500 spread, 40 of 4,500 cluster) | 68.5 | **79.4** | 106.6, 89.9, 91.5 | 106.6, 89.9, 91.5 | 63.7 | **72.4** | 74.1, 150.4, 77.0 | 74.1, 150.4, 77.0 | |
| **Contact** (`step_contact`) | 2.1 | **2.6** | 3.1, 3.2, 3.1 | 19.5, 11.0, 15.3 | 4.6 | **5.5** | 6.9, 7.8, 6.7 | 23.3, 19.2, 17.7 | **200** |
| Collision queries inside `step_bodies` (own 0.3 ms row) | 53.7 | 73.0 | 82.1, 82.0, 83.8 | 200.4, 242.3, 513.0 | 52.0 | 70.2 | 87.7, 88.6, 87.3 | 371.3, 578.4, 252.4 | 300 |
| `step_drive` alone | 1.7 | 2.0 | 3.5, 4.1, 3.1 | | 1.6 | 2.3 | 4.4, 4.1, 5.0 | | |
| Whole tick (8 calls from GDScript) | 68 | 88 | 102, 103, 104 | 282, 260, 545 | 69 | 89 | 117, 115, 115 | 629, 609, 290 | (2.0 ms whole sim) |

- Body + drive() p95 is 83 us (spread) and 80 us (cluster) against 300 us: 28 % and 27 % of the budget, on the debug DLL. p99 stays
  at or under 104 us in every run.
- Contact p95 is 2.6 us (spread) and 5.5 us (cluster, every kart touching its neighbours) against 200 us: under 3 %.
- p95 over all ticks does not bound the rare-feature ticks: the air ticks are 1.4 % (spread) and 0.9 % (cluster) of the run, under
  the 5 % that would put them inside the p95. They are timed on their own (`AIR_SUBSET`): p95 79 us and 72 us, worst single air tick
  150 us. Mover pushes, landings and drift releases are rarer still (FEATURES below) and are only inside the all-tick max.
- The max column is single ticks. The worst body + drive tick of any run is 595 us, 1.98 x the p95 budget; most of it is in the
  collision queries. The bench does not record why a single tick is slow, so the cause of these spikes is not measured.
- Iteration smoke runs before the final drift layout (one run each, `dev` runs outside the evidence) read body + drive p95 between
  113 and 137 us; the three-run rerun above did not reproduce that. The spread between single runs is a real property of this
  measurement on a desktop machine.

## Features seen (kart-ticks over the 4,500 timed ticks x 12 karts = 54,000; `FEATURES` line, identical in the three runs of a layout)

| Layout | bumped (speed loss) | knock > 0 | wall touch or impact | grass / sand | airborne | landings | mover pushes (EV_DEPEN_MOVER) | karts started on a disc | drift boost ticks (drift karts) |
|---|---|---|---|---|---|---|---|---|---|
| spread | 1,004 | 26,671 | 1,792 | 21,331 | 86 | 3 | 66 | 24 | 30 |
| cluster | 2,034 | 45,529 | 1,882 | 22,657 | 89 | 3 | 60 | 24 | 28 |

The three runs of each layout give the same feature counts (the sim is deterministic; only the timings vary). Counts cover the timed
ticks only (the warm-up segment is not counted). The drift counter reads `SNAP_BOOST > 0` on a drift kart: the snapshot carries no
drift state before TD-024 and the `debug_drive` seam is not allowed in `tools/`, so the boost that a released tier-1 drift fires is the
observable. The determinism suite checks drift directly with `debug_drive(i).is_drifting()` on the debug DLL.

## Caveats

- Debug DLL in the editor binary: no release export was measured (no 4.8 export templates yet), so the release cost is not known
  from this report. Story 012 measured 72 us whole-tick p95 with the release-flag bench DLL and fewer features.
- The route is story 012's: straight-ish segments with re-placement every 40 m, not a closed-loop lap (the scripted rows are not a
  driver). Bots are driven local karts. The broadphase is the all-pairs worst case until story 050 wires progress distance.
- Platforms and sweepers: 6 of each on the course; the course data of a real track decides how many movers exist.

## First pass (2026-12-05, `bench/`, before the revise)

Same machine and DLL, 6 discs and no sweepers, drift held from tick 0 (it never engaged), warm-up ticks counted in the air and disc
totals. Body + drive p95 85.7 us (spread) and 79.1 us (cluster); contact p95 2.9 and 5.4 us; worst body + drive tick 618 us.
