# Story 048: NetLink, events channel and host aggregation

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Integration
> **Estimate**: M
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-05

## Context

**GDD**: none (Network Session & Sync has no GDD yet; ADR-0006 is the spec)
**Requirement**: ADR-0006 Migration Plan step 2 (`NetLink`); Validation Criteria 5 and 8 (first item)
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025, network sub-story; ADR-0006 Migration Plan step 2). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0006: Network Snapshot for 3D (Accepted)
**ADR Decision Summary**: Protocol VERSION 10: a quantised 41-byte per-kart record batched by the host; reliable gameplay events on their own channel with an ownership check per event kind; a race config carrying track identity, mirror flag and seed, refused on a mismatch; an NTP-style clock with a min-RTT filter and slew that sets the target tick; a `RemoteKartView` that interpolates, caps extrapolation by time, snaps on a teleport epoch that survives packet loss and reports events once per consumer. `NetMetrics` leaves teleports out of the prediction error (closes TD-010).

**ADR Version**: ADR-0006 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: ENet through Godot's multiplayer peer; probes V1, V2, V3 and V5 done (`prototypes/collision-spike/out/`), V4 still to run (Validation 8). Check ENet channel and packet APIs against `docs/engine-reference/godot/` before use.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **NetLink.** `NetLink` ports host, join, auth and the fake-network queue from the frozen `NetSession` (reference only) and adds channel 2 for reliable events and `server_relay = false` (ADR-0006 Migration Plan step 2).
- [x] **Aggregation and ownership.** Replacing a held record ORs its events into the new one; a record or BUMP from a peer that does not own the checked field is dropped and logged (ADR-0006 Validation 5).
- [x] **Handshake.** Two ENet peers on localhost: a v10 handshake with v10 passes, and a constant v9 packet is refused (ADR-0006 Validation 8).

---

## Implementation Notes

- Integration tests run gdUnit with the debugger on TCP 24690 (`--remote-debug tcp://127.0.0.1:24690`) and put their ENet links on UDP 24691-24699 and 25691-25693, one port per test; they never kill processes they did not start (story 001 convention).
- Follow `.claude/rules/godot-refcount.md` for any new `connect(`.
- From story 043 / ADR-0006 v2.2 (owner-approved 2026-12-04): flags bit 4 is `frozen` (the owner's `BodyState.mode == FROZEN`). `SnapshotCodec` still writes bit 4 as 0 and `NetKartRecord` has no `frozen` field; add the field, write and read bit 4 with a round-trip test, and have `RemoteKartView.contact_eligible` refuse a frozen record, when the host fills records from the sim here.
- From story 047 review (2026-12-04): call `NetMetrics.forget_peer` on `peer_left` and `flush_anomaly_log` at race end; count STALE frames (ADR-0006 Validation 9 "no kart becomes STALE") here or in NetMetrics; byte counting at the NetLink send sites and the CSV / `[net-summary]` port land here. ADR-0006 §7 also lists `race_ready_timeout`, `race_epoch_lead` and `max_tick_skew` as new NetConfig fields and no story owns them yet: confirm with the owner at story start (a schema change) and add them here if this story uses them.

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 049: package mismatch and frozen/new coexistence.

---

## Files

*Files changed by `/dev-story` (2026-12-05).*

- `src/networking/net_link.gd` (new): the `NetLink` Node: own SceneMultiplayer (`server_relay = false`), host, join, v10 handshake, fake-network queue, RPCs on channels 0/1/2, host routing, byte counting, peer left, race end.
- `src/networking/host_aggregator.gd` (new): held records with event OR on replace, ownership and tick-skew drops, per-client packets, event routing.
- `src/networking/handshake_codec.gd` (new): `HandshakeCodec` (frozen 8-byte layout).
- `src/networking/fake_net_queue.gd` (new): the fake lag, jitter and loss queue, seeded.
- `src/networking/net_kart_record.gd`: `frozen` field (flags bit 4).
- `src/networking/snapshot_codec.gd`: `FLAG_FROZEN`, bit 4 written and read.
- `src/networking/remote_kart_view.gd`: `sampled_frozen`; `contact_eligible` refuses a frozen record; `_copy` copies `frozen`.
- `src/networking/net_metrics.gd`: byte counting (`record_bytes_out/in`, `DATAGRAM_OVERHEAD`), `stale_frames`, `close_window` CSV row, `summary_line`.
- `src/data/net_config.gd`, `assets/data/core/net_config.tres`: `race_ready_timeout` (10 s), `race_epoch_lead` (1.0 s), `max_tick_skew` (120), with `validation_errors` / `race_epoch_lead_valid` (owner decision 2026-12-05).
- `tests/unit/networking/host_aggregation_test.gd`, `tests/unit/networking/net_link_parts_test.gd`, `tests/unit/networking/frozen_flag_test.gd`, `tests/integration/networking/net_link_handshake_test.gd` (new).
- `production/qa/evidence/core-rebuild-story-048/` (run scripts, logs, mutation results).
- Revise (2026-12-05): the same source and test files again (NetMetrics.reset, epoch-lead warning, HostAggregator.drop_peer and owner cache, live-peer list, doc comments); notes added to `story-049-net-coexistence-and-package-mismatch.md` and `story-056-castle-network-switch.md`; TD-027 in `docs/tech-debt-register.md`.

---

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Integration
**Required evidence**: `tests/unit/networking/host_aggregation_test.gd`, `tests/integration/networking/net_link_handshake_test.gd` — must exist and pass; run outputs and reports retained in `production/qa/evidence/core-rebuild-story-048/`
**Status**: [x] Created and passing (2026-12-05)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-044-net-event-codec-and-race-config.md`, `production/epics/core-rebuild/story-045-clock-sync.md`, `production/epics/core-rebuild/story-047-net-metrics-and-net-config.md`
- Unlocks: `production/epics/core-rebuild/story-049-net-coexistence-and-package-mismatch.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 3/3 passing (none deferred)
**Deviations**: Advisory (owner decisions 2026-12-05 and earlier): (1) the new NetConfig fields `race_ready_timeout` 10 s, `race_epoch_lead` 1.0 s and `max_tick_skew` 120 ticks were owner-approved (a schema change, `src/data/net_config.gd`, `assets/data/core/net_config.tres`); (2) the host's `race_epoch_lead` check in `start_race` only warns, and uses an RTT of 0 until the clients' RTT is fed to the host (note in story 049); (3) the fill of records from the sim (including `frozen`) is left to story 056, race ready / go / results to story 049; (4) `net_link.gd` is about 650 lines, TD-027 logged to split the handshake and connection section; (5) the auth-drop log wording has no test.
**Test Evidence**: tests/unit/networking/host_aggregation_test.gd, tests/unit/networking/net_link_parts_test.gd, tests/unit/networking/frozen_flag_test.gd, tests/integration/networking/net_link_handshake_test.gd; production/qa/evidence/core-rebuild-story-048/: revise3_summary.txt and revise3_suites.txt (story suites 220/220, including the v10 pass and v9 refusal tests), revise_final_unit.txt and revise_gates.txt (every tests/unit suite plus tests/integration/networking, 1338/1338, exit 0), revise_final_parse.txt, revise_final_import.txt, revise_final_core_greps.txt, revise_regression.txt (core_greps and native_negative PASS), revise_mutation.txt (19/19 killed by their intended test, sources restored), mutation*.txt (first pass, 34/34 killed). Commits 99e9a86, be4903d.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, fixed in be4903d); qa-lead (QL-TEST-COVERAGE: GAPS, closed in be4903d); engine check by godot-gdscript-specialist: no problems found

## Calls beyond the design
- Class split (`src/networking/`): `HostAggregator` (pure, unit-testable), `FakeNetQueue` and `HandshakeCodec` beside the `NetLink` Node · kept 2026-12-05
- Own SceneMultiplayer per NetLink via `SceneTree.set_multiplayer(mp, get_path())`, so two peers run in one process (`net_link.gd` `_enter_tree` / `_exit_tree`) · kept 2026-12-05
- Tests in `tests/integration/networking/` (the story and ADR path), not the brief's `tests/integration/net/` · kept 2026-12-05
- Test ports (`tests/integration/networking/net_link_handshake_test.gd`): UDP 24691-24699 and 25691-25693, one per test; the debugger keeps TCP 24690 · kept 2026-12-05
- Fake queue (`fake_net_queue.gd`, `net_link.gd`): reliable order kept per channel (the frozen session kept one order for all channels); seeded RNG and injected clock (`now_usec`); fake loss drops only snapshots, never ping, pong or events · kept 2026-12-05
- Not ported here: race ready, go and results and the offline host (story 049 or the composition root); NetLink carries `start_race` (slot table to clients on channel 0, reliable) and `peer_left` · kept 2026-12-05
- Host record sink (`net_link.gd`): accepted client records go straight into an optional `NetLink.remote_set` (also the set whose slots go STALE when a peer leaves); on a client `snapshot_packet` is emitted raw; receive-side arrival and prediction metrics stay with the root · kept 2026-12-05
- Event routing (`rpc_event`): ITEM_HIT, HAZARD_HIT and FINISH routed to everyone go to the host and every client except the sender · kept 2026-12-05
- Drop rules (`host_aggregator.gd`): a BUMP whose victim slot has no owner is dropped as `bump_unknown_victim`; records and events before a race config exists are dropped as `no_race_config`; a record not newer than the last accepted for its slot is dropped silently, not as an anomaly · kept 2026-12-05
- Byte counting (`net_link.gd`): counted when the RPC actually goes out, after fake loss and delay; ping, pong and peer_left payloads counted as 8 B, 24 B and 8 B plus slot bytes (`PING_PAYLOAD`, `PONG_PAYLOAD`, `PEER_LEFT_PAYLOAD`); the pong's `t2` taken when it leaves · kept 2026-12-05
- Config refusal (`NetLink.host()` / `join()`): a config failing `validation_errors(0.0)` is refused; with no round trip yet the `race_epoch_lead` check there is only >= 0.2 s · kept 2026-12-05
- NetConfig range constants (`src/data/net_config.gd`): plain `@export` with named `RACE_READY_TIMEOUT_MIN` / `_MAX`, `MAX_TICK_SKEW_MIN` / `_MAX`, `RACE_EPOCH_LEAD_RTT_FACTOR`, `RACE_EPOCH_LEAD_MARGIN`, not `@export_range` · kept 2026-12-05
- NetMetrics writes no file (`net_metrics.gd`): `close_window()` returns the network columns of the CSV row (`CSV_COLUMNS`), `summary_line()` the `[net-summary]` line; the file, time, role and performance columns are the composition root's · kept 2026-12-05
- Frozen tracking (`remote_kart_view.gd`): a new public `sampled_frozen` field, because `contact_eligible(state)` has no record argument · kept 2026-12-05
- `SIM_DT` read through `preload("res://src/core/native_boot_check.gd")` (`NetLink._BOOT_CHECK`), that script having no `class_name` · kept 2026-12-05
- Host `peer_refused(peer, version)` signal added beyond the ADR's NetLink interface; the ADR's `race_go_received` left to story 049 (`net_link.gd`) · kept 2026-12-05
- Metrics reset points (`net_link.gd`): `NetMetrics.reset()` in `_open()` on host and join, in `start_race()` after the epoch check, and on a client when the race config arrives (`rpc_race_config`) · kept 2026-12-05
- Epoch-lead re-check order (`start_race`): runs before the reset, so it uses the RTT measured before the race; it warns (`[net] warning: race_epoch_lead ...`) and the race still starts · kept 2026-12-05
- Owner cache API (`host_aggregator.gd`): `owner_of()` and `refresh_owners()` are public; a caller that edits `race_config.slots` mid-race must call `refresh_owners()`; `NO_OWNER` = -1 · kept 2026-12-05
- Single `HOST_PEER` in `HostAggregator` (the pure class); NetLink and the tests refer to it there · kept 2026-12-05
- Auth-drop message (`net_link.gd`): the wording ("no version check within N s" or "left during the version check, X s in") is chosen by the time since the host saw the peer connect, against `auth_timeout` · kept 2026-12-05
