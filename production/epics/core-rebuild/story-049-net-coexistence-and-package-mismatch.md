# Story 049: Version coexistence and track-package mismatch

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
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

- [x] **Package mismatch.** A race start with a `bake_key` mismatch excludes that client with a message (ADR-0006 Validation 8).
- [x] **V4 coexistence.** A frozen (VERSION 9) host with a new client, and the reverse, both refuse with a message; the log is retained in `production/qa/evidence/core-rebuild-story-049/` (ADR-0006 Validation 8).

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
**Status**: [x] Created and passing (2026-12-05)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-048-net-link-and-host-aggregation.md`
- Unlocks: `production/epics/core-rebuild/story-056-castle-network-switch.md`

## Completion Notes
**Completed**: 2026-12-05
**Criteria**: 2/2 passing (none deferred)
**Deviations**: Advisory (owner decision 2026-12-05): a refused or excluded client is disconnected until a lobby exists, instead of staying in the lobby as ADR-0006 section 6 step 4 read; ADR-0006 v2.4 records it (commit a22e5af), and story 056 carries the rejoin note. LOAD_FAILED (5) has no sender yet (noted in story 056).
**Test Evidence**: tests/integration/networking/net_coexistence_test.gd (14 tests: package mismatch `test_a_bake_key_mismatch_at_race_start_excludes_that_client_with_a_message`, `test_a_client_reporting_ok_with_another_bake_key_is_excluded_by_the_host`; V4 `test_a_new_v10_client_is_refused_by_the_frozen_v9_host_with_a_message`, `test_a_frozen_v9_client_is_refused_by_the_new_v10_host_with_a_message`), tests/unit/networking/clock_sync_test.gd (`test_rtt_max_is_the_largest_round_trip_the_window_holds`); production/qa/evidence/core-rebuild-story-049/: revise_unit.txt (all 14 coexistence tests and the rtt_max test PASSED; the run's 10 failures and 1 error are all in story 038's untracked tests/unit/pipeline/import_checks_i1_i8_test.gd, another story's work in progress), revise_v4/ (V4 logs both ways, each side logs the refusal with both versions), revise_regression.txt and revise_regression/ (10/10, the clean run), revise_gates.txt, revise_mutation.txt (19 revise mutants killed by their named tests), mutation.txt, revise_core_greps.txt, revise_parse.txt, revise_import.txt. Commits c534074, 3a0116a.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, fixed in 3a0116a); qa-lead (QL-TEST-COVERAGE: GAPS, closed in 3a0116a); engine check: no 4.8 change to MultiplayerAPI, ENet or SceneMultiplayer affects it

## Calls beyond the design
- Excluded and refused clients are disconnected after the notice, not kept connected as spectators or in the lobby (`net_link.gd` `_exclude` / `refuse_peer`) · kept 2026-12-05
- The host decides a bake mismatch itself: an OK reply with a different bake_key counts as `BAKE_MISMATCH`, so the code is never taken on trust (`net_link.gd` `rpc_race_ready`) · kept 2026-12-05
- The race_ready reply carries the code, the round trip and the client's bake_key; source hashes are not sent, the client's code covers them (`net_link.gd` `_send_race_ready`) · kept 2026-12-05
- Host-side codes are NetLink constants, `EXCLUDED_NO_REPLY` -1 and `EXCLUDED_BAD_CODE` -2 (an unknown code), not new `RaceConfig.ReadyCode` values (`net_link.gd` constants) · kept 2026-12-05
- The client reports the largest round trip in the ClockSync window, because `NetMetrics` resets on the race config (`clock_sync.gd` `rtt_max`, `net_link.gd` `_send_race_ready`) · kept 2026-12-05
- An OK reply is held until `clock_min_samples`; the client gives up after the same `race_ready_timeout` the host uses, counted from when it starts holding, and sends CLOCK_NOT_SYNCED, so the host's no-reply exclusion normally fires first; a shorter client bound would need a new NetConfig field (`net_link.gd` `report_package`, `_process`) · kept 2026-12-05
- `start_race` keeps story 048's warning, and a second `race_epoch_lead` check runs against the clients' reported round trips when the replies are complete (`net_link.gd` `_poll_ready`, `_warn_epoch_lead`) · kept 2026-12-05
- Exclusion messages show the first 12 hex characters of each bake_key, and a non-hex key is shown as invalid (`net_link.gd` `BAKE_KEY_SHOWN`, `_short_key`) · kept 2026-12-05
- The exclusion notice skips the fake-network queue, so it leaves before the disconnect (`net_link.gd` `_exclude`) · kept 2026-12-05
- Race_go and results are not implemented here; they are left to story 056 (`net_link.gd` class doc) · kept 2026-12-05
- No new NetConfig field: the flow uses the existing `race_ready_timeout`, `clock_min_samples` and `race_epoch_lead` · kept 2026-12-05
- `BAKE_KEY_MAX` 128, twice the 64-character key: an oversized reply is dropped as an anomaly without exclusion, so the timeout handles it (`net_link.gd` constants, `rpc_race_ready`) · kept 2026-12-05
- A non-finite or negative reported round trip counts as 0 (`net_link.gd` `rpc_race_ready`) · kept 2026-12-05
- A message from an excluded peer is its own anomaly kind, `excluded_peer_message`, not `unexpected_race_ready` (`net_link.gd` `_from_excluded`) · kept 2026-12-05
- `refuse_peer` is a public Callable seam used only by tests (`net_link.gd` vars) · kept 2026-12-05
- The coexistence test takes its log directory from `NET_COEXISTENCE_LOG_DIR`, falling back to `user://net_coexistence/` (`net_coexistence_test.gd` `_log_dir`) · kept 2026-12-05
- The V4 tests start the frozen scene explicitly, `res://src/legacy/main.tscn`, so they keep working after the main scene changes (`net_coexistence_test.gd` `FROZEN_SCENE`) · kept 2026-12-05
- V4 timing: `FROZEN_WAIT_MS` 120 s for the frozen process to start, answer and exit, frozen host life 150 s (`FROZEN_HOST_LIFE_S`, its `--quit-after`), per-test timeout 300 s (`net_coexistence_test.gd`) · kept 2026-12-05
- Ports: the V4 tests own UDP 25694 and 25695, the in-process tests share 25696-25699 one test at a time, each checking its port first (`net_coexistence_test.gd` header) · kept 2026-12-05
