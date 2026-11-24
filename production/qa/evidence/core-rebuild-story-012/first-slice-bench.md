# First-slice budget: 12 KartBody + DriveState through RaceSim vs 0.3 ms

Story 012 (core-rebuild). Observations only; the verdict belongs to the owner and `/story-done`.

**Which numbers count.** The tables below come from `runs2/` (second round, after the review): every run printed `dll=bench`
(`DogworksCore.build_target()`), and the script refuses to run otherwise. The first round (`runs/`, debug and bench DLL, kart
start clustered, variant printed from a debug-only seam, script edited afterwards) is kept only as history: its variant is
unproven and it is a best case; do not quote it.

## Setup

| Item | Value |
|---|---|
| Machine | AMD Ryzen 7 7800X3D (8 cores, 16 threads), 31.1 GB RAM, Windows 11 Pro 10.0.26200 |
| Engine | Godot 4.8-beta3 official, headless, **the editor binary** (`editor_binary=true`, `editor_debug=true` in every header) |
| Native build | the `bench` DLL (release flags) swapped over the debug name by `tools/build_native.sh --bench`, restored afterwards (`--restore`, `--check` PASS). Sources hash `SH a6cc0f77...` (`runs2/restore.txt`). Proven per run by `dll=bench` in the summary and the log. |
| Mesh | story 007's `tools/bench_track_fixture.gd`, 48,006 ground triangles, figure-eight, 1200 m |
| Karts | 12 local slots, armored cart (core fork), core `KartPhysicsConfig` and `SurfaceSet`, one shared `CollisionQuery` |
| Run | 1 lap = 30 segments x 150 ticks = 4,500 timed ticks after 150 untimed warm-up ticks, real time at 60 Hz from `_physics_process` of a Hook node in the running tree |
| Timers | `Time.get_ticks_usec()` around the eight stage calls (whole tick, includes the GDScript call cost); `RaceSim.stage_usec()` per stage; `RaceSim.collision_usec()` for the CollisionQuery time inside `step_bodies` (KartBody `CollisionStamp`) |
| Start layouts | **spread**: kart i starts at segment i x 30 / 12 (the fair case); **cluster** (`--cluster`): all karts in the same 40 m window (the old best case) |

Commands:

```
bash tools/build_native.sh --bench
bash tools/bench_first_slice.sh production/qa/evidence/core-rebuild-story-012/runs2 spread 3
bash tools/bench_first_slice.sh production/qa/evidence/core-rebuild-story-012/runs2 cluster 3 --cluster
bash tools/build_native.sh --restore && bash tools/build_native.sh --check
```

Helper that did all of it (waits for a quiet machine, always restores): `run_bench_b.sh`. Raw runs: `runs2/{spread,cluster}-{1,2,3}.txt|.log`, aggregates `runs2/*-aggregate.txt`.

## Result: bench DLL, 3 runs each (us per tick)

| Measure | spread: median of medians | spread: median of p95 (runs) | cluster: median of medians | cluster: median of p95 (runs) |
|---|---|---|---|---|
| **Whole tick (8 calls)** | 58.0 | **72.0** (72, 69, 77) | 56.0 | **65.0** (64, 65, 67) |
| Collision (inside step_bodies) | 48.5 | 60.9 (60.9, 57.8, 64.6) | 46.1 | 54.2 (53.0, 54.2, 55.8) |
| step_bodies (stage 4, includes collision) | 54.0 | 67.2 | 51.6 | 60.2 |
| step_bodies minus collision | 5.5 | 6.9 | 5.4 | 6.4 |
| step_drive | 1.2 | 1.5 | 1.1 | 1.3 |
| end_tick | 0.2 | 0.3 | 0.2 | 0.3 |
| begin_tick, apply_events, set_remote, step_contact, step_progress_items_hazards | <= 0.1 | 0.1 | <= 0.1 | 0.1 |
| Sum of the 8 native stages (per run: median, p95) | 55.3 / 69.2, 55.5 / 66.1, 56.0 / 73.9 | | 53.1 / 60.4, 52.8 / 61.8, 53.5 / 64.0 | |
| Worst tick of any run (whole tick) | 175 | | 128 | |

- Whole-tick p95 is 72 us (spread) and 65 us (cluster) against the 0.3 ms budget (24 % and 22 %). Collision p95 is 61 us and 54 us, inside its own 0.3 ms (ADR-0002). The whole tick minus the sum of the native stages (about 2 to 4 us) is the GDScript-to-native call cost of the eight calls.
- Spreading the karts costs about 10 % (a colder cache and different triangles per kart), as the review expected; both layouts are far below the budget.
- **0 airborne kart-ticks** in all six runs (`GROUNDED airborne_kart_ticks=0 ok`); kart 0 reaches about 25.8 m/s per segment.

## Decision on a miss

Not triggered: p95 72 us <= 300 us in the worst layout. No profiler run was needed and no technical-director decision is required before story 013.

## Caveats (read before trusting the number)

- **The route is not a closed-loop lap.** Steering is story 016 (yaw is 0) and walls were not wired when this was first written, so karts drive straight along 40 m chords of the track and are re-placed on their lanes every segment; speed restarts from 0 at each re-place. Rays, mesh traversal, the speed law and the spring all run as in a lap; air, landing and contact do not exist yet.
- The Godot binary is the editor build in both layouts (headless); only the native DLL is release-flag. The export-template number will be lower or equal.
- `collision_usec` is two clock reads per stamped query call (about 25 ns each); they are inside the stage-4 and whole-tick times too. Story 013 added the wall sweeps to the same stamp.
- Other agents' Godot processes were kept off during the timed runs (the script refuses to start while one is open).
- Story 024 re-measures with walls, air and contact.
