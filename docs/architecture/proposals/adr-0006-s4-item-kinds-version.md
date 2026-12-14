# Proposal: ADR-0006 §1/§4 — item event kinds 5-7: protocol VERSION 10 -> 11 and `HostAggregator` routing

Status: ACCEPTED by the owner 2026-12-14 (all open decisions answered as recommended; branch_factor: copy the frozen map). Was: proposed (story 053, 2026-12-14), for owner review. It carries out ADR-0006 §4 ("Adding a kind bumps VERSION") for
the kinds story 053 pass 1 added (commit 33b6c518). Split from `adr-0007-s3-native-items.md` (its former parts C and D,
TD-ADR review 2026-12-14 finding 10). It does not depend on the native item stage and can land first. Nothing here is
implemented yet.

## Why

- `NetEventCodec` has kinds 5 ITEM_USE (30 B), 6 BOX_TAKE (9 B) and 7 BOX_TAKEN (9 B), but `SnapshotCodec.VERSION` is still
  10. A VERSION 10 peer drops them as unknown kinds (ADR-0006 §4: logged as an anomaly) and plays a different item game,
  which is exactly what the handshake refusal exists to stop.
- `HostAggregator.route_event` (`src/networking/host_aggregator.gd`) checks BUMP, ITEM_HIT and HAZARD_HIT, and sends every
  other kind through its default branch: `ROUTE_ALL` with no tick-skew check. A client's BOX_TAKE is therefore forwarded to
  every client, and ITEM_USE and BOX_TAKE are never checked for tick skew.

## Proposed text

### 1. ADR-0006 §1, the version line

Replace "`SnapshotCodec.VERSION = 10` is the single protocol version" with "`SnapshotCodec.VERSION = 11` (story 053: item
event kinds 5-7) is the single protocol version", and add to the coexistence bullets: "A VERSION 11 host refuses a VERSION 10
peer, and a VERSION 11 client facing a VERSION 10 host gets `handshake_failed(10)`, the same way." The §2 snapshot record is
unchanged; its heading may read "Snapshot record (VERSION 10 layout, unchanged at 11)".

### 2. ADR-0006 §4, three rows after kind 4 (ready to paste)

| Kind | Payload | Size | Route | **Ownership field checked by the host** | Receiver rule |
|---|---|---|---|---|---|
| 5 ITEM_USE | seq u32 (owner slot x 65536 + that slot's use counter), owner u8, item_kind u8, tick u32, target u8 (255 none), position 3 x f32, direction 3 x f16 | 30 B | firer's PC -> host -> all | **`owner`** | spawned and caught up from `tick` (at most `max_catchup`); dropped on tick skew; dropped and counted when the receiver's item pool is full. Items in flight need not agree across PCs: the victim's PC decides hits on that victim |
| 6 BOX_TAKE | slot u8, box u16, wants_item u8, tick u32 | 9 B | client -> **host only** | **`slot`** | dropped on tick skew; otherwise the host puts it into its sim as a `box_request` row, and the sim decides: the host's local touches first, then requests in arrival order; a request for a box no longer free is refused and counted |
| 7 BOX_TAKEN | box u16, slot u8, item_kind u8 (255 none), tick u32 | 9 B | host -> all | host only (`OWNER_HOST`, a client-sent one is dropped) | box taken until `tick + box_respawn`; the taker's PC sends `pickup` to its sim |

In the §4 "Other rules", replace "Item spawn and box-take messages (frozen `rpc_item_spawn`, `rpc_box_take`, `rpc_box_taken`)
move into this envelope as kinds 5 and up when the Items story defines them." with "Item spawn and box-take messages (frozen
`rpc_item_spawn`, `rpc_box_take`, `rpc_box_taken`) moved into this envelope as kinds 5-7 (story 053, VERSION 11)." The
"Adding a kind bumps VERSION" sentence stays. In the channel-plan table, the P0 events row reads "bump, item use, item hit,
hazard hit, box take, box taken, finish".

### 3. `HostAggregator` routing (GDScript; carries out the §4 Route column, no further ADR text)

`route_event` gains, after the existing ownership check:

- BOX_TAKE: tick-skew drop (`EVENT_TICK_SKEW`), then a new `ROUTE_HOST`: consumed by the host (its `box_request` row), never
  forwarded.
- ITEM_USE: tick-skew drop, then `ROUTE_ALL`.
- BOX_TAKEN: unchanged, dropped by the ownership check (host-owned).

The class doc's route list gains `ROUTE_HOST`. Story 056 (network switch) then only wires `NetLink` to an already-correct
router.

## Consequences

- **Tests pinning VERSION 10 move to 11:** `tests/unit/networking/snapshot_codec_test.gd` (`VERSION` is 10, line 204),
  `tests/unit/networking/net_link_parts_test.gd` (`V10_PACKET`), and the handshake and coexistence integration tests
  (`tests/integration/networking/net_link_handshake_test.gd`, `net_coexistence_test.gd`) wherever they spell 10. Tests that
  read `SnapshotCodec.VERSION` (`race_config_test.gd`) follow it unchanged. Golden packet bytes that start with the version
  byte change their first byte.
- **Handshake with a peer on 10:** refused both ways (§1 above), with the existing "different game version" message. A
  build from before story 053 cannot race a build from after it; that is intended, since the older build would silently drop
  item events.
- **New `HostAggregator` tests:** BOX_TAKE routed host-only and never `ROUTE_ALL`; ITEM_USE and BOX_TAKE dropped on tick
  skew; BOX_TAKEN from a client dropped.
- **Story 053 files:** `src/networking/snapshot_codec.gd` (the constant), `src/networking/host_aggregator.gd`, the tests
  above. Own small commit, before or apart from the native item stage.
- **Snapshot record, bandwidth and the golden trace** are unchanged: no record layout changes, and no trace harness sends an
  event.

## Open decisions for the owner

1. **Bump `SnapshotCodec.VERSION` 10 -> 11 now, in story 053 as its own small commit, rather than with the first sender?**
   Recommended: yes; ADR-0006 §4 already requires it because kinds 5-7 exist.
2. **`HostAggregator` routing (BOX_TAKE host only, the tick-skew drop for ITEM_USE and BOX_TAKE) in story 053 rather than
   story 056?** Recommended: story 053; 053 defines the kinds and is their first sender, and the current default branch
   forwards BOX_TAKE to every client.
3. **Paste the §1 line and the three §4 rows above into ADR-0006 when it is next amended?** Recommended: yes.
