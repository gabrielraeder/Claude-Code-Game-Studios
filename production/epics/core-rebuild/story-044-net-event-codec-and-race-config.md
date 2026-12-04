# Story 044: NetEventCodec and RaceConfig

> **Epic**: Core Rebuild (Phase A)
> **Status**: Complete
> **Layer**: Foundation
> **Type**: Logic
> **Estimate**: S
> **Manifest Version**: N/A (no control manifest yet)
> **Last Updated**: 2026-12-04

## Context

**GDD**: none (Network Session & Sync has no GDD yet; ADR-0006 is the spec)
**Requirement**: ADR-0006 Validation Criteria 2 and 7
**Roadmap step**: `architecture.md` Phase A Sequencing step 6 (roadmap item 025, network sub-story; ADR-0006 Migration Plan step 2). Epic story numbers are not roadmap item numbers.

**ADR Governing Implementation**: ADR-0006: Network Snapshot for 3D (Accepted)
**ADR Decision Summary**: Protocol VERSION 10: a quantised 41-byte per-kart record batched by the host; reliable gameplay events on their own channel with an ownership check per event kind; a race config carrying track identity, mirror flag and seed, refused on a mismatch; an NTP-style clock with a min-RTT filter and slew that sets the target tick; a `RemoteKartView` that interpolates, caps extrapolation by time, snaps on a teleport epoch that survives packet loss and reports events once per consumer. `NetMetrics` leaves teleports out of the prediction error (closes TD-010).

**ADR Version**: ADR-0006 2026-11-22

**Engine**: Godot 4.8-beta3 | **Risk**: HIGH
**Engine Notes**: ENet through Godot's multiplayer peer; probes V1, V2, V3 and V5 done (`prototypes/collision-spike/out/`), V4 still to run (Validation 8). Check ENet channel and packet APIs against `docs/engine-reference/godot/` before use.

---

## Acceptance Criteria

*Each criterion cites its source (GDD AC id, ADR Validation Criteria, or `architecture.md`).*

- [x] **Events.** Every event kind round-trips; `owner_slot` returns `from_slot` for BUMP, `victim` for ITEM_HIT, and `slot` for HAZARD_HIT and FINISH; an unknown kind returns -1 (ADR-0006 Validation 2).
- [x] **RaceConfig round trip.** Encode then decode is exact, carrying track identity, mirror flag and seed (ADR-0006 Validation 7).
- [x] **Package check.** `check_package` returns 2 (SOURCE_MISMATCH) on a `source_sha256` mismatch even when `bake_key` also differs, and 3 (BAKE_MISMATCH) on a `bake_key` mismatch alone; 0 OK, 1 TRACK_MISSING (ADR-0006 Validation 7).

---

## Implementation Notes

- Event kinds 5 and up are reserved for the Items story (story 053).

---

## Out of Scope

*Handled by neighbouring stories — do not implement here:*

- Story 053: item event kinds.

---

## Files

- `src/networking/net_event_codec.gd`, `src/networking/net_event.gd` (new)
- `src/networking/race_config.gd`, `src/networking/race_slot.gd` (new)
- `tests/unit/networking/net_event_codec_test.gd` (new, 18 tests)
- `tests/unit/networking/race_config_test.gd` (new, 19 tests)

## QA Test Cases

*N/A — QL-STORY-READY not run in this autonomous drafting pass; implement against the Acceptance Criteria above.*

---

## Test Evidence

**Story Type**: Logic
**Required evidence**: `tests/unit/networking/net_event_codec_test.gd`, `tests/unit/networking/race_config_test.gd` — must exist and pass, with at least one test per acceptance criterion (`qa.level: full`)
**Status**: [x] Created and passing (2026-12-04)

---

## Dependencies

- Depends on: `production/epics/core-rebuild/story-043-snapshot-codec-v10.md`
- Unlocks: `production/epics/core-rebuild/story-048-net-link-and-host-aggregation.md`, `production/epics/core-rebuild/story-053-castle-items.md`

## Completion Notes
**Completed**: 2026-12-04
**Criteria**: 3/3 passing (none deferred)
**Deviations**: Advisory: (1) `track_key` (ADR-0006 "package path") vs ADR-0005 TrackLoader `track_id`: decide in 048 / pipeline; (2) ADR-0006 Key Interfaces amendment (KartEvent, returned PackedByteArray, decode_bump, check_package(pkg), StreamPeerBuffer) and ADR-0005 lowercase hashes, approved 2026-12-04; (3) racer_id / vehicle_id as u8 catalog indexes, to be confirmed by the lobby story; (4) new files `net_event.gd` and `race_slot.gd`; (5) the revise run's two failures belonged to story 029, then in progress.
**Test Evidence**: tests/unit/networking/net_event_codec_test.gd (18 tests), tests/unit/networking/race_config_test.gd (19 tests); production/qa/evidence/core-rebuild-story-044/ (final unit 918/918, regression 10/10; revise: all 37 story tests pass, golden unchanged, 10/10 mutants killed). Commits 120ff81, 8529bfc, 6d91081, 048f396, 555f94c, efd979e, ceb78f2.
**Reviewed by**: lead-programmer (LP-CODE-REVIEW: CONCERNS, revised in 555f94c); qa-lead (QL-TEST-COVERAGE: GAPS, closed); engine check by godot-gdscript-specialist: no problems

## Calls beyond the design
- `kind_of` needs the exact length; kind 0 is unknown; `owner_slot` / `kind_of` return -1 for unknown kinds · kept 2026-12-04
- Slot fields capped at RaceLayout.MAX_SLOTS (32) on encode and decode; `owner_slot` stays structural (up to 255; `owner_of` gives -1) · kept 2026-12-04
- Hashes lowercase hex only; an empty package source hash is SOURCE_MISMATCH even against an empty config · kept 2026-12-04
- Laps 1-255; bot rows must be owned by the host, checked on encode and decode · kept 2026-12-04
- Shared U8_MAX / U32_MAX from SnapshotCodec; decode split into per-kind helpers · kept 2026-12-04
