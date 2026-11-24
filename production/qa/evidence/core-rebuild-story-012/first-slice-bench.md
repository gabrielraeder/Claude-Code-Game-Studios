# First-slice budget: 12 KartBody + DriveState through RaceSim vs 0.3 ms

Story 012 (core-rebuild). Observations only; the verdict belongs to the owner and `/story-done`.

## Setup

| Item | Value |
|---|---|
| Machine | AMD Ryzen 7 7800X3D (8 cores, 16 threads), 31.1 GB RAM, Windows 11 Pro 10.0.26200 |
| Engine | Godot 4.8-beta3 official (`C:/Godot/Godot_v4.8-beta3_win64_console.exe`, `--headless`) |
| Primary build | the `bench` DLL (release flags, `tools/build_native.sh --bench`) swapped over the debug name, restored afterwards (`--restore`, then `--check` PASS). The DLL binds no `debug_*` seams. The Godot binary is the beta3 editor build. |
| Second build (upper bound) | the `template_debug` DLL (seams bound), same Godot binary |
| Native sources | hash `SH 19764536...` (`runs/bench-restore.txt`) |
| Mesh | story 007's `tools/bench_track_fixture.gd`, 48,006 ground triangles, figure-eight, 1200 m |
| Karts | 12 local slots, armored cart (core fork), core `KartPhysicsConfig` and `SurfaceSet`, one shared `CollisionQuery` |
| Run | 1 lap = 30 segments x 150 ticks = 4,500 timed ticks, after 150 untimed warm-up ticks; real time at 60 Hz from `_physics_process` of a Hook node in the running tree |
| Timer | `Time.get_ticks_usec()` around the eight bound stage calls (whole tick, includes the GDScript call cost); `RaceSim.stage_usec()` per stage; `RaceSim.collision_usec()` for the CollisionQuery time inside `step_bodies` |

Commands:

```
bash tools/build_native.sh --bench
bash tools/bench_first_slice.sh production/qa/evidence/core-rebuild-story-012/runs bench-dll 3
bash tools/build_native.sh --restore && bash tools/build_native.sh --check
# upper bound on the debug DLL
bash tools/bench_first_slice.sh production/qa/evidence/core-rebuild-story-012/runs debug-dll 3
```

Raw runs: `runs/bench-dll-{1,2,3}.txt|.log`, `runs/debug-dll-{1,2,3}.txt|.log`, aggregates `runs/*-aggregate.txt`.
Helper: `run_bench_dll.sh` (waits for a quiet machine, swaps, runs, always restores).

## Result: bench DLL (primary), 3 runs

| Measure (us per tick) | median of the 3 runs' medians | median of the 3 runs' p95 | runs' p95 | worst tick of any run |
|---|---|---|---|---|
| **Whole tick (8 calls)** | **51.0** | **57.0** | 57, 56, 57 | 128 |
| Collision (inside step_bodies) | 41.4 | 46.4 | 46.4, 45.8, 46.7 | 113.4 |
| step_bodies (stage 4, includes collision) | 46.6 | 51.8 | 51.8, 51.2, 52.3 | 120.6 |
| step_bodies minus collision | 5.1 | 5.7 | | |
| step_drive (stage 3) | 1.3 | 1.4 | | 14.7 |
| begin_tick | 0.1 | 0.1 | | 6.0 |
| apply_events / set_remote / step_contact / step_progress_items_hazards | <= 0.1 | 0.1 | | 12.1 (one apply_events outlier) |
| end_tick | 0.3 | 0.3 | | 4.4 |

p95 of the whole tick is 57 us = 0.057 ms against the 0.3 ms budget (19 %); collision p95 is 46 us = 0.046 ms against its own 0.3 ms (ADR-0002), so collision stays inside its budget. Per kart the whole tick is about 4.3 us at p95.

## Debug DLL (upper bound), 3 runs

Whole tick: median of medians 46.0, median of p95 57.0 (runs 55, 57, 57); collision p95 45.0, 46.8, 45.9; step_bodies p95 about 51.6; worst tick 207 us. Practically the same as the bench DLL on this machine (the template_debug build here is not far from the release flags in this loop; the difference is inside the run-to-run noise).

## Checks inside the run

- Grounded: `RaceSim.slot_grounded()` of all 12 karts checked after every tick of every run: **0 airborne kart-ticks** in all 6 runs (`GROUNDED airborne_kart_ticks=0 ok`).
- Kart 0 reached 25.81 m/s (cart top speed 26 m/s on road): the drive stage and the speed law really ran.
- Karts are re-placed at the start of each 150-tick segment (own call, below); `place()` is outside the timed window.

## Decision on a miss

Not triggered: p95 57 us <= 300 us. No profiler run was needed and no technical-director decision is required before story 013.

## Caveats (read before trusting the number)

- **The route is not a closed-loop lap.** Steering is story 016 (yaw is 0) and walls are story 013, so karts drive straight along 40 m chords of the track and are re-placed on their lanes every segment; the lap is the track length in segments. Speed restarts from 0 at each re-place, so karts reach about 26 m/s in each segment. The rays, the mesh traversal, the speed law and the spring all run as in a lap, but no wall sweep, air, landing or contact exists yet (this is the early warning the story asks for).
- The collision stage is measured by two clock reads per body step (about 25 ns each), which are inside the stage-4 and whole-tick times too.
- Machine: a fast 8-core with a large cache; the owner's PC is this machine. Other agents' Godot processes were kept off during the timed runs (the script refuses to start while one is open).
- Story 024 re-measures with walls, air and contact.
