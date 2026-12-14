# ADR amendment proposals

Owner decision 2026-12-05: ADR amendments are written here as proposal files; the ADRs themselves are not edited until the owner accepts a proposal. Each file quotes the current ADR text and gives replacement text ready to paste.

| File | Amends | One line | Status |
|---|---|---|---|
| [adr-0004-s4-fork-lane.md](adr-0004-s4-fork-lane.md) | ADR-0004 §4 | Fork lanes derived at load; a kart inside another lane's corridor is re-assigned with no credit; unblocks story 034 AC2. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0004 v3.5 |
| [adr-0004-s5-lap-key.md](adr-0004-s5-lap-key.md) | ADR-0004 §5 | Ranking by finish tick, then current `lap`, then `distance`, as story 033 built. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0004 v3.5 |
| [adr-0005-s6-bake-key-vehiclestats.md](adr-0005-s6-bake-key-vehiclestats.md) | ADR-0005 §6 | `bake_key` also hashes `assets/data/core/vehicles/*.tres` (story 039 D3); no theme change needed. Addendum: `collision_format_version` package field (story 040 LP4). | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0005 v3.4 |
| [adr-0003-slope-limit.md](adr-0003-slope-limit.md) | ADR-0003 §5 | `TrackImportLimits.ground_max_slope_deg`, recommended 26.5°, bounded by ray reach (40.5°); story 039 D5, story 035. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0003 v5 §5 (26.5°) and ADR-0005 v3.4 I16 |
| [adr-0005-nv7-tool-marks-required.md](adr-0005-nv7-tool-marks-required.md) | ADR-0005 NV-7 | `@tool` marks are required, not insurance: a clean-clone import without them fails (story 041 NV-15 variant C). | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0005 v3.4 |
| [adr-0004-per-track-first-corner.md](adr-0004-per-track-first-corner.md) | ADR-0004 §14 | Per-track first-corner waiver for the frozen legacy tracks (Castle 35.0 m, Dungeon 21.2 m) in one hashed file; story 042 D5, blocks story 042 AC2. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0004 v3.5 |
| [adr-0005-i9-wall-route-distance.md](adr-0005-i9-wall-route-distance.md) | ADR-0005 §5 I9 | Per-track `wall_route_max_dist_m` for the legacy tracks (Castle 71 m, wide openings up to 70.51 m); story 042 D7, blocks story 042 AC2. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0005 v3.4 |
| [adr-0005-i16-shared-edge-miss.md](adr-0005-i16-shared-edge-miss.md) | ADR-0005 §5 I16 | I16 takes the highest of five casts (±1 mm) so a ray on a shared deck edge cannot read the floor as a step; engine-programmer measurement of the run-time probe; story 042 D8, blocks story 042 AC2. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0005 v3.4 |
| [adr-0003-s7-off-course-contact-key.md](adr-0003-s7-off-course-contact-key.md) | ADR-0003 §7 | An off-course kart (held `distance`, ADR-0004 §4) gets no broadphase key (NaN) and is tested against every kart; test track missed 2-6 contacts per tick from tick 270; story 050 D5. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0003 v5 §7 |
| [adr-0007-s3-set-remote-teleported-mask.md](adr-0007-s3-set-remote-teleported-mask.md) | ADR-0007 §3 | `set_remote` gains `teleported_mask: int = 0` so a remote's local CourseProgress is relocated on a teleport; story 050 D4. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0007 v2.2 |
| [adr-0005-sector-coverage-and-metric.md](adr-0005-sector-coverage-and-metric.md) | ADR-0005 §5 (new I18), §3 Curves | Import FAIL when road or grid lies outside the sectors (> 0.5 m) or `main`'s course distance per metre leaves [0.9, 1.1] (window 4.7 m allows ≤ 1.74; old 4-gate test track ran 2.4); six `TrackImportLimits` fields; story 050 D6. | Accepted 2026-12-10 (Claude, under owner delegation; for owner review), folded into ADR-0005 v3.4 |
| [adr-0005-i18-corner-metric.md](adr-0005-i18-corner-metric.md) | ADR-0005 §5 I18 | A sharp 90° POLY corner cannot keep `main`'s metric in [0.9, 1.1] with any gate layout (measured 0.51-1.90); recommend exempting a corner window of one road half width; story 069 AC6. | Accepted 2026-12-11 (owner decision, option 1), folded into ADR-0005 v3.6 |
| [adr-0004-s14-i18-legacy-rows.md](adr-0004-s14-i18-legacy-rows.md) | ADR-0004 §14, ADR-0005 §5 I18 | Castle and Dungeon fail I18: road edges up to 10.478 m / 5.051 m outside sectors (waiver row `sector_outside_max_m` or wider gates), and every metric FAIL is at a fork (values down to -5.80, not waivable: check fix); also Castle's one I16 slope FAIL; story 069 AC9/AC10. | Accepted 2026-12-11 (Claude, under owner delegation; for owner review; D9) |
| [adr-0003-s7-all-pairs-contact.md](adr-0003-s7-all-pairs-contact.md) | ADR-0003 §7 | Contact tests all 66 pairs; the course-distance cull missed 78 286 touching pairs at 12 Castle corner sites (key gap up to 28.2 m vs 4.7 m); all pairs cost 6 µs p95 vs 0.2 ms; story 050. Direction chosen by the owner 2026-12-11. | Accepted (owner, 2026-12-13); applied as ADR-0003 v6 |
| [adr-0003-s5-ground-ray-retry.md](adr-0003-s5-ground-ray-retry.md) | ADR-0003 §5, §10 | A ground ray that misses is retried at four 1 mm body-axis offsets, highest hit kept; story 070 measured war_bike falling through test_track's centre-line welded edge 17 times in a 12-kart race. New `KartPhysicsConfig.ground_ray_retry_offset_m`. | Accepted (owner, 2026-12-13); applied as ADR-0003 v7 |
| [adr-0007-s3-native-bots.md](adr-0007-s3-native-bots.md) | ADR-0007 §1, §3 | Story 054, two parts: Part A carries out §1 (no ADR text change, own commit): every per-route `CourseRoute` field except `id`, `kind`, `branch_type` joins the packed course (schema 2 -> 3, shared with story 053); Part B amends §3: a once-only `RaceSim.configure_bots(packed)` carrying bot tuning and personality, start press computed at GO (no `go_tick`), bots draw from their slot's `bot` RNG stream, parked without `configure_bots`; `src/ai/bot_driver.gd` moves to `tests/oracle/ai/`. TD-ADR 2026-12-14 CONCERNS, findings 1-8 applied | Accepted (owner, 2026-12-14); applied as ADR-0007 v2.3. Part A (route pack, schema 2 -> 3) lands before Part B; branch_factor copies the frozen map |
| [adr-0007-s3-native-items.md](adr-0007-s3-native-items.md) | ADR-0007 §1, §3 | Story 053: native item stage in `RaceSim` (stage 2 pickup/use/hit/box-request events, stage 3 item use, stage 7 flight, hits with same-tick `DriveState.hit()`, box touch with the host deciding client takes from `box_request` rows) fed by a new `RaceSim.configure_items(ItemSet.pack_native())`; `seq` = owner slot x 65536 + use counter; `route_kind` (exactly one main) and box keys ride the story 054 course schema bump 2 -> 3; `CourseBuilder` must copy `box_pose` (missing today) and bake `box_route`/`box_along` `main` first. TD-ADR 2026-12-14 CONCERNS, findings 1-10 applied; protocol part split out | Accepted (owner, 2026-12-14); applied as ADR-0007 v2.3; story 053 AC1 reworded, bot item use in story 055 |
| [adr-0006-s4-item-kinds-version.md](adr-0006-s4-item-kinds-version.md) | ADR-0006 §1, §4 | Story 053: carries out §4 "Adding a kind bumps VERSION" for item kinds 5-7: `SnapshotCodec.VERSION` 10 -> 11 (a peer on 10 is refused at the handshake), ready-to-paste §4 rows for ITEM_USE, BOX_TAKE, BOX_TAKEN, and `HostAggregator` routing (BOX_TAKE host only, tick-skew drop for ITEM_USE and BOX_TAKE); split from the items proposal (TD finding 10), can land first | Accepted (owner, 2026-12-14); applied as ADR-0006 v2.5; VERSION 11 and routing in story 053 |

## Note: I3 gap (no separate proposal)

Story 039 records that I3 requires `kk_route_kind` on every route point but does not check that one route's points agree; the kind is read from the first point (`src/pipeline/track_baker.gd` `_parse_routes`; `production/epics/core-rebuild/story-039-post-import-checks-i9-i16-and-bake.md`, Completion Notes deviation 4 and Calls). ADR-0005 §5 row I3 already covers it in spirit ("any `kk_*` rule in §2"), so no ADR text change seems needed: the fix is a code gap. Suggested follow-up: I3 FAILs when two points of one route disagree on `kk_route_kind` (name the route and both values), with one unit test; a small story or a story 041 add-on, at the owner's call.

## Open questions added 2026-12-06 (story 035 reviews)

- **Step-up rule coverage (ADR-0003 §5 wording).** ADR-0003 §5 says anything a kart cannot climb "must be
  on the wall layer" across the drivable surface; ADR-0005 I16 and story 035's `mesh.step_up` check only
  the route line. The frozen Castle Circuit and Dungeon Depths have 6-14 off-line rises of 0.8-9.2 m (deck
  folds and stacked decks), so a whole-road FAIL would fail both. Story 035 FAILs on the route line and
  WARNs (`mesh.step_up_road`) on the rest, with the verdict a key in `tools/track_check_mesh.json` so an
  authored track can be held to FAIL without a code change. Coordinator decision under delegation, for
  owner review: keep line FAIL + road WARN for the legacy tracks (Recommended), or require whole-road FAIL
  for Blender-authored tracks from story 042 on.
- **Slope limit:** story 035's `mesh.slope` stays NOT_ASSESSED until `adr-0003-slope-limit.md` is decided.

## ADR text drift noted 2026-12-06 (story 042 reviews; the ADRs are not edited here)

- **ADR-0005, Migration Plan "Legacy tracks" (about line 596)** still says the ADR-0001 §9 amendment is
  "pending owner approval"; ADR-0004 §15 records it approved on 2026-11-22. Update ADR-0005's line when its
  amendments are next touched.
- **ADR-0004 §15** says `tools/blender/legacy_to_blend.py` "reads the extractor JSON". Since story 042 it reads
  the *blend source*, which `tools/legacy_blend_source.gd` writes from the extractor JSON through the story-034
  generator-course path (story 042 decision D11), so the `.blend` reproduces the generator course instead of
  re-deriving it in Python. Update §15 when its amendments are next touched.
- **Shared waiver schema.** `adr-0004-per-track-first-corner.md` defines `legacy_track_waivers.tres` once;
  `adr-0005-i9-wall-route-distance.md` uses the same file with a per-mesh entry.
