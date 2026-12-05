# Story 049: Version coexistence and track-package mismatch

> **Epic**: Core Rebuild (Phase A)
> **Status**: In Progress
> **Layer**: Foundation
> **Type**: Integration
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: none (Network Session & Sync has no GDD yet; ADR-0006 is the spec)
**Requirement**: ADR-0006 Validation Criteria 8 (items 2 and 3, probe V4)
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025, network sub-story; ADR-0006 Migration Plan step 2). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0006: Network Snapshot for 3D (Accepted)
**ADR Decision Summary**: Protocol VERSION 10: a quantised 41-byte per-kart record batched by the host; reliable gameplay events on their own channel with an ownership check per event kind; a race config carrying track identity, mirror flag and seed, refused on a mismatch; an NTP-style clock with a min-RTT filter and slew that sets the target tick; a `RemoteKartView` that interpolates, caps extrapolation by time, snaps on a teleport epoch that survives packet loss and reports events once per consumer. `NetMetrics` leaves teleports out of the prediction error (closes TD-010).

**ADR Version**: ADR-0006 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: ENet through Godot's multiplayer peer; probes V1, V2, V3 and V5 done (`prototypes/collision-spike/out/`), V4 still to run (Validation 8). Check ENet channel and packet APIs against `docs/engine-reference/godot/` before use.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [ ] **Package mismatch.** A race start with a `bake_key` mismatch excludes that client with a message (ADR-0006 Validation 8).
- [ ] **V4 coexistence.** A frozen (VERSION 9) host with a new client, and the reverse, both refuse with a message; the log is retained in `production/qa/evidence/core-rebuild-story-049/` (ADR-0006 Validation 8).

---

## Implementation Notes

- The frozen side is run unchanged from `src/legacy/`.
- Race-ready codes and their senders (2026-12-05 revise): OK, TRACK_MISSING, SOURCE_MISMATCH and BAKE_MISMATCH come from `NetLink.report_package`; CLOCK_NOT_SYNCED from a client whose held OK waited `race_ready_timeout`; the host adds EXCLUDED_NO_REPLY (-1) and EXCLUDED_BAD_CODE (-2). LOAD_FAILED has no sender yet (story 056).
- From story 048 (2026-12-05): `NetConfig.race_ready_timeout` (10 s, validated 3-60) is read by the race-ready flow here, and a v10 client facing a v9 host (`NetLink.handshake_failed(9)`) is tested here (story 048 tested only the v9 client refused by a v10 host). `NetLink.start_race` already logs a warning when `race_epoch_lead` is below 2 x `metrics.rtt_max` + 0.2; the host measures no RTT itself, so feed it the clients' RTT (e.g. in `race_ready`) for that check to bite.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 056: the full online run.

---

## Files

*Files changed by `/dev-story` (2026-12-05).*

- `src/networking/net_link.gd`: the race-ready flow (ADR-0006 section 6): `report_package` (client; OK held until `clock_min_samples`, CLOCK_NOT_SYNCED after `race_ready_timeout` of holding), `rpc_race_ready` (code, round trip, bake_key; the host compares the bake_key itself; bake_key over `BAKE_KEY_MAX` dropped as an anomaly; unknown code -> `EXCLUDED_BAD_CODE`), `rpc_race_excluded` (the host's reason), exclusion with a message on both sides then the peer-left path (`refuse_peer` seam), `race_ready_timeout` honoured (`EXCLUDED_NO_REPLY`), `race_epoch_lead` checked against the clients' reported round trips at ready completion; signals `peer_excluded`, `race_ready_complete`, `race_excluded`; `race_rtt_max`, `is_waiting_for_ready`; records, events, pings and replies from an excluded peer dropped as `excluded_peer_message`; no `host_lost` after an exclusion; `close()` resets the client's race state.
- `src/networking/clock_sync.gd`: `rtt_max()` (largest round trip the window holds).
- `tests/integration/networking/net_coexistence_test.gd` (new): package mismatch, forged OK, timeout, held OK and round trip, reply before a race, bad round trips, bake_key cap and display, two clients in either order, every refusal code, the excluded-but-connected client, CLOCK_NOT_SYNCED, rejoin; V4 both ways against the frozen game run unchanged as a separate process (`res://src/legacy/main.tscn`, `--log-file`).
- `tests/unit/networking/clock_sync_test.gd`: `test_rtt_max_is_the_largest_round_trip_the_window_holds`.
- `docs/tech-debt-register.md`: TD-027 updated (882+ lines, Impact Med, RaceReadyTracker extraction before story 056).
- `production/epics/core-rebuild/story-056-castle-network-switch.md`: note that a refused or excluded client must join again, and the LOAD_FAILED sender.
- `production/qa/evidence/core-rebuild-story-049/` (V4 logs in `v4/` and `revise_v4/`, gate scripts, mutation results, regression runs; the clean one is `revise_regression/`).

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/integration/networking/net_coexistence_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-049/`
**Status**: [ ] Not yet created

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-048-net-link-and-host-aggregation.md`
- Unlocks: `production/epics/core-rebuild/story-056-castle-network-switch.md`
