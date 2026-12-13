# Proposal: ADR-0003 §5, a ground ray that misses is retried at four tiny offsets

**Status:** Accepted (owner, 2026-12-13). Applied as ADR-0003 v7 by the coordinator. Written by Claude (coordinator), 2026-12-13, from the story 070 AC2 measurement.
**Amends:** `docs/architecture/adr-0003-kart-physics-model.md`, §5 "Ground rays" and §10 "Tuning data" (the `KartPhysicsConfig` list).
**Related:** `adr-0005-i16-shared-edge-miss.md` (Accepted 2026-12-10). It fixed the same point miss in the import check I16 with the highest of five casts at 1 mm, and sent the run-time exposure to a measurement. That measurement is story 070.
**Affects:** story 070 AC3; `native/src/kart/kart_body.cpp` (`cast_rays`); `src/core/kart/kart_physics_config.gd` and `assets/data/core/kart_physics.tres` (one new field).

## Problem

A single straight-down ray can pass through a welded triangle edge, in a band a few tens of micrometres wide, and read the floor below the deck or nothing at all. ADR-0003 §5 casts one ray per probe point. Story 070 recorded every probe, every tick, in deterministic drives: three tracks, two vehicles, solo and in a 12-kart race, 3 laps each. The evidence is in `production/qa/evidence/core-rebuild-story-070/drive/`. Two runs are byte-identical, and the recorder does not change the simulation.

| Track | war_bike, solo | war_bike, 12 karts | armored_cart |
|---|---|---|---|
| test_track | 66 misses, **1 respawn** | 892 misses, **17 respawns** (10 of 12 karts fell) | 0 |
| castle_circuit | 0 | 6 low hits (5 to 13 cm below the deck), no takeoff | 0 |
| dungeon_depths | 0 | 0 | 0 |

- **test_track:** war_bike's two probes sit on its centre line. The autopilot drives along x = 0, which is a welded edge (triangles 700/1431 and 624/1355). When both rays miss in the same tick (first at tick 2038), the kart loses ground, falls through the deck and respawns. The miss band is about 20 µm wide and runs the whole length of the edge.
- **Castle:** the ray passes through a welded deck edge at z = 0.015 (triangles 47157/47158) and hits a ground plane 5 cm under the course (triangle 59187). The band is about 100 µm wide.
- **armored_cart** is untouched because its probes sit at ±0.75 m. Any kart whose probe tracks an edge line is exposed.

The cause inside Jolt's ray-versus-mesh test is not verified (as in the I16 proposal).

## Proposed rule

In `KartBody::cast_rays` (ADR-0003 §5), not in `cast_ground`:

1. Cast each probe's ray as today.
2. **Only if it gives no usable hit**, cast four more rays from origins offset by `ground_ray_retry_offset_m` (1 mm) along the body's +right, −right, +forward and −forward axes, in that order, with the same direction and length.
3. Keep the highest of those hits along up. Ties go to the first in that order. If all four miss, the probe misses, as today.
4. The function stays pure. It keeps no state outside the body state and allocates nothing.

Why each choice:
- **In `cast_rays`, not `cast_ground`.** The ADR-0002 `cast_ground` contract, story 067's oracle parity and CourseBuilder output stay unchanged, so there is no `BUILDER_VERSION` bump.
- **1 mm.** It is the I16 value. It is about 10 to 50 times the measured band widths (20 µm and 100 µm), far above the float32 step at track coordinates (about 1e-5 m at 100 m), and far below any real step. A 1 mm offset cannot cross a real gap or kerb wider than 1 mm.
- **Body axes, not world ±x/±z.** The offsets are always perpendicular to the cast, including on a bank or a wall (ADR-0009). World axes would sit almost along the ray when up is near horizontal. The body basis is simulation state, so the result stays deterministic.
- **Retry on every miss.** A kart landing on an edge line is covered, not only one that was already grounded. The cost is up to 5 casts per probe per tick for airborne karts. Story 070's "after" bench gains a jump-heavy case to measure it against the 0.3 ms collision budget.
- **The value is a new `KartPhysicsConfig` field, `ground_ray_retry_offset_m = 0.001`.** It is a global numeric guard, not a per-vehicle feel value, and the kart never reads `TrackImportLimits` (§5).

**Not covered: Castle's low hits.** The ray hits something, just lower: the floor plane 5 cm under the course. A retry on a hit would cost casts every tick, which threatens the collision budget. The effect measured is a 5-13 cm dip in one probe for single ticks, with no takeoff. The proposal sends it to the pipeline instead: remove or lower the floor plane under Castle's course (a tech-debt entry for the Castle source, stories 069/042), not a kart change.

## Proposed text (ready to paste)

**§5 "Ground rays"**, after the line "Each ray starts `probe_lift` above the probe point along up and is cast along `−up`, ...", add:

> - **Retry on a miss** (amended v7; story 070, `proposals/adr-0003-s5-ground-ray-retry.md`). A single ray can pass through a welded triangle edge in a band a few tens of micrometres wide. Story 070 measured war_bike falling through test_track's deck 17 times in a 12-kart race. When a ray gives no usable hit, four more rays are cast, offset by `KartPhysicsConfig.ground_ray_retry_offset_m` (1 mm) along the body's +right, −right, +forward and −forward axes, in that order, with the same direction and length. The highest hit along up is kept, and ties go to the first in that order. If all four miss, the probe misses. A ray that hits is never retried, so a low hit through an edge (Castle's 5 cm floor plane) is a content issue for the pipeline. `cast_ground` itself is unchanged (ADR-0002).

**§10, `KartPhysicsConfig` list**, add after `bot_push_mult`:

> - `ground_ray_retry_offset_m`, 0.001 m: the offset of the four retry casts after a ground-ray miss (§5). It is a numeric guard: far above the float32 step at track coordinates and far below a real step.

**Header**, a v7 note:

> This is **v7** (date of acceptance). §5 retries a ground ray that misses at four 1 mm offsets (`proposals/adr-0003-s5-ground-ray-retry.md`, story 070).

## Tests and evidence (story 070 AC3)

- **Unit:** a code-built pair of triangles with test_track's exact vertices (700/1431), cast at the recorded origin (-0.0000089, 0.5000001, 22.6078949). It must miss with one ray before the fix and hit after. If the miss does not reproduce off the package, use an integration case on the package and record why.
- **Drive:** re-run the story 070 drive runner. war_bike on test_track must give 0 misses and 0 respawns, solo and with 12 karts.
- **Mutant:** dropping the retry must be killed.
- **Determinism:** seeded runs stay bit-identical.
- **Golden:** the golden hash and the pinned traces are checked. A pinned run that drives war_bike across x = 0 on test_track could change. It may be re-captured only under the golden-hash policy: tick-by-tick evidence of the intended change, logged for the owner.
- **Bench:** the AC4 "after" bench, with a jump-heavy case added.

## Alternatives

1. **Highest of five on every cast** (I16's exact rule). This also catches low hits, but costs 5× the ground casts every tick, against the 0.3 ms budget. Rejected for now.
2. **Retry only if the probe hit on the previous tick.** Cheaper, but a kart landing on an edge line still falls through. Rejected.
3. **Fix `cast_ground` itself.** One fix would cover the kart, I16 and the builder, but it changes the ADR-0002 contract, story 067's oracle parity and `BUILDER_VERSION`. Rejected.
4. **Fix the content** (re-mesh test_track so no welded edge lies on a driving line). The edge is a normal mesh feature, and any track can have one under a racing line. Rejected as the fix; still useful for Castle's floor plane.
5. **World ±x/±z offsets, as I16 uses.** These are fine for a straight-down check at import. At run time up can tilt (banks, ADR-0009), so the offsets follow the body axes.

## If the owner rejects this

Story 070 AC3 stays open. The measured falls stay recorded in story 070's evidence, and war_bike keeps falling through test_track's centre-line edge.
