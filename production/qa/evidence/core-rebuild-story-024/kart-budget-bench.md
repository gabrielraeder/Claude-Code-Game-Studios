# Kart budget: 12 karts, every feature on, debug DLL (story 024, Kart Physics AC-28)

Core-rebuild story 024. Observations only; the verdict belongs to the owner and `/story-done`.

Budgets (`architecture.md` Performance Budgets, p95 per tick, host, 12 karts): **kart physics and driving 0.3 ms** (here: `step_drive` +
`step_bodies`, the RaceSim stages that run `drive()` and the 12 bodies), **kart-vs-kart contact 0.2 ms** (`step_contact`). The debug DLL
is the accepted upper bound until 4.8 export templates exist (story text; story 012 measured the release-flag bench DLL instead).

## Setup

| Item | Value |
|---|---|
| Machine | the owner's PC: AMD Ryzen 7 7800X3D, Windows 11 Pro 10.0.26200 (same machine as story 012's report) |
| Engine | Godot 4.8-beta3 official, headless, the editor binary (`editor_binary=true`, `editor_debug=true` in every header) |
| Native build | the **debug** DLL (`DogworksCore.build_target()` = `debug`); every run printed `dll=debug`, and `tools/bench_first_slice.sh` refuses a run that does not (`REQUIRE_DLL=debug`). `tools/build_native.sh --check` passed before the runs (`bench/pre_check.txt`). |
| Lock | all six runs inside one hold of the shared Godot lock (02:51 to 03:04, 2026-12-05), so no other agent's Godot run competed; the script also refuses to start while any Godot process is open |
| Mesh | story 007's `tools/bench_track_fixture.gd`: 48,006 ground triangles, banked figure eight, 1200 m, walls both sides, grass / sand strips, trick ramp at 960 m; plus 6 spinning platform discs (`add_platform_discs`, one every 200 m at lateral -4.5 m, radius 3 m) |
| Karts | 12 local slots (driven; bots have no decisions before story 054, so a driven kart is the heavier case), the cart (core fork), core `KartPhysicsConfig`, `SurfaceSet`, `WallAttrSet` |
| Features (`--full`) | contact: kart i on lane -8.25 + 1.5 i m, neighbours 1.5 m apart (inside the 1.7 m contact reach); surfaces: lanes past 7 m are grass / sand; walls: steering is live (story 016), steering karts reach the walls; air: the middle lanes run over the ramp; platforms: karts placed over a disc start on it; drift: karts 0, 4, 8 hold drift on the throttle row |
| Broadphase | progress distance is not wired before story 050, so every kart has the same key and every pair is a broadphase candidate (66 pairs): the worst case for the contact stage |
| Run | 1 lap = 30 segments x 150 ticks = 4,500 timed ticks after 150 warm-up ticks, at 60 Hz from `_physics_process` of a Hook node in the running tree; karts re-placed every 40 m as in story 012 |
| Layouts | **spread**: pair p starts at segment 5p; **cluster**: all twelve side by side in one segment |
| Timers | `RaceSim.stage_usec()` per stage; `collision_usec()` for the CollisionQuery time inside `step_bodies` |

Commands (inside `run2.sh`, one lock hold):

```
bash tools/build_native.sh --check
REQUIRE_DLL=debug bash tools/bench_first_slice.sh production/qa/evidence/core-rebuild-story-024/bench full-spread 3 --full
REQUIRE_DLL=debug bash tools/bench_first_slice.sh production/qa/evidence/core-rebuild-story-024/bench full-cluster 3 --full --cluster
```

Raw runs: `bench/full-{spread,cluster}-{1,2,3}.txt|.log`; aggregates `bench/full-{spread,cluster}-aggregate.txt`.

## Result: debug DLL, 3 runs per layout (microseconds per tick)

| Measure | spread p50 (median of runs) | spread p95 (runs) | spread max (runs) | cluster p50 | cluster p95 (runs) | cluster max (runs) | Budget p95 |
|---|---|---|---|---|---|---|---|
| **Body + drive()** (`step_drive` + `step_bodies`, collision included) | 61.2 | **85.7** (81.7, 97.0, 85.7) | 595.3, 440.3, 538.8 | 58.6 | **79.1** (79.1, 82.4, 78.8) | 617.9, 613.0, 142.5 | **300** |
| Body + drive() without the collision queries | 8.4 | 11.5 (10.9, 13.9, 11.5) | 98.7, 47.1, 267.7 | 8.6 | 10.6 (10.6, 11.4, 10.1) | 175.4, 146.6, 26.7 | |
| **Contact** (`step_contact`) | 2.1 | **2.9** (2.7, 3.1, 2.9) | 166.9, 22.7, 16.6 | 4.5 | **5.4** (5.4, 5.6, 5.3) | 17.7, 15.1, 16.9 | **200** |
| Collision queries inside `step_bodies` (own 0.3 ms row) | 52.6 | 75.1 | 569.2, 431.3, 530.3 | 50.0 | 69.4 | 442.5, 466.4, 122.7 | 300 |
| `step_drive` alone | 1.7 | 2.2 | | 1.7 | 2.1 | | |
| Whole tick (8 calls from GDScript) | 67.0 | 92.0 (88, 107, 92) | 612, 447, 545 | 67.0 | 87.0 (87, 92, 87) | 644, 625, 159 | (2.0 ms whole sim) |

- Body + drive() p95 is 86 us (spread) and 79 us (cluster) against 300 us: 29 % and 26 % of the budget, on the debug DLL.
- Contact p95 is 2.9 us (spread) and 5.4 us (cluster, every kart touching its neighbours) against 200 us: under 3 %.
- The max column is single ticks (a few in 4,500); the worst body + drive tick of any run is 618 us, a cold or pre-empted tick with
  most of it in the collision queries. p99 stays under 125 us in every run (raw files).

## Features seen (kart-ticks over the 4,500 timed ticks x 12 karts = 54,000; `FEATURES` line, identical in the three runs of a layout)

| Layout | bumped (speed loss) | knock > 0 | wall touch or impact | grass / sand | airborne | landings | karts started on a disc |
|---|---|---|---|---|---|---|---|
| spread | 1,242 | 33,652 | 1,359 | 24,855 | 79 | 3 | 24 |
| cluster | 2,200 | 50,267 | 1,612 | 23,327 | 83 | 3 | 24 |

The three runs of each layout give the same feature counts (the sim is deterministic; only the timings vary). No mover
depenetration happened (karts start on the discs and drive off them; none is shoved by one).

## Caveats

- Debug DLL in the editor binary: a release export will be lower or equal (story 012 measured 72 us whole-tick p95 with the bench DLL
  and fewer features).
- The route is story 012's: straight-ish segments with re-placement every 40 m, not a closed-loop lap (steering exists now, but the
  scripted rows are not a driver). Bots are driven local karts. The broadphase is the all-pairs worst case until story 050 wires
  progress distance.
- Platforms: 6 discs on the course; the course data of a real track decides how many exist.
