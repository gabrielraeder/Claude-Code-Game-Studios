# Story 068: RaceSim skeleton: stages, buffers, stage timers, slot roles

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Logic
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-03

## Context

**GDD**: N/A (tick boundary; no GDD system of its own). It carries the tick order of `design/gdd/kart-physics.md` through ADR-0003 §4.
**Requirement**: ADR-0007 Migration Plan step 3; ADR-0007 §3 (stage table, slot roles, race flow calls, double buffers and caller contract, inputs and rules, stage timing); ADR-0007 Validation Criteria (heap flat over 600 `RaceSim` ticks; stage out of order refused; static grep)
**Roadmap step**: `architecture.md` Phase A Sequencing, before step 3 (ADR-0007 Ordering Note: the `RaceSim` skeleton comes before story 009 and story 012). The sequencing table gains this row through the ADR-0007 §12 amendment, which has not been made yet. Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0007: Native Simulation Core (C++ via GDExtension) (Accepted); tick order from ADR-0003 §4 and ADR-0006 (Accepted)
**ADR Decision Summary**: One C++17 GDExtension, `dogworks_core`, owns everything that runs per tick in the simulation. The native `RaceSim` owns all simulation state and runs eight stage calls per tick, in ADR-0003 §4 order, refusing any call out of order in debug and release builds. The GDScript composition root does the network I/O between the calls but owns no state. Outputs (snapshots, progress, the event pair and stage timers) are double-buffered packed arrays, A on even ticks and B on odd, so a held array is a never-corrupted copy-on-write snapshot. Slot roles (local, bot, remote) are fixed at setup; `place` and `hold` run between ticks only. `RaceSim` is built by the bound static `create(setup_packed)` factory, and every bound method guards on a `built` flag.

**ADR Version**: ADR-0007 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: Packed arrays are copy-on-write: a returned array is a reference-counted alias, and C++ writing through `ptrw()` while GDScript holds it detaches it (the holder keeps the old data and native pays a full copy). A packed argument that C++ writes through `ptrw()` also detaches, so there are no output-parameter packed arrays. GDExtension class constants are integer-only, so `SIM_DT` is a C++ `constexpr` and `begin_tick` takes the tick number, not a time. `OBJECT_COUNT` cannot see packed arrays; measure the heap with `OS.get_static_memory_usage()` or a native allocation counter. Each crossing costs about 0.2 µs (spike).

---

## Acceptance Criteria

*Each criterion cites its source (ADR-0007 section, Verification Required n, or Validation Criteria).*

- [ ] **Factory and setup.** `RaceSim.create(setup_packed)` and `RaceSim.validate_packed(setup_packed) -> String` call the same C++ validation function; `create` returns null on failure. The setup data carries the schema version, slot count, `slot_roles`, per-consumer seeds and the event capacity, and a missing or wrong-typed key is refused with the key's name (a negative test per key). `.new()` gives an unbuilt object whose every bound method refuses with `ERR_FAIL_COND`, with a test per bound method. All buffers are sized in `create()` (ADR-0007 §3 Slot roles; §4 Construction pattern, `RaceSim.create`; §2).
- [ ] **The eight stages, as bound.** `begin_tick(tick: int)`, `apply_events(headers: PackedInt32Array, payload: PackedFloat32Array)`, `step_drive(driver_input_packed: PackedFloat32Array)`, `step_bodies()`, `set_remote(remote_snaps_packed: PackedFloat32Array, contact_eligible_mask: int)`, `step_contact()`, `step_progress_items_hazards()` and `end_tick()` are bound with exactly the §3 signatures. `begin_tick` computes `t = tick * SIM_DT` in native code from `constexpr double SIM_DT = 1.0 / SIM_HZ`. Stage bodies are empty hooks with a doc comment naming the stories that fill them (ADR-0007 §3 stage table; §4 `SIM_DT`; Key Interfaces "binding"; Migration Plan step 3).
- [ ] **Order asserted.** A stage called out of order is refused with `ERR_FAIL` in both the debug and the release DLL, and the simulation state is unchanged by the refused call. There is one negative test per stage, and the release-DLL case is shown by one recorded run on the release build (ADR-0007 §3 "cannot reorder the stages"; §4 Errors "not debug-only"; Validation Criteria "A stage called out of order is refused (negative test per stage)").
- [ ] **Slot roles.** `slot_roles` is fixed at `create()` and has no setter. `step_drive` takes exactly one row per local slot, in slot order, and refuses a wrong row count or width. Bot slots are marked for native decisions (empty hook). Remote slots have no body. `set_remote` copies the remote poses into native structs and keeps no reference to the array. A remote slot is contact-eligible only when its bit is set in `contact_eligible_mask`, which a test reads back through a debug accessor or the end-of-tick snapshot (ADR-0007 §3 Slot roles; Inputs and rules).
- [ ] **Race flow calls.** `place(slot, pose_packed)` and `hold(slot_mask: int)` are accepted only between `end_tick()` and the next `begin_tick()`, and refused inside a tick (negative tests). `place` marks that slot's snapshot `teleported`. A `hold` mask is applied at the next `begin_tick`: held slots skip body integration, while their driver rows still reach the `DriveState` start-logic hook. `hold` is not the FROZEN state (ADR-0007 §3 Race flow calls).
- [ ] **Double-buffered outputs.** `snapshots() -> PackedFloat32Array`, `progress() -> PackedFloat32Array`, `stage_usec() -> PackedFloat64Array`, `event_headers() -> PackedInt32Array` and `event_payload() -> PackedFloat32Array` each come from one buffer of a pair that alternates at each `end_tick()` (consumers must not infer the buffer from the tick number; ADR-0007 section 3 amendment 2026-11-24). A test holds tick N's arrays across tick N+1 and shows them intact. Per-slot accessors (`snapshot_position(slot)`, `snapshot_basis(slot)` and the rest the layout needs) return one kart's values without reading the whole array (ADR-0007 §3 "Outputs are double-buffered in C++").
- [ ] **Event pair and overflow** (cleared before the tick that writes it). Event capacity is fixed at setup; `event_count() -> int` gives the rows used. On overflow the extra events are dropped and `events_overflowed() -> bool` stays set until the next `end_tick()`, shown by a test that fills past capacity. The event buffer is cleared before the tick that writes it (at `begin_tick`, on the buffer tick N-2 published), not in `end_tick` (ADR-0007 §3 "Events are a pair"; stage 8, amended 2026-11-24).
- [ ] **Stage timers.** `stage_usec()` returns one element per stage call (8) for the last tick, recorded by native timers into a preallocated array, always on, double-buffered, and closed in `end_tick()`. Reading it allocates nothing in the tick (ADR-0007 §3 Stage timing).
- [ ] **Caller contract.** C++ reads input arrays through `ptr()` and never stores them as members. No bound method writes through a packed argument. The caller contract (refresh each tick, never write through a returned array, never pass one back in) is written in the bound methods' docs (ADR-0007 §3 Caller contract; Inputs and rules).
- [ ] **Heap flat.** Over 600 `RaceSim` ticks with a caller that refreshes its references every tick, static memory (`OS.get_static_memory_usage()` or the native allocation counter) does not grow. A second run, with a consumer holding one output array for the whole run, costs one copy for that array and then stays flat (ADR-0007 Validation Criteria "Heap flat"; Verification Required 5).
- [ ] **No allocation in stage code.** The `tools/core_greps.sh` native rules from story 067 cover `native/src/race/`: no `memnew`, `new`, `*_create(` or `String`/`Variant`/`Dictionary` construction in any stage method, and no `rand()`, `<random>`, `std::random_device`, global `randf` or unordered-container iteration. Each is shown by a negative run (ADR-0007 Validation Criteria static grep; §4 Randomness; Implementation Guidelines).
- [ ] **Layouts fixed and recorded.** The exact layouts (fields per slot in `snapshots()` and `progress()`, the driver-row columns steer, throttle, brake, drift, hop and item-use, the event header row of slot, kind and payload offset, and the payload encoding per kind including `pickup` and item hit confirmations) are defined once as named C++ constants, mirrored by one GDScript layout file, and pinned by a test on each side. The layouts are recorded as an amendment to ADR-0003's Key Interfaces (ADR-0007 §3 "The exact layout is fixed by the `RaceSim` story"; Key Interfaces).

---

## Implementation Notes

- **Implementer:** `godot-gdextension-specialist` with a turn budget per run and a `STATE.md` checkpoint in `production/qa/evidence/core-rebuild-story-068/` (ADR-0007 Implementation Guidelines; Risks "An agent turn budget").
- **Starts only after story 067's budget criterion passes** (ADR-0007 Risks "Unproven projection").
- **Skeleton, not systems.** Stage bodies stay empty: drive (009, 011, 016–020), bodies (010, 013–015, 021), contact (022–023), progress, items and hazards (031–032, 051–053), bots (054). Each of those stories fills its hook. KartSnapshot fields that no system writes yet are zero and documented as such.
- **The ADR-0003 amendment** (layouts in Key Interfaces) edits an Accepted ADR. Draft it in the story and ask the owner before writing it.
- **Native class names:** `RaceSim` only, unless the layout needs more. Run the story-067 `class_name` clash check after registering.
- Tests that depend on tick order go through `RaceSim` from here on (ADR-0007 §3).
- Every native test suite calls the story-066 shared hash-check helper in `before()`.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 050: the GDScript composition root that calls the stages and does the network I/O between them.
- Stories 043–048: `NetEventCodec`, `SnapshotCodec`, `RemoteKartSet.sample_into` feeding `set_remote`.
- Story 024: determinism (same-seed trace hashes across 3 processes, debug vs release DLL) through `RaceSim`.
- Story 012: the first-slice budget through the stages.
- Any stage's simulation content (see Implementation Notes).

---

## Files

*As built (commits 1ec4cd8, 7b981fa, e6d2f97, af823b1; the close batch of 2026-12-03).*

- `native/src/race/race_sim.h`, `native/src/race/race_sim.cpp`, `native/src/race/race_layout.h` (new); `native/src/register_types.cpp` (edited)
- `src/core/race_layout.gd` (new: the GDScript layout mirror)
- `tests/unit/race/race_suite_base.gd`, `race_layout_test.gd`, `race_sim_factory_test.gd`, `race_sim_stages_test.gd`, `race_sim_buffers_test.gd` (new); `race_sim_wall_timing_test.gd` and `race_sim_drive_wiring_test.gd` (later stories; the row-to-slot tests of G1 are in the wiring suite)
- `tools/core_greps.sh`, `tools/native_negative_checks.sh` (native rules extended to `native/src/race/`)
- `docs/architecture/adr-0003-kart-physics-model.md` Key Interfaces (layout amendment, owner-approved 2026-11-22), `docs/architecture/adr-0007-native-simulation-core.md`, `.claude/rules/native-code.md`
- `docs/tech-debt-register.md` (TD-016, the release-build hook counters)
- `production/qa/evidence/core-rebuild-story-068/` (STATE.md, logs, release-DLL order run, review files, close evidence)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: automated unit tests in `tests/unit/race/`, all passing; heap and release-DLL runs retained in `production/qa/evidence/core-rebuild-story-068/`
**Status**: [x] Created
- Tests: `tests/unit/race/race_layout_test.gd`, `race_sim_factory_test.gd`, `race_sim_stages_test.gd`, `race_sim_buffers_test.gd` and the row-mapping tests in `race_sim_drive_wiring_test.gd` (support: `race_suite_base.gd`).
- Close evidence (2026-12-03): `close-race-suites-2026-12-03.txt`, `close-fix-g1-mutation-diff-2026-12-03.txt`, `close-fix-g1-mutation-build-2026-12-03.txt` and `close-fix-g1-mutation-race-2026-12-03.txt` (the swapped row-to-slot mutation, test fails), `close-fix-build-2026-12-03.txt`, `close-fix-check-2026-12-03.txt`, `close-fix-core_greps-2026-12-03.txt`, `close-fix-exit_safety-2026-12-03.txt`, `close-fix-unit-2026-12-03.txt`, `close-fix-regression-2026-12-03.txt`.
- Earlier evidence: `release-dll-order-run.log`, `release_race_probe.gd`, `regression-final.txt`, `core_greps-final.txt`, `gdunit-commands-test.log`.

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-067-native-collision-query-port.md`
- Unlocks: `production/epics/core-rebuild/story-009-core-vehicle-data-and-kart-types.md`, `production/epics/core-rebuild/story-012-first-slice-budget.md`

---

## Completion Notes
**Completed**: 2026-12-03
**Criteria**: 12/12 passing (none deferred)
**Deviations**: None open. Advisory: the test-hook counters (`drive_rows`, `start_rows`, `integrated`, `bot_decisions`) still run in release builds; logged as TD-016 (owner, 2026-12-03).
**Test Evidence**: `tests/unit/race/` (`race_layout_test.gd`, `race_sim_factory_test.gd`, `race_sim_stages_test.gd`, `race_sim_buffers_test.gd`, row-mapping tests in `race_sim_drive_wiring_test.gd`); `production/qa/evidence/core-rebuild-story-068/close-race-suites-2026-12-03.txt`, `close-fix-g1-mutation-race-2026-12-03.txt` (swapped row-to-slot mutation: the test fails), `close-fix-build-2026-12-03.txt`, `close-fix-check-2026-12-03.txt`, `close-fix-core_greps-2026-12-03.txt`, `close-fix-exit_safety-2026-12-03.txt`, `close-fix-unit-2026-12-03.txt` (628/628), `close-fix-regression-2026-12-03.txt` (10/10)
**Reviewed by**: lead-programmer (LP-CODE-REVIEW APPROVE, 2026-12-03); qa-lead QL-TEST-COVERAGE GAPS (G1 addressed)

## Calls beyond the design
- Setup is a Dictionary with keys `schema_version`, `slot_count`, `slot_roles`, `seeds`, `event_capacity`; unknown keys refused; limits 32 slots and 4,096 events per tick (`native/src/race/race_sim.cpp`, `race_layout.h`) · kept 2026-11-24
- Buffer layout (snapshot 20 values, progress 4, event kinds KNOCK=1, PICKUP=2, ITEM_HIT=3 with payloads 4, 1, 2) and the 7 named payload-field constants added in review (ADR-0003 amendment, `native/src/race/race_layout.h`, `src/core/race_layout.gd`) · kept 2026-11-24
- The two buffers alternate at each `end_tick()`; code must not infer the buffer from the tick number (`native/src/race/race_sim.cpp`) · kept 2026-11-24
- The overflow flag stays set until the end of the first tick that drops nothing (`native/src/race/race_sim.cpp`) · kept 2026-11-24
- Slot masks are by slot index; `hold` lasts until the next `hold`, including `hold(0)` (`native/src/race/race_sim.cpp`) · kept 2026-11-24
- A refused stage call leaves the tick part-way; the caller finishes or retries; no abort until story 050 decides (`native/src/race/race_sim.cpp`) · kept 2026-11-24
- `place` writes the published snapshot at once; a consumer holding the array pays one copy (`native/src/race/race_sim.cpp`) · kept 2026-11-24
- The `debug_*` hooks exist only in debug builds; a grep rule keeps them out of game code (`native/src/race/race_sim.cpp`, `tools/core_greps.sh`) · kept 2026-11-24
- `refuses()` uses an internal gdUnit4 API to clear the expected error entry (`tests/unit/race/race_suite_base.gd`) · kept 2026-11-24
- Release-DLL evidence is a plain probe script, not a gdUnit run (`production/qa/evidence/core-rebuild-story-068/release_race_probe.gd`) · kept 2026-11-24
- `unordered_*` containers are banned anywhere in `native/src`, stricter than the story asked (`tools/core_greps.sh`) · kept 2026-11-24
- `begin_tick` accepts only a tick greater than the last one, so a race restart needs a new RaceSim (`native/src/race/race_sim.cpp`, `begin_tick`) · kept 2026-12-03
- A non-finite number in a driver row or pose refuses the whole call (`native/src/race/race_sim.cpp`, `step_drive`, `place`, `set_remote`) · kept 2026-12-03
- `place`, `hold` and the contact mask refuse remote slots (`native/src/race/race_sim.cpp`, `place`, `hold`, `set_remote`) · kept 2026-12-03
- The last stage timer covers the snapshot and progress writes, not the final copy and swap (`native/src/race/race_sim.cpp`, `end_tick`) · kept 2026-12-03
