# Story 012 LP-CODE-REVIEW and test pass (2026-11-24): CONCERNS

The wiring follows both contracts and the stage order. It allocates nothing per tick, it is deterministic, and ownership and hot-reload release look safe.

## Must fix before close
- **F1. Bench evidence.** The retained logs printed `dll=release flags` and `dll=debug`, but the committed script was edited after the runs (a `debug_` literal was removed) and prints neither. So nothing proves the bench runs loaded the release-flag DLL. The debug and bench numbers are statistically identical (p95 57 vs 57).
  - Fix: print the loaded variant without a literal `debug_`, for example a bound `RaceSim.build_variant()` or `DogworksCore.build_target()`.
  - Then re-run the 3 bench-DLL runs and keep the output.
  - Until then, `first-slice-bench.md` says the variant is not proven and the numbers are a template_debug upper bound.
- **F2. Bench validity.** All 12 karts sit in the same 40 m window, so the cache is warm and contention is clustered: a best case.
  - Fix: spread the karts, starting kart i at segment i*30/12. Re-run and report both runs.
  - Otherwise state the caveat in the report.

## Minor
- **F3.** `collision_usec` times ground rays only. Story 013 must add its sweep and push-out query calls to it, ideally through an RAII stamp helper.
- **F4.** A query disposed before the sim is not covered. Document it and add a test that the tick is refused or harmless.
- **F5.** `place()` duplicates `KartBody::place`'s refusal logic. Expose `KartBody::place_problem` and call it from both.

## Test gaps
- **T1.** Stale surface id, one tick old: a two-surface seam test.
- **T2.** Wrong slot's body: two slots on different surfaces must settle at different speeds.
- **T3.** `up` not copied: slope or tilted case.
- **T4.** Airborne drive gives grip 0. Mutation: always grounded.
- **T5.** Run the `set_snapshot` removal mutation once.
- **T6.** Unknown surface counter through RaceSim, and `reset` in `place()` keeps it.
- **T7.** Determinism golden hash, not only run versus run.
- **T8.** The collision stamp must be strictly less than stage 4 with more than one kart.
- **T9.** Query disposed before the sim.
- **T10.** Hot-reload release with live bodies (`native_exit_safety` with a body-built RaceSim).
- **T11.** The seam tests return silently on the release DLL. Make them report a skip instead.
- **T12.** Setup validation:
  - a bad config;
  - `slot_vehicles` that is not an Array;
  - `slot_count` 32;
  - a remote slot with a non-null vehicle.
- **T13.** The bench script has no test. Its retained logs must come from the committed version.

# Engine check (2026-11-24): 1 defect, 11 advisories
- **D1. The bench never checks which DLL is loaded.** The `editor=` label comes from `OS.is_debug_build()` and describes the Godot binary, not the DLL.
  - Fix: read `DogworksCore.build_target()`, print it in the header and on `VERDICT_INPUTS`, and `quit(2)` unless it reads "bench". Add `--allow-any-dll` for smoke runs. `bench_first_slice.sh` should grep each log for `dll=bench`.
- **A1.** The `race_sim.h` doc says RaceSim owns no server objects, which is stale. Add a comment in `register_types.cpp` that `RaceSim::release_all` must stay before the `g_servers_alive` clear.
- **A2.** A query disposed early floods the log every tick. Check `with_bodies && !query->is_built()` once in `step_bodies` or `begin_tick`, and refuse the stage once.
- **A3.** A freed, non-RefCounted `query` may slip through the `Object` cast. Resolve it through the instance ID with `ObjectDB::get_instance`.
- **A4.** Document that `slot_vehicles` must be an untyped Array.
- **A6.** Share one `now_usec()` in a `core/` header.
- **A7.**
  - Optionally `#ifdef` the `debug_*` bodies too.
  - The test early-returns count as passed on the release DLL. Use gdUnit4 `do_skip`/`skip_reason` instead.
- **A8.** The held-slot test must also check that `EV_TELEPORTED` is not cleared.
- **A9.** The `collision_usec() > 0` assertion is timing-based. Keep only the upper bound, or assert `>= 0`.
- **A10.** In the bench:
  - Report the sum of the native stages next to the whole tick.
  - Assert `physics_ticks_per_second == sim_hz()`.
  - Record that the binary is the editor build.
