# Story 047: NetMetrics (TD-010) and NetConfig fork

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Logic
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: none (Network Session & Sync has no GDD yet; ADR-0006 is the spec)
**Requirement**: ADR-0006 Validation Criteria 6; ADR-0006 Migration Plan step 3 (`NetConfig` fields, `assets/data/core/net_config.tres`)
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025, network sub-story; ADR-0006 Migration Plan step 2). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0006: Network Snapshot for 3D (Accepted)
**ADR Decision Summary**: Protocol VERSION 10: a quantised 41-byte per-kart record batched by the host; reliable gameplay events on their own channel with an ownership check per event kind; a race config carrying track identity, mirror flag and seed, refused on a mismatch; an NTP-style clock with a min-RTT filter and slew that sets the target tick; a `RemoteKartView` that interpolates, caps extrapolation by time, snaps on a teleport epoch that survives packet loss and reports events once per consumer. `NetMetrics` leaves teleports out of the prediction error (closes TD-010).

**ADR Version**: ADR-0006 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: ENet through Godot's multiplayer peer; probes V1, V2, V3 and V5 done (`prototypes/collision-spike/out/`), V4 still to run (Validation 8). Check ENet channel and packet APIs against `docs/engine-reference/godot/` before use.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Teleports excluded.** A respawn sequence produces no prediction-error sample and one `teleports` count (ADR-0006 Validation 6; closes TD-010).
- [x] **Anomaly.** An unflagged 30 m jump produces one rate-limited `unflagged_jump` anomaly (ADR-0006 Validation 6).
- [x] **View delay.** `view_delay` equals the maximum over peers (ADR-0006 Validation 6).
- [x] **NetConfig.** The new fields, including `contact_extrapolation_max`, are added additively with defaults and `##` comments, and `assets/data/core/net_config.tres` is forked from `assets/data/net/net_config.tres` with the new values; the frozen game is unchanged (ADR-0006 Migration Plan step 3).
- [x] **Clock fields and factory.** NetConfig carries `clock_sample_window` 16, `clock_min_samples` 4, `clock_deadband` 0.002, `clock_slew_rate` 0.02, `clock_snap_threshold` 0.25, `catch_up_ticks_max` 3 and `resync_ticks` 30 (ADR-0006 §7 values); `ClockSync.from_config(cfg)` builds a ClockSync from them, and a test asserts the shipped `.tres` defaults equal these values (owner decision 2026-12-04, from story 045's review).

---

## Implementation Notes

- Additive change to shared `src/data/net_config.gd` per ADR-0001 §9.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 056: the A2 online measurement.

---

## Files

- `src/networking/net_metrics.gd` (new)
- `src/data/net_config.gd` (10 additive fields: 8 clock/catch-up/contact fields plus teleport_jump_speed and anomaly_log_interval)
- `assets/data/core/net_config.tres` (new; frozen `assets/data/net/net_config.tres` unchanged)
- `src/networking/clock_sync.gd` (`from_config`)
- `src/networking/remote_kart_view.gd` (doc header only)
- `tests/unit/networking/net_metrics_test.gd` (new, 26 tests)
- `tests/unit/networking/clock_sync_test.gd`, `tests/unit/networking/remote_kart_view_test.gd` (doc headers only)
- `docs/architecture/adr-0006-network-snapshot-3d.md` (v2.3 note)
- Evidence: `production/qa/evidence/core-rebuild-story-047/`

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/networking/net_metrics_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-046-remote-kart-view.md`
- Unlocks: `production/epics/core-rebuild/story-048-net-link-and-host-aggregation.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 5/5 passing (none deferred)
**Deviations**: Advisory: (1) owner decision 2026-12-04: `teleport_jump_speed` (120) and `anomaly_log_interval` (1.0) added as NetConfig fields (10 additive fields in all); ADR-0006 v2.3 records the built NetMetrics interface; (2) STALE counting, `forget_peer` / `flush_anomaly_log` wiring, byte counting, the CSV / `[net-summary]` port and the three unowned §7 fields (`race_ready_timeout`, `race_epoch_lead`, `max_tick_skew`) are noted on story 048; (3) the agent's first commit and its two doc edits were refused by the permission system; the owner approved them and they were made by the session (f9e1257, 55e60be); (4) the `.tres` tests read shipped files, an accepted exception to "no file I/O" because the AC is about those files; (5) closes TD-010.
**Test Evidence**: tests/unit/networking/net_metrics_test.gd (26 tests); production/qa/evidence/core-rebuild-story-047/ (revise on 71d532d: unit 1150/1150, regression 10/10, core_greps 0, golden unchanged, frozen files 0 diff; 29/29 mutants killed by their intended tests; only from_config_deadband_and_snap_swapped is killed through a debug assert). Commits f9e1257, 71d532d, 32e28b4, 55e60be.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, revised in 71d532d); qa-lead (QL-TEST-COVERAGE: GAPS, G1-G5 closed in 71d532d); engine check by godot-gdscript-specialist: no problems

## Calls beyond the design
- `record_prediction` takes a 4th `now` argument (the rate limit needs it; no clock reads in the class) · kept 2026-12-04
- `LATE_DEV_MARGIN` = 2.0 is a named constant from the ADR formula `2 × late_dev` · kept 2026-12-04
- A peer's first arrival sets its lateness average directly with deviation 0 (as frozen NetStats) · kept 2026-12-04
- `forget_peer` added so a departed peer no longer sets `view_delay` · kept 2026-12-04
- Anomaly lines go to an injected `log_line` Callable (print if none); `flush_anomaly_log` writes suppressed counts · kept 2026-12-04
- Frames counted are INTERPOLATED, HELD and EXTRAPOLATED; EMPTY, STALE and REFUSED are not · kept 2026-12-04
- Byte counting and the CSV / `[net-summary]` port deferred to story 048 · kept 2026-12-04
- NetMetrics reads `teleport_jump_speed` and `anomaly_log_interval` from the config at each use, not cached · kept 2026-12-04
- Config-factory test values differ from the defaults (snap 0.5, deadband 0.0625, slew 0.5) · kept 2026-12-04
