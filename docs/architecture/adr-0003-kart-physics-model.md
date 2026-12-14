# ADR-0003: Kart Physics Model

## Status
Accepted (owner, 2026-11-22)

## Date
2026-11-22

## Last Verified
2026-12-14

## Decision Makers
Drafted by engine-programmer (subagent, orchestrated run) from ADR-0001, ADR-0002 v5, ADR-0004, the amended performance budgets in `architecture.md`, the per-system profile of the frozen tick, and the frozen kart. The frozen sources were read for feel and for the network contact model only, never imported: `src/legacy/vehicle/kart_sim.gd`, `src/legacy/main.gd` (contacts, around lines 540-610).

This is **v5** (2026-12-10). Every v5 change is Accepted 2026-12-10 (Claude, under owner delegation; for owner review); status unchanged, still Accepted.

**Folded-in proposals** (the record of each is its file in `docs/architecture/proposals/`):
- §5 the drivable limit is `TrackImportLimits.ground_max_slope_deg`, 26.5° (`adr-0003-slope-limit.md`, story 039 D5);
- §7 an off-course, unlocated or relocated kart has no broadphase key (`adr-0003-s7-off-course-contact-key.md`, story 050 D5); since v6 that key feeds only the debug cull (§7, "Which pairs").
- §7 step 3 states the shipped window, 4.7 m, instead of the stale 2.0 m (noted in `adr-0005-sector-coverage-and-metric.md`).

**New amendments, decided 2026-12-10:**
- §8 frozen mode while sinking or falling (GDD P6): zeroed each tick, a fall keeps falling to `ground_y`, carried by the `sinking` flag, no per-tick hold events;
- Key Interfaces, `progress()` row: four new `PROG_FLAG_*` bits, and `PROG_LAP` is the ranking lap.

This is **v7.1** (2026-12-14): wording and a bound only, no behaviour change at the shipped value. §5 says a ray is retried when it has no usable hit (a hit on SURFACE_NONE is not usable), and `ground_ray_retry_offset_m` must be at most 0.01 m (owner answers at the story 070 close, 2026-12-14).

v7 (2026-12-13). §5 retries a ground ray that misses at four 1 mm offsets (`proposals/adr-0003-s5-ground-ray-retry.md`, story 070; owner approved 2026-12-13).

v6 (2026-12-13). §7 now tests all pairs; the course-distance cull is a debug seam only (`proposals/adr-0003-s7-all-pairs-contact.md`; owner decision 2026-12-11, story 050; wording approved by the owner 2026-12-13).

v4 came after two inputs.

**From the ADR-0006 TD review:**
- the event bits are pinned in a table, and the low 8 are on the wire, so renumbering them bumps VERSION;
- `KartSnapshot.accel` is renamed to `throttle`;
- `resolve_all` takes a contact-eligible mask;
- the remote broadphase uses the `distance` sampled at the drawn pose;
- stale bumps from before a teleport are dropped.

**From the Kart Physics GDD (`design/gdd/kart-physics.md`, Open decisions; options chosen by the owner's delegate and logged):**
- P1 wall rebound through `1 + (bump_knockback − 1) × bounce`, clamped to [1, 2] (C5 = B, 2026-12-03);
- P2 wall turnback;
- P4 each kart uses its own restitution, and each pair is resolved once;
- P5 the impact test is `>=`;
- P6 frozen mode;
- P8 the height gate uses the smaller value;
- P9 the hop is an explicit takeoff.

v3 came after the TD-ADR re-review of v2, which found the bar met. Three text fixes were applied:
- air events reach `drive()` through `DriveState` (§4 step 13);
- support velocity is converted on landing, and the one-tick carry after leaving a mover was dropped;
- the touch rule is `fraction == 1.0`.

The advisory items were also applied: who supplies `moved` and `safe`, the all-pairs fallback for self-crossing courses, the pair-order wording, and `CONTACT_POINT_EPSILON`.

v2 came after the first technical-director review (TD-ADR):
- **v1 CONCERNS applied:**
  - bump-loss ordering;
  - the owner-authoritative remote contact;
  - the parity noise floor;
  - the rotating-platform carry;
  - hop through the spring;
  - the step-up contract with ADR-0005;
  - housekeeping.
- **The TD approved both v1 deviations from the brief:**
  - the wall sweep runs before the ground cast;
  - the overlap push-out runs inside the slide loop.

The **godot-specialist** findings are folded into this same v2. Its probes ran on 4.8-beta3 and are kept in `prototypes/collision-spike/out/probe_adr3_{rest,math,api}.txt`:
- B1: `sweep_walls` returns at once on `started_inside` (ADR-0002 amendment);
- B2: the wall-top guard;
- S1: depth from the raw rest normal;
- S2: pose-delta carry;
- S3: unswept moves;
- S4: units for the safe fraction;
- S5: hop through `ride_velocity`;
- the verified engine facts and the minor items.

Acceptance needs the owner's confirmation.

## Summary
The rebuilt 3D core needs a kart body with these properties:
- it drives on Blender meshes through Track Collision (ADR-0002);
- it keeps the frozen kart's arcade feel and its owner-authoritative bump model;
- it runs headless and deterministically within 0.3 ms per tick for 12 karts;
- it leaves feel decisions (drift, boost, surfaces) to Driving & Drift.

This ADR chooses a **custom kinematic `KartBody` (RefCounted)** in Core. Each tick, the Gameplay-layer **`DriveState` control law** gives it a `KartIntent`. The ADR fixes:
- the body state;
- the per-tick step order: a wall slide loop capped at 3 sweeps with bounded overlap push-out, then 2 to 4 ground rays, a single damped ride spring, and up from a smoothed normal;
- kart-vs-kart contact over all pairs (66 for 12 karts), with the snapshot written after contact;
- moving platforms carried by pose delta;
- a lap-time parity rule measured above the harness's own noise floor.

`CharacterBody3D` and `RigidBody3D` on Jolt are rejected.

## Engine Compatibility

| Field | Value |
|-------|-------|
| **Engine** | Godot 4.8-beta3 (Jolt Physics 5.6.0, through ADR-0002) |
| **Domain** | Physics |
| **Layer** | Core |
| **Knowledge Risk** | HIGH (post-cutoff, pre-release engine). This ADR's own code is mostly plain GDScript math (`Vector3`, `Basis`, `Quaternion`). Every engine physics call goes through ADR-0002's `CollisionQuery`. |
| **References Consulted** | `docs/engine-reference/godot/VERSION.md`. ADR-0001 §3, §5, §6, §8. ADR-0002 v5 (its "Verified on 4.8-beta3" list). `production/qa/evidence/core-rebuild-story-001/perf-per-system.md`. `docs/engine-reference/godot/modules/physics.md` was read by the godot-specialist and holds nothing on these points. godot-specialist probes on 4.8-beta3: `prototypes/collision-spike/out/probe_adr3_rest.txt`, `probe_adr3_math.txt`, `probe_adr3_api.txt` |
| **Post-Cutoff APIs Used** | None directly. Used indirectly through `CollisionQuery`: `intersect_ray_into`, `cast_motion_into`, `get_rest_info_into` (4.8, verified by ADR-0002). |
| **Verified on 4.8-beta3 (godot-specialist probes)** | (1) Rest geometry is exact for face and edge contacts: the point lies on the surface within 4.8e-6 and the depth is right within 6.7e-6. At an inner corner, rest returns only the deepest contact, so a corner takes 2 push-out sweeps. (2) `PhysicsGetRestInfoResult3D` has no depth field, so depth is computed (§6). (3) The cast is blind from an overlapped start (probe F), so `sweep_walls` returns at once on `started_inside` (ADR-0002 v5 amendment). (4) A `Basis` rebuilt from up and heading stays orthonormal without `orthonormalized()` (3.6e-7 over 36k ticks), and `basis.y` equals `up` exactly. (5) No per-space step method exists (ClassDB). (6) `Geometry3D.get_closest_points_between_segments` allocates (88 B per call). The GDScript helper is allocation-free. `get_closest_point_to_segment` returns a `Vector3` and does not allocate. (7) Debug-build costs: up slerp plus basis rebuild 0.41 µs per kart; contact about 0.4 µs per pair (about 6 µs for fewer than 15 pairs). |
| **Verification Required** | (1) The cost of body + `drive()` for 12 karts, measured in story 022's first slice. (2) How often the wall-top guard (§6) fires on real tracks, counted by story 022. |

## ADR Dependencies

| Field | Value |
|-------|-------|
| **Depends On** | ADR-0001 (Accepted): axes, `Basis` orientation, per-body gravity, `SIM_DT`, tick time `t = n × SIM_DT`, slot step order, RNG streams, teleport flag, `assets/data/core/` forks. ADR-0002 v5 (Proposed, must be Accepted first): `CollisionQuery`, `GroundHit`, `WallHit` (`started_inside`, `collider_velocity`), `QueryCursor`, `mover_pose`. ADR-0004 (Proposed, must be Accepted first): `CourseProgress.s` / `distance` for the broadphase. ADR-0005 (Proposed): the generator bake path for the parity harness's meshes, and the step-up rule in `track_check` (§5). |
| **Enables** | ADR-0006 (network snapshot for 3D: encodes the `KartSnapshot` fields defined here and carries `distance` for ranking and the debug contact cull). ADR-0009 (anti-gravity and wall-riding: changes only the per-body gravity and the up target). ADR-0010 (ghosts record `KartSnapshot` streams). |
| **Blocks** | Story 022 (kart physics on the mesh). The Driving & Drift migration story. Fall & Respawn, Track Features (ramps, cannons) and Track Hazards (mover hits) on the new core. |
| **Ordering Note** | ADR-0002 hands three choices to this ADR: overlap resolution, the sweep shape and radius, and the slide-loop cap. They are decided in §5 and §6. The per-system budget amendment to `architecture.md` (2026-11-22) has landed: kart physics and driving 0.3 ms, kart-vs-kart contact 0.2 ms, p95 for 12 karts. **Requirement on ADR-0005:** `track_check` must enforce the step-up rule of §5. |

## Context

### Problem Statement
The frozen kart (`KartSim`) is a 2.5D kinematic model on the XZ plane. It uses a height spring and asks a spline `TrackModel` for road, walls and decks. The rebuild drives on triangle meshes baked from Blender (ADR-0005), with real 3D slopes, banks, decks and loops. Anti-gravity (ADR-0009) comes later.

The kart body must decide five things each tick:
- how to move;
- what it stands on;
- how it meets walls and other karts, including karts owned by other PCs;
- how it rides moving platforms;
- how it flies and lands.

It must also keep the feel the owner tuned over stories 001-011. Story 022 cannot start until these choices are fixed, and Driving & Drift cannot be migrated until its boundary with the body (`KartIntent`) is fixed.

### Constraints
- Architecture Principle 1: simulation objects are `RefCounted`, independent of the SceneTree, and testable headless.
- ADR-0001: fixed `SIM_DT` with catch-up ticks; same-machine determinism; slot step order; pairs i < j; no global RNG; no stored scalar yaw; no hard-coded `Vector3.DOWN`.
- ADR-0002: all geometry goes through `CollisionQuery` on a private, inactive Jolt space. Up to 3 sweeps per kart per tick fit its budget. Jolt casts ignore start overlaps. Steep ground never blocks a kart: walls are a separate layer.
- Each PC simulates its own karts; remote karts are interpolated, never simulated (`architecture.md` Data Flow 3).
- Engine code (`src/core/`) must never depend on gameplay code (`src/gameplay/`) or networking code (`src/networking/`).
- New code must not reference `src/legacy/` or read a frozen `.tres` instance.
- `VehicleStats` (`src/data/`) may change only additively.

### Requirements
- Same feel as the frozen kart, held to the parity rule in Validation Criteria:
  - acceleration to a cap that boosts never exceed;
  - grip lerp, which gives the drift slide;
  - wall scrape and wall impact;
  - bump knock with the speed loss read on the next tick;
  - the owner-authoritative remote bump;
  - ride spring, takeoff and landing;
  - slope gravity along the road only.
- Variable up vector: banks, ramps, and loops later.
- Moving and rotating platforms; moving obstacles.
- Budgets, p95 for 12 karts: kart physics and driving 0.3 ms per tick; kart-vs-kart contact 0.2 ms per tick.
- Bounded allocation, zero in steady state.
- A `KartSnapshot` per tick for presentation, the network (ADR-0006) and ghosts.

## Decision

### 1. Model: custom kinematic body plus a control law
- **`KartBody`** (`src/core/kart/`, `RefCounted`, Core) owns the physical state and the step:
  - integration;
  - ground and wall queries;
  - suspension, air and landing;
  - overlap resolution;
  - wall response;
  - knock;
  - contacts.
- **`DriveState`** plus the **`drive()` control law** (`src/gameplay/driving/`, Gameplay) owns every feel decision:
  - steering curve;
  - drift start, lock and end;
  - drift tiers and charge;
  - boost and the speed cap;
  - start boost and stall;
  - spin and hit slowdowns;
  - surface effects and slick tails;
  - air yaw control;
  - trick arming and the trick boost.
- **The boundary is one Core-owned type, `KartIntent`.** Driving writes it and the body reads it. The body never reads `DriveState`, `DriverInput` or `SurfaceType`. Driving never calls `CollisionQuery`; it reads `KartSnapshot` only.
- **Speed ownership:**
  - Driving computes the commanded signed speed along the heading for this tick, `target_speed`. It starts from `snapshot.speed`, which already includes this tick's received bumps (§4 step 1) and last tick's wall and local bump losses. It applies throttle, brake, coast, the cap, overspeed decay, surface drag, spin drag and slowdown: the frozen `_update_speed` minus slope gravity.
  - The body adds slope gravity and applies wall and bump losses. The result is the new `speed`.
  - One integrator of speed per tick, and every physics loss is read by the next `drive()`, as in the frozen kart (`_take_bump` lands the loss on `speed`, and the next tick reads it).

### 2. `BodyState` fields (inside `KartBody`)

| Field | Type | Meaning |
|---|---|---|
| `position` | `Vector3` | Ride point: the kart origin at ride height above the contact plane |
| `basis` | `Basis` | -Z heading, +Y up. Rebuilt every tick from `up` and heading (§4), so it is orthonormal and up is exact |
| `gravity` | `Vector3` | Per body (ADR-0001 §3). Default `-world_up × air_gravity`. ADR-0009 changes it |
| `velocity` | `Vector3` | Driving velocity relative to the support, excluding `knock` and the support's motion |
| `speed` | `float` | Signed speed along the heading (what Driving reads) |
| `knock` | `Vector3` | Bump knock and mover shove on the up plane. Decays at `bump_knock_decay` and is capped at `bump_knock_max` |
| `pending_push` | `Vector3` | Kart-vs-kart separation decided last tick, swept with this tick's motion (§7) |
| `ground_normal` | `Vector3` | Smoothed contact normal (the up target when grounded) |
| `ride_offset`, `ride_velocity` | `float` | Spring state along up: gap above ride height, and its rate |
| `grounded` | `bool` | |
| `air_time` | `float` | |
| `hop_airborne` | `bool` | This flight started from a hop alone (§3), so it never counts as trick airtime |
| `support_id` | `int` | `GroundHit.collider_id`: 0 = static, otherwise a mover id |
| `support_velocity` | `Vector3` | Point velocity of the support at the contact (landing impact, momentum on leaving) |
| `surface_id` | `int` | Majority surface of the ground hits; ties go to the lowest probe index; kept while airborne. Starts at 0 (road) |
| `last_heading` | `Vector3` | Fallback for a degenerate heading projection (ADR-0001 §3) |
| `wall_cooldown`, `wall_slide_time` | `float` | Frozen wall-impact timers |
| `bump_cooldown` | `float` | Gates the speed loss and the `bumped` signal, as in the frozen kart |
| `pair_bump_mag`, `pair_bump_timer` | `PackedFloat32Array` | One entry per racer slot (sized from `RacerRegistry` capacity at race start). The max-merge dedup memory (§7), replacing the frozen `Dictionary` |
| `events` | `int` bit flags + payload floats | Accumulated from the start of tick n (received events) through contact. The bit numbers are pinned in the §8 table, and the low 8 bits go on the wire. Cleared only after the end-of-tick snapshot is written (§4) |
| `mode` | `int` enum | `ACTIVE` or `FROZEN` (sinking or falling; Fall & Respawn owns the rule, §8) |
| `turnback_rate`, `wall_tangent` | `float`, `Vector3` | Frozen wall turnback (§5): rad/s and the target direction on the up plane |
| `last_teleport_tick` | `int` | Tick of the last respawn, launch or resync hold. Received bumps from an earlier tick are dropped (§7) |
| `tick` | `int` | Last stepped tick |

The scalar yaw is derived only (`yaw_derived()`), as ADR-0001 requires.

### 3. `KartIntent` (Core type, written by Driving each tick)
| Field | Meaning |
|---|---|
| `yaw_rate` | rad/s about the body's up. Ground or air rate; Driving chooses it from `snapshot.grounded` |
| `target_speed` | m/s, signed, along the heading (§1) |
| `grip` | 1/s lateral grip rate. The body lerps the velocity toward `heading × speed` at `clamp(grip × dt, 0, 1)` (frozen model). Driving applies drift grip, surface `grip_mult` and bank gain. The body clamps it to `wall_slide_grip` while `wall_slide_time > 0`, because that is wall physics |
| `hop` | bool. **Explicit takeoff (GDD P9).** When grounded and `hop_speed > 0` (new `VehicleStats` field), the body sets `ride_velocity = hop_speed` and takes off at once: `grounded = false`, `hop_airborne = true`, `EV_TOOK_OFF` and `EV_HOP_AIRBORNE` set. **For that tick only, the ride clamp (`ride_max_gap`) is bypassed**. Otherwise the spring clamps the gap at 0.3 m, below the 0.45 m `air_takeoff_gap`, and a hop could never leave the ground. From the next tick on, the normal air path and landing apply. **`hop_speed` stays 0.0 (visual hop only) through parity.** A physical hop is the owner's decision after the A1 sign-off. If it is enabled, a flight that a hop alone started never counts as trick airtime. The trick window stays in Driving |
| `steer`, `throttle` | Pass-through to the snapshot, for audio and visuals. `steer` is in [−1, 1]. `throttle` is the signed `throttle − brake`, in [−1, 1] |

**DriveState persistence.**
- `DriveState` is one object per racer. It lives as long as the race and is owned by the racer's controller in Gameplay.
- It holds:
  - drift state, direction, time and tier;
  - boost, spin, stall and slowdown timers;
  - slick tail;
  - air yaw rate;
  - the since-hop timer and the trick-pending flag;
  - the previous drift button;
  - the start-boost level.
- It is reset by the respawn and start events only.
- Boost pads, trick boost on landing and surface changes enter through `drive()`'s inputs:
  - the pad test result;
  - the took-off and landed events (airtime, impact, `hop_airborne`), which the controller copies into `DriveState` at §4 step 13. `drive()` does not read them from `snapshot.events`;
  - `snapshot.surface_id`, looked up in the core `SurfaceSet` (ADR-0002).
- `drive()` takes the surface from the caller as an id argument: `drive(input_row, surface_id, dt)` (the as-built signature, as in the native class listing under Key Interfaces). The state, vehicle stats and speed snapshot live inside `DriveState`.
- **Amended 2026-12-03 (owner approved 2026-12-03, story 011 close):** this line said `drive(state, input, snap, stats, surface, dt, out)`. It now matches the as-built `drive(input_row, surface_id, dt)` that the native class listing under Key Interfaces already had. No behaviour changed.

### 4. Per-tick step order
**Choice for bump-loss ordering:** the final snapshot is written **after contact**, and it is **refreshed after the queued remote events are applied**. With this, `drive()` always reads the body's current speed, and no bump loss (local or remote) or `bumped` bit is lost. Driving keeps reading `KartSnapshot` only.

**Amended 2026-11-22 (ADR-0007): the steps below run natively as eight `RaceSim` stage calls; the order is unchanged.** `RaceSim` owns all state and refuses a stage called out of order. The composition root does the network I/O between the calls (ADR-0006).

| Stage call | Steps below |
|---|---|
| `begin_tick(tick)` | start (native computes `t = tick × SIM_DT`; applies the `hold` mask) |
| `apply_events(headers, payload)` | 1 |
| `step_drive(driver_input_packed)` | 2 |
| `step_bodies()` | 3 to 9, then **course progress for that slot** (step 10's `CourseProgress` update, per slot after each body step). Progress stays before contact: contact reads no progress since v6, but ranking, the wire and the debug cull do (§7) |
| `set_remote(remote_snaps_packed, contact_eligible_mask)` | inputs of 11 (from `RemoteKartSet.sample_into`) |
| `step_contact()` | 11 and 12 |
| `step_progress_items_hazards()` | 13, plus ranking, laps, respawn and items |
| `end_tick()` | swaps the double-buffered outputs |

`safe` (step 10) is decided in native code from the surface id; `KartIntent` is internal to native code. FROZEN stays with Fall & Respawn (§8). The countdown and the resync hold use `hold(slot_mask)`: the pose is held and the body does not integrate, but driver rows still reach `DriveState`'s start logic (start boost). `place()` is for the start grid and debug only. The teleport epoch stays with ADR-0006's GDScript sender; native code only sets `teleported`.

For tick n, for each racer simulated on this PC, in `RacerRegistry` slot order (ADR-0001 §6):

1. **Received events.**
   - Remote `KartEvent`s queued since the last tick are applied through `apply_event` (§7, §8). This is the frozen `apply_received_bump`: a max-merge knock, and the speed loss behind `bump_cooldown`.
   - Then `snapshot(snap)` is **refreshed**. It now carries the reduced `speed` and the `bumped` bit.
2. **Intent.** The controller calls `drive()` with that snapshot and writes the `KartIntent`.
3. **Integrate.**
   1. Rotate the heading about `up` by `yaw_rate × dt`.
   2. When grounded:
      - set `speed = target_speed + slope_gravity × ĝ·heading × dt`, where ĝ is the unit gravity and the heading lies on the up plane (frozen slope term; lateral slope adds nothing);
      - lerp `velocity` toward `heading × speed` by grip;
      - remove the velocity component along up.
   3. When airborne: `velocity += gravity × dt`. There is no grip, throttle or drag (frozen).
   4. The motion is `(velocity + knock) × dt + pending_push + carry`.
      - `carry` is the support's pose-delta displacement while the kart stands on a mover (§9). Otherwise it is 0.
      - On a rotating mover, `velocity` is also rotated by `D.basis` each tick, so it stays fixed relative to the platform.
      - There is no carry after leaving a mover. The support's velocity is folded into `velocity` once at takeoff (§5), so a carry term would count it twice.
4. **Wall sweep slide loop** (§5). A sphere is swept from the current to the proposed point. Up to `slide_max_sweeps` (**3**) sweeps run, and the `started_inside` overlap resolution happens inside the loop (§6).
5. **Ground cast** (2 to 4 rays, §5) at the resolved point.
6. **Suspension, air and landing** (§5). The moves after the sweep are **not swept**: the ride spring's move along up, the landing snap and the up slerp. An overlap they create is resolved on the next tick as `started_inside`, by the unconditional rest check at `from` (ADR-0002) and §6. Story 022 counts `started_inside` by cause (wall start, mover, unswept move).
7. **Up and basis.**
   - Smooth the up: `up = up.slerp(target, 1 − exp(−up_smoothing × dt))`.
     - When grounded, the target is `ground_normal`.
     - In the air, the target is `−gravity.normalized()` and the rate is `air_up_smoothing`.
     - **Antiparallel guard:** if `up.dot(target) < UP_ANTIPARALLEL_DOT` (a named const, −0.9999), the slerp axis is undefined. Instead, `up` is rotated about the heading axis by the same fraction of π.
   - Rebuild the basis (keeps up exact; plain Gram-Schmidt would keep X):
     - `heading = (−basis.z − up × (−basis.z·up))`, normalised. If its length is below `HEADING_EPSILON`, use `last_heading`.
     - `z = −heading`
     - `x = up.cross(z)`
     - `basis = Basis(x, up, z)`
8. **Timers and knock decay.** Wall and bump cooldowns, the pair timers, and `knock *= exp(−bump_knock_decay × dt)`.
   - **Amended 2026-12-03 (owner decision "siga suas decisões" 2026-12-03, story 014):** the two wall timers, `wall_cooldown` and `wall_slide_time`, do not age here. They age once per tick after integration (step 3) and before the wall phase (step 4). That is the only order that meets kart-physics AC-4 (a new impact exactly 0.5 s = 30 ticks after the last one) and the 0.25 s (15-tick) slide-grip clamp of AC-5. The bump cooldown, the pair timers and the knock decay stay at this step.
9. **Pre-contact snapshot.** `snapshot(snap)`. Contact and progress read this snapshot.

After every simulated kart has stepped:

10. **Course progress.** `CourseData.progress` runs per kart, in slot order (ADR-0004). Its two inputs:
    - `moved` comes from the body: `KartSnapshot.moved` is the length of this tick's actual displacement, and it is 0 on a teleport;
    - `safe` (grounded on a road surface, outside any hazard) is decided by the composition root, because surface classes are Gameplay knowledge (`SurfaceSet`).
11. **Kart-vs-kart contact** (§7).
    - It reads only pre-contact snapshots: local karts from step 9, remote karts from the sampled remote poses.
    - Results still depend on pair order, through the max-merge dedup and the knock cap. Determinism comes from the fixed ascending (i, j) pair order (§7).
    - It writes speed loss, knock, `pending_push` and the `bumped` bit into the local bodies.
12. **End-of-tick snapshot.** `snapshot(snap)` again, for every simulated kart. Then `events` is cleared. Presentation, `SnapshotCodec` (ADR-0006) and ghosts copy this snapshot.
13. **Same-tick local effects.**
    - Hazard hit tests (the victim decides) and pad tests run on the end-of-tick snapshot.
    - A spin or sink starts this tick, which matches the frozen behaviour (`architecture.md` Data Flow 1).
    - **Air events.** The controller copies the took-off and landed events from the end-of-tick snapshot into `DriveState`, the same way pads reach Driving:
      - took-off arms the trick when the hop came inside `trick_window` (frozen `kart_sim.gd:916`);
      - landed carries airtime, impact and `hop_airborne`, and pays the trick boost (frozen `_land`, `:931`).
      - This is the **only** path by which air events reach Driving. `events` is cleared after step 12, so `drive()` never sees these bits in the snapshot.
    - All these effects reach Driving through `DriveState` and the next `drive()`.

**Deviations from the brief's suggested order (approved by the TD in TD-ADR v1):**
- **Walls are swept before the ground cast.** If rays are cast at the point before the slide, a kart pressed against a wall reads the ground on the other side of it (a lower road, a drop, or nothing). That gives false takeoffs and wrong surface ids.
- **The push-out runs inside the slide loop** (§6), not as a pass after it. The cast ignores a start overlap, so it would carry the kart deeper first.

### 5. Queries, suspension, air
- **Sweep shape:**
  - a **sphere** of radius `VehicleStats.radius` (cart 1.0 m, bike 0.85 m, as in the frozen wall clamp);
  - centred at `position + up × sweep_center_height` (new field, default = the radius);
  - one `SphereShape3D` per `QueryCursor` (ADR-0002).
  - Walls are on their own layer, so the sphere never catches the ground.
- **Slide loop:**
  1. Sweep from `from` to `to`.
  2. On a hit:
     - move along the motion by `max(fraction × L − wall_skin, 0)` metres (`fraction` is the `WallHit` field), where L is the length of the remaining motion and `wall_skin` defaults to 0.02 m;
     - take the wall normal projected onto the up plane, normalised (a wall never lifts or presses the kart);
     - remove the normal component from the remaining motion, measured relative to the wall's `collider_velocity` for movers;
     - sweep the remainder.
  3. The **first** contact each tick that moves into the wall (`v_into > 0`; a resting contact does not use it up, amended 2026-12-03) runs the frozen wall response on `speed` and `velocity`:
     - the angle between the velocity and the wall tangent;
     - impact when `angle >= wall_impact_threshold_angle` (`>=`, as frozen; GDD P5) and the cooldown allows: speed loss, `wall_slide_time`;
     - otherwise scrape drag, scaled by the `WallAttrSet` entry for `wall_attr` (ADR-0002);
     - **rebound (GDD P1):** `velocity −= n_h × into × (1 + (bump_knockback − 1) × bounce)`.
       - `into` is the into-wall speed.
       - `bump_knockback` is the per-vehicle frozen field: 1.4 for the cart and 1.9 for the bike, so the effective rebound is 0.4 and 0.9 of the into-wall speed.
       - `bounce` is the wall attribute's value (default 1.0).
       - With bounce 1.0 this is exactly the frozen `velocity -= outward × into_wall × bump_knockback`. With bounce 0 the kart only loses its into-wall component.
       - **Amended 2026-12-03 (owner, Track Collision open decision C5 = option B):** the factor `1 + (bump_knockback − 1) × bounce` is clamped to [1, 2]. A kart never keeps any into-wall speed, and never leaves faster than it arrived. Example: cart (1.4) on a bounce-10 wall gives 1 + 0.4 × 10 = 5.0, clamped to 2, a rebound of 1.0 × the into-wall speed.
     - **turnback (GDD P2):** set `turnback_rate = lerp(wall_turnback_min_rate, wall_turnback_max_rate, clamp(angle / wall_impact_max_angle, 0, 1))`, 30-90°/s (frozen `_wall_contact`).
       - While touching a wall, or while `wall_slide_time > 0`, with `speed > 0`, the body turns the heading about up toward `wall_tangent`. That is the wall tangent on the up plane closest to the heading, and the turn is at most `turnback_rate × dt` per tick.
       - The rate resets to 0 on a tick with no wall contact and no slide time.
       - The frozen kart turned toward the road tangent. The wall tangent is its mesh equivalent, and it protects the parity "no wall-stuck" check.
     The remaining motion loses its into-wall component.
  4. **Touch rule:** a hit with `fraction == 1.0` (and `started_inside = false`) is a **touch**. Per the ADR-0002 amendment, this is how a clear cast with a rest hit at `to` is reported. A touch is handled like this:
     - the kart moves the full motion;
     - there is no slide;
     - the wall response runs as a scrape, if this is the first contact this tick;
     - the velocity loses its into-wall component.
  5. When the cap is reached, the remaining motion is dropped and the kart stays at the last safe point. Worst case 3 sweeps, as ADR-0002 budgets.
- **Ground rays:**
  - **4 rays at the wheel contact points.** These are a new per-vehicle field `ground_probe_points: PackedVector3Array` in kart-local metres. The default is the 4 wheel positions of `VehicleVisualStats` (±0.75, −0.7 / 0.75).
  - A vehicle may list **2 or 3** (the war bike: 2 on the centre line, plus a centre ray if testing shows rocking).
  - Each ray starts `probe_lift` above the probe point along up and is cast along `−up`, with `max_dist = probe_lift + air_takeoff_gap + ride_snap_margin`.
  - **Retry on a miss** (amended v7; owner, 2026-12-13; story 070, `proposals/adr-0003-s5-ground-ray-retry.md`). A single ray can pass through a welded triangle edge in a band a few tens of micrometres wide. Story 070 measured war_bike falling through test_track's deck 17 times in a 12-kart race. When a ray gives no usable hit, four more rays are cast, offset by `KartPhysicsConfig.ground_ray_retry_offset_m` (1 mm) along the body's +right, −right, +forward and −forward axes, in that order, with the same direction and length. The highest hit along up is kept, and ties go to the first in that order. If all four miss, the probe misses. A ray with a usable hit is never retried (a hit on SURFACE_NONE is not usable, so it is retried; a retry hit on SURFACE_NONE is not kept), so a low hit through an edge (Castle's 5 cm floor plane) is a content issue for the pipeline. `cast_ground` itself is unchanged (ADR-0002).
  - From the hits:
    - **contact height** = the mean hit offset along up;
    - **contact normal** = the normalised sum of the hit normals;
    - **surface id** = the majority;
    - **support** = the collider id and point velocity of the hit nearest the centre of mass (ties go to the lower probe index).
- **Step-up contract with ADR-0005:**
  - The **maximum step-up height is `probe_lift`** (default 0.5 m).
  - **The drivable limit is `TrackImportLimits.ground_max_slope_deg`**, default **26.5°** (amended v5; Accepted 2026-12-10, Claude, under owner delegation; for owner review; story 039 D5, `proposals/adr-0003-slope-limit.md`). It must be below the ray-reach bound atan(`probe_lift` / (`max_speed` × `boost_speed_mult` × `SIM_DT`)), taken as the minimum over the core vehicles (40.5° today, a first-order bound to be probed before it is relied on), and below acos(`wall_flat_normal_y`); the import refuses a limits instance that breaks either (NOT ASSESSED under I2). The value lives in `TrackImportLimits` because it is a content contract hashed into `bake_key`, not a body parameter: the kart never reads it. 26.5° is what I16 already enforced at 1 m sampling (atan(0.5 / 1.0) = 26.57°), so no fixture gains a FAIL. Rejected: 40° (needs the probe first and a change to the sampled-step clause); 45°, the Godot `floor_max_angle` default (above the kart's ray reach at boost).
  - Anything a kart must not climb, whether a rise taller than `probe_lift` or ground steeper than `ground_max_slope_deg` whose vertical extent is above `probe_lift`, **must be on the wall layer**. A steep riser no taller than `probe_lift` (a kerb) is climbed by the step-up and may stay ground. (Wording aligned 2026-12-11 with ADR-0005 §5 I16 v3.4, which already states this height test; coordinator decision D10, story 069, Claude, under owner delegation; for owner review. The story 035 mesh `track_check` `mesh.slope` follows the same rule.)
  - **ADR-0005's `track_check` must enforce this** on every baked track. This is a requirement on ADR-0005.
  - A ground step taller than `probe_lift` is invisible to the rays from below and is not swept. Without the check, it would either be climbed through or tunnelled.
- **Suspension (decision: a single damped spring; not a fixed ride height, not per-wheel springs):**
  - The ride offset along up follows the contact plane through the frozen spring:
    - `ride_spring` 900, `ride_damping` 42;
    - target velocity clamped to `ride_max_target_speed`;
    - clamped between 0 (never below the support) and `ride_max_gap` 0.3.
  - Pitch and roll come only from the smoothed normal.
- **Takeoff:**
  - The kart leaves the ground when no ray hits, or when the gap above the contact plane exceeds `air_takeoff_gap` (0.45). A hop is an explicit takeoff on the same tick (§3, P9), not a takeoff through the gap test (amended 2026-12-03, story 015).
  - On a mover, the support's point velocity is folded into `velocity` once, so the kart keeps the platform's momentum.
  - The took-off event is set.
- **Landing:**
  - When airborne and the gap reaches 0 or less, the kart snaps to the plane. (Amended 2026-12-03, story 015: "0 or less" is `gap <= LANDING_GAP_EPSILON` = 1e-4 m, a numeric guard: float32 rounding left the kart 1.5e-8 m above the plane on the touchdown tick, which delayed the landing one tick and broke kart-physics AC-11's impact tolerance.)
  - The impact speed is the into-ground speed relative to the support.
  - On a mover, the up-plane part of `support_velocity` is subtracted from `velocity`, so `velocity` becomes relative to the support again. The carry (§9) moves the kart with the platform from then on.
  - The velocity component along the new up is removed. Only then is `speed` taken: `speed` = velocity·heading.
  - The landed event carries airtime, impact and `hop_airborne`. Driving pays the trick boost from it.
- **Up smoothing:**
  - `up_smoothing` (ground) and `air_up_smoothing` are new per-vehicle fields.
  - Defaults are the frozen visual `surface_tilt_smoothing` 14 / `tilt_smoothing` 5. Physics now uses them: banking is physical (ADR-0001 §4).

### 6. Overlap resolution (`started_inside`)
- **Contract (ADR-0002 v5 amendment, quoted from the coordinator's brief):** "When `started_inside` is set (by the rest check at `from` or by the analytic mover overlap), `sweep_walls` returns true at once. Point, normal, wall_attr, collider_id and collider_velocity come from the overlap, `fraction` = 0, and no cast runs. When a static wall and a mover both overlap, the deeper one wins." The reason is probe F: the cast is blind from an overlapped start.
- Inside the slide loop, such a result triggers a push-out. Definitions: c = sphere centre, p = `hit.point`, n = raw rest normal, `n_h` = n projected onto the up plane, r = sweep radius.
- **Wall-top guard (checked first):**
  - It applies if `|n_h| < WALL_NORMAL_MIN` (a named const, 0.3) or `|c − p| < CONTACT_POINT_EPSILON` (a named const, 1e-4 m; a numeric guard, not tuning).
  - Then there is no horizontal push-out and no wall response on this sweep. The kart is over a wall top, and the ground cast or Fall & Respawn handles it.
  - The `depenetrated` event is still set, with a guard cause, so story 022 can count it.
  - The loop goes on with the remaining motion.
- **Push-out (otherwise):**
  - depth `d = r − (c − p)·n`, using the **raw** rest normal;
  - `from` moves along `n_h.normalized()` by `min(d / (n·n̂_h) + wall_skin, max_depenetration_per_tick)`, where n̂_h is the unit `n_h`. The division turns the depth along n into the horizontal distance that clears it, which is right on sloped walls and edges (probe C). The cap defaults to 0.25 m, which is 15 m/s, below the cart's max speed;
  - the velocity loses its into-wall component;
  - the `depenetrated` event is set;
  - the loop retries from the corrected point. The retry counts against the 3-sweep cap.
  - Rest reports only the deepest contact (verified), so an inner corner takes 2 push-out sweeps. A deeper overlap keeps being pushed on following ticks.
- **Movers that move into the kart:**
  - the same push-out applies;
  - the into-kart component of the mover's `collider_velocity` is added to **`knock`**, not `velocity`, and is capped at `bump_knock_max`, so a swinging hammer shoves the kart and the shove fades like a bump instead of becoming driving speed.
  - Whether the hit also spins the kart is Track Hazards' call (`HazardEffect`).
- A kart whose centre has passed fully behind a one-sided wall is not seen by the rest check (`backface_collision = false`). That case is left to Fall & Respawn, through `CourseProgress` and route `outside`. Story 022 measures how often it happens.

### 7. Kart-vs-kart contact
This section ports the frozen owner-authoritative model (`main.gd` `_resolve_kart_contacts`, `_separate_karts`, `_push_of`, `_on_bump_received`; `kart_sim.gd` `resolve_kart_contact`, `_take_bump`) into 3D.

- **Shape:** each kart is a segment of half-length `bump_half_length` along its heading, inflated by `bump_radius`.
  - Closest points between segments come from an allocation-free helper in `src/core/kart/`.
  - **Vertical gate:** if `|d·up_i| > min(bump_max_height_diff_i, bump_max_height_diff_j)`, there is no contact (decks, jumps). It uses the smaller of the two values, which is symmetric and frozen (`levels_apart`; GDD P8).
  - The contact normal is projected onto the up plane of kart i.
- **Which pairs:**
  - A pair is resolved only if **at least one kart is simulated on this PC**. Pairs of two remote karts are skipped.
  - **The frozen 50/50 display-only push between two remote karts is dropped.** So is the display-only pass that drew a remote kart aside from an own kart pinned against a wall.
    - Neither ever moved simulation state: each owner moves its own kart through the bump message.
    - If the owner sees remote karts overlapping after A1, a display-only offset may be added later in `RemoteKartView` (Presentation). It must never feed back into the simulation.
- **All pairs** (v6; owner decision 2026-12-11, `proposals/adr-0003-s7-all-pairs-contact.md`):
  1. Every pair `(i, j)` with i < j is a candidate each tick: 66 pairs for 12 karts. The two-remote skip above still applies.
  2. Candidates are resolved in ascending `(i, j)` order, for determinism (ADR-0001 §6).
  3. Karts excluded by the `contact_eligible` mask are skipped. The mask is set by the composition root. A kart is excluded (mask 0) when it is:
     - **STALE** (disconnected);
     - **EMPTY** (an unfilled slot);
     - remote and extrapolated past `contact_extrapolation_max` (0.1 s, a `NetConfig` value owned by ADR-0006);
     - in the body's frozen mode (§8), which covers sinking, falling and respawning karts.
  4. **Why not a course-distance broadphase.** It keyed karts on `distance mod lap` within a window of `2 × max(bump_half_length + bump_radius) + broadphase_margin` (4.7 m). Across the inside of a tight corner, two touching karts are up to 28 m apart in `s`. Castle Circuit missed 78 286 pairs at 12 sites (story 050). A window that held there would be about 30 m, which culls almost nothing. All pairs cost a worst p95 of 6 µs against the 0.2 ms budget.
  5. **Capacity.** The solver captures up to 32 slots (`CONTACT_MAX_KARTS`): at most 496 pairs, one 64-bit mask per slot. `candidates()` counts every captured pair except remote-remote, 66 for a full 12-kart grid. 32 karts were measured too: 32 karts stacked within 1.1 m, all 496 pairs hitting every tick, p95 at most 34.9 µs over 3 runs (story 050 review fixes, `castle/review/bench/`; RaceSim built directly on flat ground, because RaceMain allows only the course's 12 grid poses).
  6. **Debug cull.** The old cull stays behind `RaceSim.debug_set_broadphase(true)`, for tests of the key itself: lap wrap, unkeyed karts, `self_crossing`. It is off in every shipped build. The key rules it uses are the v5 text, kept in `proposals/adr-0003-s7-off-course-contact-key.md`. `self_crossing` and `broadphase_margin` have no effect on shipped contact. The debug cull, its key work per tick and these two fields are to be removed when story 050's corner evidence is no longer needed (tech-debt entry at the story 050 close).
- **Remote pose:**
  - A remote kart is tested at the **interpolated pose that `RemoteKartView` draws, sampled at the tick**: its buffer evaluated at `n × SIM_DT − view_delay`.
  - The composition root writes that sample into a `KartSnapshot` and passes it in. Core never references `src/networking/`.
  - `KartSnapshot.velocity` is the **total world velocity** (`velocity + knock + carry velocity`). That makes local and remote snapshots comparable, and the closing speed matches the frozen `velocity + knock` term.
- **Push weights:**
  - The push weight of a kart is its `bump_push_mult`.
  - It is multiplied by `KartPhysicsConfig.bot_push_mult` (**0.35**, forked from the frozen `assets/data/net/net_config.tres`) when that kart is a bot and the other is not: bots push humans less (frozen `_push_of`).
  - The bot/human flag comes from `RacerRegistry` and is passed in by the contact solver. The body does not know it.
- **Both karts simulated here:**
  - **Separation:** split by weight share (`share = other_push / (my_push + other_push)`), stored in each kart's `pending_push`, and swept with the next tick's motion (§4 step 3).
    - It is never written to `position`, so a shove cannot push a kart into or through a wall.
    - This replaces the frozen 3-pass `_separate_karts` with its wall re-clamps, which was 38% of the frozen tick.
    - The cost is an overlap that lasts at most one tick (16.7 ms).
  - **Knock, when the karts are closing:**
    - **each pair is resolved once** (the frozen kart resolved each ordered pair, so twice), and **each kart uses its own `bump_restitution`** (GDD P4):
      - kart i takes `−n × closing × share_i × (1 + bump_restitution_i)`;
      - kart j takes `n × closing × share_j × (1 + bump_restitution_j)`, where share_j = 1 − share_i;
    - strength is `closing / bump_full_impact_speed`;
    - the speed loss `bump_speed_loss × strength` applies behind each kart's `bump_cooldown`.
- **Against a kart another PC owns:**
  - (a) The local kart takes the **full separation** into its own `pending_push`. Only the **knock** is split by share.
  - The other kart's share of the knock (`n × closing × (1 − share) × (1 + bump_restitution_other)`, from its `KartContactShape`), the strength and the **tick** of detection go to its owner as a reliable `KartEvent` bump. The owner applies it at the **start of its next tick** (§4 step 1).
  - **The owner drops a received bump whose tick is earlier than its own `last_teleport_tick`.** A bump detected against a pose from before a respawn or resync must not shove the respawned kart. The bump's `tick` is the **tick of the remote record whose pose the detector sampled** (record a while lerping or holding, the newest while extrapolating; `RemoteKartView` returns it as the sampled snapshot's `tick`, ADR-0006 §4), not the detector's own tick `n`. A remote kart flagged `frozen` on the wire (ADR-0006) is not contact-eligible.
  - This keeps the frozen rule: local hits apply in the same tick, events from other PCs apply on the next tick.
- **Dedup: the frozen max-merge, not first-wins.**
  - For each other kart's slot, `pair_bump_mag` holds the largest knock magnitude felt from that kart within `bump_cooldown`.
  - A new impulse of magnitude m adds only the part above it: `knock += impulse × (m − already) / m`, then `pair_bump_mag = m` and the pair timer is reset.
  - This applies to local contacts and to received events alike, so a contact both PCs detect is felt once at its larger size.
  - The total knock stays capped at `bump_knock_max`.

### 8. Events and teleports
- `apply_event(e: KartEvent)` runs at the start of a tick only (§4 step 1) and is followed by a snapshot refresh. It covers:
  - bump (impulse, strength, from slot, tick) → dropped if `tick < last_teleport_tick`; otherwise max-merge knock, speed loss, `bumped` bit;
  - respawn (pose);
  - launch (velocity, for cannons);
  - hold, for a clock resync.
- Spin and hit effects go to `DriveState` through the controller, not to the body.
- **Frozen mode (GDD P6).** `BodyState.mode` is `ACTIVE` or `FROZEN`. Fall & Respawn sets it with `set_frozen(true)` when a sink or fall starts, and clears it on respawn.
  - While FROZEN, `step` runs no integration, no queries and no contacts.
  - `speed`, `velocity`, `knock` and `pending_push` are held at zero, and the snapshot is still written each tick.
  - **Fall & Respawn owns the rule for that time:** sink progress, the fall (the body's own FROZEN step, v5 below: no `place`, no `teleported` during the drop) and the respawn timing.
  - Received bumps are dropped while FROZEN.
  - Every place where the frozen kart's state is touched during a sink or fall (`kart_sim.gd` `tick()` top, `_respawn`) moves to Fall & Respawn.
  - **Amended v5 (decided 2026-12-10; Accepted 2026-12-10, Claude, under owner delegation; for owner review; Kart Physics GDD P6 = B, story 051 Q4).** A sinking or falling kart's body is in the `FROZEN` mode, set and cleared by Fall & Respawn. This refines the bullets above:
    - **Each tick** while FROZEN, `step` zeroes `speed`, `velocity` and `knock` (and `pending_push`), and runs no ground queries, no wall sweep and no contacts.
    - **Sink:** the pose is held.
    - **Fall:** the kart keeps falling under `air_gravity` to `ground_y`, then rests there, as the frozen kart did (`kart_sim.gd` `tick()`, the `FALL_KIND` branch). The vertical drop is the body's own step in FROZEN mode, not a per-tick `place`. Fall & Respawn supplies `ground_y` when it sets the mode, and its GDD defines it. This replaces "the fall pose (written through `place`)" above.
    - **Carried by the existing `sinking` snapshot flag** (`SNAP_SINKING`, ADR-0006 flags bit 1) while FROZEN, so no new snapshot field and no wire change are needed.
    - **No per-tick hold events.** Fall & Respawn sets the mode once when the sink or fall starts, and the respawn clears it.
    - Rationale: one mode bit in the body is the simplest rule; it needs no traffic per tick and no new state outside what the snapshot already carries.
    - Rejected: (A) the controller sends a `hold` each tick (an event per tick per sinking kart, and `hold` is the resync and countdown state, ADR-0007 §3, not this one); (C) a sink event that parks the body until respawn (a second parked state beside FROZEN, and it does not express a fall that keeps moving).
- **Respawn, launch and resync hold** set `teleported` in the next snapshot (ADR-0001 §8), and set `last_teleport_tick` to the current tick.
- **Event bits (`KartSnapshot.events`), pinned.** ADR-0006 sends the low 8 bits on the wire. **Renumbering, reusing or moving any bit 0-7 bumps the wire VERSION (ADR-0006).** Bits 8 and above are local only (tests, debug counters, story 022 statistics).

  | Bit | Name | Set by | Payload fields |
  |---|---|---|---|
  | 0 | `EV_TOOK_OFF` | §5 takeoff (also the hop takeoff) | — |
  | 1 | `EV_LANDED` | §5 landing | `land_airtime`, `land_impact`, `land_hop_airborne` (amended 2026-12-03, story 015) |
  | 2 | `EV_WALL_TOUCH` | §5 first wall contact, scrape or touch | `wall_angle` |
  | 3 | `EV_WALL_IMPACT` | §5 impact (`angle >= threshold`) | `wall_angle` |
  | 4 | `EV_BUMPED` | §7 contact, received bump | `bump_strength` |
  | 5 | `EV_TELEPORTED` | §8 respawn, launch, resync hold | — |
  | 6 | `EV_HOP_AIRBORNE` | §3 hop takeoff (mirrors `hop_airborne`) | — |
  | 7 | reserved | must be 0 | — |
  | 8 | `EV_DEPENETRATED` | §6 push-out (local) | — |
  | 9 | `EV_DEPEN_GUARD` | §6 wall-top guard (local) | — |
  | 10 | `EV_DEPEN_MOVER` | §6 mover overlap (local) | — |
  | 11 | `EV_UNSWEPT_OVERLAP` | §6 `started_inside` attributed to last tick's unswept move (local) | — | Respawn and resync hold also clear `velocity`, `knock`, `pending_push`, the spring state, the support and the pair memory.
  | 12 | `EV_WALL_FACE_UNUSABLE` | §6 and §5: a sweep touched or blocked on a wall face whose horizontal normal is below `WALL_NORMAL_MIN` (local; story 026 counts them per track) | — |

- **Amended 2026-12-03 (owner approved 2026-12-03, story 013 close):** local bit 12 `EV_WALL_FACE_UNUSABLE` is added to the table above. It is set when a wall sweep touches or blocks on a face with `|n_h| < WALL_NORMAL_MIN` (such a face should not exist on a baked track, GDD E-9 and E-14). Bit 11 stays reserved for `EV_UNSWEPT_OVERLAP`.

### 9. Moving platforms
- **While grounded on a mover**, the kart is carried by the **platform's pose delta**, not by point velocity × dt.
  - `D = mover_pose(id, t) × mover_pose(id, t − SIM_DT).affine_inverse()`.
  - Position: `position = D × position`. It is applied as `carry = D × position − position` inside the swept motion (§4 step 3), so the result is identical when no wall intervenes, and a platform cannot carry the kart through a wall.
  - Heading: rotated by `D.basis` and re-projected onto the up plane in the basis rebuild (§4 step 7). The yaw therefore comes from the same delta.
  - Point velocity × dt would follow the tangent and drift outward by about r(ω dt)²/2 per tick, and that error compounds. The pose delta is exact for any rigid motion of the platform.
- Both poses come from `CollisionQuery.mover_pose`, the single evaluator (ADR-0002).
- `support_velocity` (the point velocity from `GroundHit.collider_velocity`) is still used:
  - for the landing impact;
  - for the momentum kept on leaving: it is folded into `velocity` once at takeoff (§5).
- **Moving walls:** the slide loop works relative to `WallHit.collider_velocity` (§5). A mover's shove goes into `knock` (§6).

### 10. Tuning data
- **Instances:**
  - Per-vehicle values come from **new instances** of `VehicleStats`, forked into `assets/data/core/vehicles/armored_cart.tres` and `war_bike.tres` (ADR-0001 §9). The frozen `assets/data/vehicles/*.tres` are never read.
  - The fork copies every existing value unchanged, which is the parity baseline.
- **New per-vehicle fields** are added **additively** to `VehicleStats`, each with a `##` doc comment:
  - `ground_probe_points`;
  - `probe_lift`, 0.5 m (also the maximum step-up, §5);
  - `ride_snap_margin`, 0.3 m;
  - `sweep_center_height`, the radius;
  - `up_smoothing`, 14;
  - `air_up_smoothing`, 5;
  - `hop_speed`, 0.
- **New global values** go in a new `KartPhysicsConfig` Resource (`src/core/kart/`), instance `assets/data/core/kart_physics.tres`:
  - `slide_max_sweeps`, 3, asserted at most 3 at load (ADR-0002 budget);
  - `wall_skin`, 0.02 m;
  - `max_depenetration_per_tick`, 0.25 m;
  - `broadphase_margin`, 2.0 m (debug cull only since v6, §7);
  - `bot_push_mult`, 0.35, forked from the frozen `NetConfig`;
  - `ground_ray_retry_offset_m`, 0.001 m: the offset of the four retry casts after a ground-ray miss (§5, v7). It is a numeric guard: far above the float32 step at track coordinates and far below a real step. Valid values are finite, above 0 and at most 0.01 m (v7.1); the config check refuses anything else.
- **Rule: `KartPhysicsConfig` holds no per-vehicle feel values.** Anything that could differ between the cart and the bike belongs in `VehicleStats`.
- `HEADING_EPSILON` (1e-4) is a named `const`: it is a numeric guard, not tuning.
- The `WallAttrSet` and `SurfaceSet` instances (ADR-0002) live in `assets/data/core/`.

### Architecture Diagram

```
tick n:
KartEvent queue (remote) ─▶ apply_event (max-merge knock, speed loss) ─▶ snapshot refresh
snapshot ─┬─▶ drive(DriveState, input, snap, stats, SurfaceSet[surface_id]) ──▶ KartIntent   (src/gameplay/driving)
pad/landed┘                                                                        │
                                                                                   ▼
KartBody.step(SIM_DT, intent, CollisionQuery, cursor, t = n·SIM_DT)   (src/core/kart)
   integrate (+pending_push, +platform pose-delta carry) ─▶ sweep_walls ×≤3 (+ push-out on started_inside)
   ─▶ cast_ground ×2..4 ─▶ ride spring / air / landing (not swept) ─▶ up slerp + basis rebuild ─▶ pre-contact snapshot
                                                                                   │
all stepped ─▶ CourseData.progress ─▶ sort by distance mod lap (remote: snapshot distance)
            ─▶ pairs (i<j, ≥1 simulated here) vs pre-contact / sampled remote snapshots
               │ both local: split push into pending_push, split knock, speed loss
               └ vs remote: full push here, split knock, KartEvent(bump) to owner → its tick n+1
            ─▶ end-of-tick snapshot (events cleared) ─▶ hazard / pad tests ─▶ presentation, SnapshotCodec, ghosts
```

### Key Interfaces

Each `class_name` lives in its own file. The Core types are in `src/core/kart/`; `DriveState` is in `src/gameplay/driving/`.

```gdscript
class_name KartIntent extends RefCounted        # Core-owned; written by Driving, read by KartBody
var yaw_rate: float; var target_speed: float; var grip: float; var hop: bool
var steer: float; var throttle: float            # pass-through to the snapshot

class_name KartSnapshot extends RefCounted      # plain data; ADR-0006 owns its wire encoding
var tick: int; var position: Vector3; var basis: Basis
var velocity: Vector3                            # TOTAL world velocity: driving + knock + platform carry
var grounded: bool; var surface_id: int; var support_id: int; var speed: float
var drift_state: int; var boost: float; var spin: float; var sinking: bool   # copied in from DriveState by the controller
var steer: float; var throttle: float            # throttle − brake in [−1, 1]; renamed from `accel` (VehicleStats.accel is m/s²)
var air_time: float; var hop_airborne: bool
var events: int; var land_airtime: float; var land_impact: float; var wall_angle: float; var bump_strength: float
var distance: float                              # from CourseProgress (local) or the wire (remote), for ranking and the debug contact cull
var moved: float                                 # length of this tick's actual displacement (0 on teleport); input to CourseData.progress
var teleported: bool

class_name KartBody extends RefCounted
func _init(stats: VehicleStats, config: KartPhysicsConfig, slot: int, slot_capacity: int) -> void
func place(pose: Transform3D, gravity: Vector3) -> void          # grid / respawn; sets teleported
func apply_event(e: KartEvent) -> void                           # start of tick only; caller refreshes the snapshot after
func step(dt: float, intent: KartIntent, q: CollisionQuery, cursor: QueryCursor, t: float) -> void
func take_contact(push: Vector3, knock_impulse: Vector3, strength: float, from_slot: int) -> void   # max-merge; called by the solver
func snapshot(out: KartSnapshot) -> void
func heading() -> Vector3
func yaw_derived() -> float                                      # HUD / minimap only

class_name KartContactShape extends RefCounted  # half_length, radius, max_height_diff, push_mult (from VehicleStats)
class_name KartContactSolver extends RefCounted # all-pairs resolution (debug cull seam, §7); preallocated lists
func resolve_all(bodies: Array[KartBody], snaps: Array[KartSnapshot], shapes: Array[KartContactShape],
        simulated_here: PackedByteArray, contact_eligible: PackedByteArray, is_bot: PackedByteArray,
        out_events: Array[KartEvent]) -> int   # returns the event count; contact_eligible = 0 for STALE, EMPTY, over-extrapolated, FROZEN
class_name KartEvent extends RefCounted         # kind, from_slot, to_slot, tick (pose tick of the sampled remote record, ADR-0006), impulse/velocity: Vector3, strength, pose: Transform3D
# KartBody also: func set_frozen(frozen: bool) -> void   # Fall & Respawn only (§8)
class_name KartPhysicsConfig extends Resource   # slide_max_sweeps, wall_skin, max_depenetration_per_tick, broadphase_margin, bot_push_mult

# Gameplay (src/gameplay/driving/)
class_name DriveState extends RefCounted
static func drive(state: DriveState, input: DriverInput, snap: KartSnapshot, stats: VehicleStats,
        surface: SurfaceType, dt: float, out: KartIntent) -> void
```

Usage example (doc-comment form, the composition root's tick):
```gdscript
## for slot in registry.slots_simulated_here():                       # slot order
##     for e in inbox.take(slot): bodies[slot].apply_event(e)
##     bodies[slot].snapshot(snaps[slot])                                # refresh: drive() sees received bumps
##     DriveState.drive(drive_states[slot], inputs[slot], snaps[slot], stats[slot],
##             surface_set.get_type(snaps[slot].surface_id), SIM_DT, intents[slot])
##     bodies[slot].step(SIM_DT, intents[slot], query, cursors[slot], tick * SIM_DT)
##     bodies[slot].snapshot(snaps[slot])                                # pre-contact
## course.progress(...) per slot; remote_views.sample_into(snaps, tick * SIM_DT - view_delay)
## var n_ev := contact_solver.resolve_all(bodies, snaps, shapes, simulated_here, contact_eligible, is_bot, out_events)
## for slot in registry.slots_simulated_here(): bodies[slot].snapshot(snaps[slot])   # end of tick
## net.send_bumps(out_events, n_ev); hazards / pads on snaps
```

**Superseded 2026-11-22 (ADR-0007), call surface only.** The signatures and the usage example above are superseded for the production tick; the field lists and behaviour stand. The new form, beside the old:

```gdscript
# Native classes in dogworks_core. No .new(args): a bound static factory takes packed data.
static func KartBody.create(packed: Dictionary) -> KartBody       # replaces _init(stats, config, slot, slot_capacity); null on failure
static func KartBody.validate_packed(packed: Dictionary) -> String
# VehicleStats and KartPhysicsConfig stay GDScript Resources; each gets pack_native(). Per-tick calls take no Resource.

# DriveState: stats are bound at configure time, the surface is passed by id, the input is a packed row.
func DriveState.drive(input_row: PackedFloat32Array, surface_id: int, dt: float) -> void
# Replaces: static func drive(state, input: DriverInput, snap: KartSnapshot, stats: VehicleStats, surface: SurfaceType, dt, out: KartIntent)
# KartIntent is internal to native code and no longer a public type. The snapshot is read by DriveState internally.

# Production tick: the eight RaceSim stage calls (ADR-0007 §3). Outputs are double-buffered:
RaceSim.snapshots() -> PackedFloat32Array      # KartSnapshot fields per slot; replaces KartBody.snapshot(out) in the tick
RaceSim.event_headers() -> PackedInt32Array    # KartEvent stream: header rows ...
RaceSim.event_payload() -> PackedFloat32Array  # ... and float payload; event_count(), events_overflowed()
RaceSim.progress() -> PackedFloat32Array
RaceSim.place(slot, pose_packed)               # start grid and debug only; replaces KartBody.place in the tick
RaceSim.hold(slot_mask: int)                   # countdown and resync hold
```
`KartContactSolver.resolve_all(...)` is internal to `step_contact()`. The per-object calls (`KartBody.step`, `apply_event`, `snapshot`) stay bound **for unit tests only**. Tests that depend on tick order go through `RaceSim`. The exact buffer layouts (fields per slot, driver-row columns, event encoding) are fixed by the `RaceSim` story and recorded here then.

**Amended 2026-11-22 (story 068): `RaceSim` buffer layouts, as built.** One definition per side: `native/src/race/race_layout.h` (C++, with `static_assert`s) and `src/core/race_layout.gd` (`RaceLayout`). `tests/unit/race/race_layout_test.gd` pins both to these numbers and to the constants bound on `RaceSim`. Floats are `float32` on the wire of these buffers; flags are bitmasks held in a float (exact below 2^24). Fields no system writes yet are zero and say so.

| Buffer | Row | Fields (offset: name) |
|---|---|---|
| Setup dictionary, `RaceSim.create(setup)` | keys | `schema_version` (int, 1), `slot_count` (int, 1..32), `slot_roles` (PackedInt32Array, one per slot: 0 local, 1 bot, 2 remote), `seeds` (PackedInt64Array, 1..64 per-consumer seeds), `event_capacity` (int, 1..4096). Unknown keys are refused. |
| `step_drive` driver row, one per **local** slot in slot order | 6 floats | 0 steer, 1 throttle, 2 brake, 3 drift, 4 hop, 5 item-use |
| `snapshots()`, one row per slot in slot order | 30 floats (20 before the 2026-11-24 amendment below, 22 before the 2026-12-04 TD-024 amendment) | 0-2 position, 3-11 basis (columns x, y, z), 12-14 velocity, 15 speed, 16 flags (1 teleported, 2 bumped, 4 held, 8 contact-eligible), 17 knock (zero until story 022), 18 drive state id (zero until story 011), 19 tick (-1 before the first tick). Velocity and speed are zero until story 010.; 20 surface id, 21 event bits (appended 2026-11-24, owner approved; see the amendment below); 22 grounded, 23 sinking, 24 hop_airborne, 25 drift_state, 26 boost, 27 spin, 28 steer, 29 throttle (appended 2026-12-04, TD-024; see the amendment below) |
| `set_remote` row, one per **remote** slot in slot order | 16 floats | the first 16 fields of a snapshot row: position, basis, velocity, speed |
| `place` pose | 12 floats | 0-2 position, 3-11 basis columns |
| `progress()`, one row per slot | 4 floats | 0 distance, 1 lap (the ranking lap, not laps completed; v5), 2 rank, 3 flags (1 moved, 2 safe, 4 finished; v5 adds new lap, crossing refused, refused after wrapped respawn, respawned, see the v5 amendment below). The state of record is native per-slot doubles, projected into this float row at `end_tick` (amended 2026-11-24). |
| `event_headers()` | 3 ints per event, `event_capacity` rows | 0 slot, 1 kind, 2 payload offset (a float index into `event_payload()`) |
| `event_payload()` | `event_capacity` x 4 floats | per kind (field offsets are named constants `EVENT_KNOCK_X/Y/Z/SPEED_LOSS` 0-3, `EVENT_PICKUP_ITEM` 0, `EVENT_ITEM_HIT_ITEM` 0 and `EVENT_ITEM_HIT_SOURCE` 1): 1 KNOCK = knock x, y, z, speed loss (4 floats); 2 PICKUP = item id (1 float); 3 ITEM_HIT = item id, source slot (2 floats) |
| `stage_usec()` | 8 doubles | index = stage: 0 begin_tick, 1 apply_events, 2 step_drive, 3 step_bodies, 4 set_remote, 5 step_contact, 6 step_progress_items_hazards, 7 end_tick |

Event arrays are always full capacity; only the first `event_count()` rows are valid and the rest are zero. The mask in `set_remote` and `hold` is bit `i` for slot `i`, not for the remote or local ordinal.

**Amended 2026-11-24 (story 068 review).** No layout number changed; the owner-approved 2026-11-22 block above is otherwise as approved. Clarifications and additions: (1) the payload field offsets above are now named constants in both layout files and are pinned by tests; (2) `progress()` is a projection of native doubles, not carried float state; (3) `place` writes the slot's row into the published `snapshots()` buffer at once (position, basis, `teleported`; the row keeps the published tick), and the next tick's snapshot carries `teleported` again; (4) event rows carry no tick or sequence field, so ordering and de-duplication come from the ADR-0006 codec, not from `RaceSim`; (5) slot roles are fixed at `create()`, so a bot cannot take over a disconnected remote slot without rebuilding (confirm before story 050); (6) a refused stage call changes no state and leaves the tick at that stage: the caller retries the stage or finishes the tick. There is no `abandon_tick()`; story 050 decides whether it needs one.

**Amended 2026-11-24 (owner approved the same day, story 010): two fields appended to the `snapshots()` row, stride 20 -> 22.** `SNAP_SURFACE` = 20 holds the body's `surface_id` (majority of the ground hits, kept while airborne, 0 at start) and `SNAP_EVENTS` = 21 holds the body's event bits (section 8: wire bits 0 to 6, bit 7 reserved 0, local bits 8 to 12; bit 12 added 2026-12-03, section 8), both as floats, exact below 2^24. Fields 0 to 19 are unchanged and `SNAP_TICK` stays 19, so the tick is no longer the last field. `SNAP_FLAGS` is kept as approved (`teleported` and `bumped` stay) and `SNAP_EVENTS` carries the full event set, so nothing is dropped; the two flag bits duplicate the matching event bits. `REMOTE_STRIDE` (16) is unaffected. The bits are written by `KartBody::write_row` and published by `RaceSim`; `RaceSim` clears them before each body step, so a row carries only the events of its own tick. Land payload, `wall_angle` and `bump_strength` are not part of this amendment (stories 014, 015 and 022 add them). Wire encoding stays ADR-0006's: the low 8 bits of `SNAP_EVENTS` are the wire bits. Proof that fields 0 to 19 did not change: `production/qa/evidence/core-rebuild-story-010/layout-amendment-applied.md`.

**Amended 2026-12-04 (TD-024, owner decision 2026-12-04): eight fields appended to the `snapshots()` row, stride 22 -> 30.** The ADR-0006 VERSION 10 record fields the row lacked, in wire order: `SNAP_GROUNDED` = 22 and `SNAP_HOP_AIRBORNE` = 24 (the body's flags, 1.0 / 0.0, written by `KartBody::write_row` and copied by `RaceSim`), `SNAP_SINKING` = 23 (0 until Fall & Respawn adds a sink state), `SNAP_DRIFT_STATE` = 25 (0 until Driving & Drift defines the drift int packing ADR-0006 §2 assigns to it), `SNAP_BOOST` = 26 and `SNAP_SPIN` = 27 (DriveState seconds remaining after the tick's countdown, unquantised), `SNAP_STEER` = 28 and `SNAP_THROTTLE` = 29 (the tick's KartIntent steer and throttle − brake, after the control gating, unclamped). `RaceSim` writes the drive fields from the slot's DriveState when it writes the row (`end_tick`, after contact; and `place`); a remote slot and a sim without bodies carry 0. Fields 0 to 21 and `REMOTE_STRIDE` (16) are unchanged; `SnapshotCodec` still quantises on write. Proof that fields 0 to 21 did not change: `tests/unit/race/race_sim_snapshot_fields_test.gd` (the 22-float prefix of the scripted run hashes to the pre-amendment golden) and `production/qa/evidence/td-024/`.

**Amended v5 (decided 2026-12-10; Accepted 2026-12-10, Claude, under owner delegation; for owner review; story 051): `progress()` flag bits and the meaning of `PROG_LAP`.** `PROG_STRIDE` (4) and every field offset are unchanged, and `progress()` is not on the wire (ADR-0006 is unaffected).
- New `PROG_FLAG_*` bits in field 3 (`PROG_FLAGS`), after `PROG_FLAG_MOVED` 1, `PROG_FLAG_SAFE` 2 and `PROG_FLAG_FINISHED` 4: **new lap** (this tick's valid forward line crossing reached a lap above `max_lap`, `CourseProgress.new_lap`, ADR-0004 §5), **crossing refused** (`crossing_rejected`), **refused after wrapped respawn** (a refusal on the first crossing after a respawn whose point wrapped past the line, ADR-0004 §9) and **respawned** (stage 7 respawned the slot this tick). Each is set for the tick it happened only. The bit values are assigned by the story that adds them, in `native/src/race/race_layout.h` and `src/core/race_layout.gd`, and pinned by `race_layout_test.gd`; all stay exact in a float.
- **`PROG_LAP` is the ranking lap** (`CourseProgress.get_lap()`: 0 on the grid, 1 after the first line crossing, lowered by a backward crossing), the lap key of the ADR-0004 §5 ranking. It is **not** laps completed. `max_lap` gets its own field when finish and the HUD land (the HUD and race flow are story 057), and that is a layout amendment. Lap events are edge-detected from `was_new_lap()` in stage 7 (now also the new-lap bit), never by diffing `PROG_LAP`.
- Rationale: the flags field has free bits, so the per-tick lap and respawn facts that Lap & Position and the HUD need reach GDScript without a new field or a stride change.
- Rejected: a stride increase for new fields (every consumer re-pinned for four booleans); diffing `PROG_LAP` between ticks (a backward crossing and a refused crossing are indistinguishable from it).

**Amended 2026-12-04 (owner approved, story 023): KNOCK payload 6 floats.** `EVENT_PAYLOAD_KNOCK` 4 -> 6 and `EVENT_PAYLOAD_MAX` 4 -> 6: 0-2 knock impulse x, y, z (the victim's share, world frame, m/s), 3 strength (`EVENT_KNOCK_STRENGTH`, renamed from `EVENT_KNOCK_SPEED_LOSS`), 4 from slot (`EVENT_KNOCK_FROM`, the max-merge key), 5 pose tick on the victim's timeline (`EVENT_KNOCK_TICK`, the `last_teleport_tick` drop). The same row goes both ways: `step_contact` emits it for a remote victim (header slot = the victim) and `apply_events` applies it as a received bump. This resolves the mismatch between §8 (a bump carries impulse, strength, from slot and tick; the victim applies its own `bump_speed_loss`) and the 2026-11-22 table, which named field 3 "speed loss" and had no from slot or tick. Also from story 023: a remote slot's `slot_vehicles` entry may be null or a `VehicleStats.pack_native()` Dictionary that gives it a contact shape and builds no body (null: no contact). Fields and layouts not named here are unchanged; `race_layout.h`, `race_layout.gd` and `race_layout_test.gd` pin the new numbers.

### Implementation Guidelines
- `KartBody` **must** be `RefCounted`, own no nodes, and run headless with no SceneTree physics frame.
- `src/core/kart/` **must never** reference any of these:
  - `src/gameplay/`, `src/networking/` or `src/legacy/`;
  - `DriveState`, `DriverInput` or `SurfaceType`.
  `KartIntent` is the only input from Driving, and remote karts arrive as `KartSnapshot`s.
- Driving **must never** call `CollisionQuery` or mutate `KartBody`. It reads `KartSnapshot` and writes `KartIntent` only.
- The snapshot **must** be refreshed after `apply_event` and before `drive()`. The end-of-tick snapshot **must** be written after contact, and `events` **must** be cleared only after it.
- `step` **must** use the `dt` passed in (always `SIM_DT`) and the tick time `t` passed in for every query and mover pose. It **must never** read `delta`, the wall clock or a global RNG.
- The basis **must** be rebuilt every tick from `up` and the projected heading, keeping up exact. A stored scalar yaw is forbidden.
- Gravity **must** come from the body's `gravity` field. `Vector3.DOWN` **must never** appear in `src/core/kart/`.
- The slide loop **must** stop at `slide_max_sweeps`, and that value **must** be asserted at most 3 at load.
- On `started_inside`, the push-out:
  - **must** compute depth from the raw rest normal;
  - **must** push along its up-plane projection by `d / (n·n̂_h) + wall_skin`;
  - **must** be capped at `max_depenetration_per_tick` per tick.
- A mover's shove **must** go into `knock`.
- When `|n_h| < WALL_NORMAL_MIN` or `|c − p| < CONTACT_POINT_EPSILON`, the loop **must** skip the horizontal push-out and the wall response for that sweep, and **must** set the `depenetrated` event with the guard cause. It **must never** divide by `n·n̂_h` in that case.
- The slerp of up **must** use the antiparallel guard (`UP_ANTIPARALLEL_DOT`).
- A wall hit with `fraction == 1.0` **must** be treated as a touch with no slide.
- Took-off and landed events **must** reach Driving only through the controller's copy into `DriveState` at §4 step 13.
- After leaving a mover, there **must** be no carry term. The support velocity is folded into `velocity` once, at takeoff.
- On landing on a mover, `velocity` **must** lose the up-plane part of `support_velocity` before `speed` is taken.
- Kart-vs-kart separation **must** go through `pending_push` and the next tick's swept motion. It **must never** write `position` directly.
- Against a kart another PC owns, the local kart **must** take the full separation and only its share of the knock. The rest **must** be sent as a `KartEvent` and applied only at the start of the owner's next tick.
- Pairs with no kart simulated on this PC **must** be skipped.
- Bump dedup **must** be the max-merge per other slot. A received bump with `tick < last_teleport_tick` **must** be dropped.
- Each pair **must** be resolved once, with each kart's own `bump_restitution`. The vertical gate **must** use the smaller `bump_max_height_diff`.
- The wall impact test **must** be `angle >= wall_impact_threshold_angle`.
- The wall rebound **must** be `clamp(1 + (bump_knockback − 1) × bounce, 1, 2)` times the into-wall speed (clamp: 2026-12-03, C5 = B). The turnback **must** follow the frozen rate.
- A FROZEN body **must** run no queries and no contacts. Only Fall & Respawn **may** set or clear the mode.
- Event bits 0-7 **must never** be renumbered or reused without a wire VERSION bump (ADR-0006).
- `resolve_all` **must** skip every kart whose `contact_eligible` is 0.
- Contact pairs **must** be resolved with i < j, in ascending pair order, against pre-contact snapshots only.
- Platform carry **must** use the mover's pose delta, never point velocity × dt.
- Per-tick code **must** allocate nothing in steady state:
  - no `Dictionary` per pair;
  - no `Geometry3D` helper that returns a packed array;
  - no `new()` of results or events (`KartEvent`s come from a preallocated pool);
  - per-slot arrays are preallocated at race start.
- Every tuning value **must** come from the forked `VehicleStats` instance or `KartPhysicsConfig` under `assets/data/core/`. `KartPhysicsConfig` **must never** hold per-vehicle feel values. New `VehicleStats` fields **must** be additive, with defaults.
- A respawn, launch or resync hold **must** set `teleported` in the snapshot.

## Alternatives Considered

Each rejection stands on Principle 1, ADR-0001's tick ownership and feel parity. The engine facts cited below as supporting reasons were verified by the godot-specialist probes on 4.8-beta3. One from-memory claim, `CharacterBody3D` trimesh jitter, could not be verified and was removed.

### Alternative 1: `CharacterBody3D` with `move_and_slide`
- **Description:** each kart is a `CharacterBody3D` node. It uses `up_direction` from the ground normal, `floor_snap_length`, and the engine's slide and platform-velocity handling.
- **Pros:** slide, floor snap and platform carry come built in.
- **Cons:**
  - It is a node: it ties the simulation to the SceneTree, against Principle 1 and the headless tests.
  - It moves through the World3D's space. ADR-0002's `CollisionQuery` uses a private server space, and its movers are analytic, not bodies. `move_and_slide` sees neither.
  - A node moved during ADR-0001's catch-up ticks is seen by queries only on the next frame (spike Q2).
  - Its slide, snap and overlap policy is opaque, and ADR-0002 hands that policy to this ADR.
- **Rejection Reason:** Principle 1 and ADR-0002's private-space design.

### Alternative 2: `RigidBody3D` (or `VehicleBody3D`) on Jolt
- **Description:** a dynamic body with forces for drive and grip and raycast wheels, stepped by the Jolt solver.
- **Pros:** physically plausible tumbling, stacking and kart-kart response come for free.
- **Cons:**
  - Arcade control by force fights a direct yaw-rate and speed-cap law, and feel parity becomes an unbounded tuning job.
  - The body advances on the engine's physics step, not on ADR-0001's target-tick catch-up. Supporting, verified (ClassDB, 4.8-beta3): no per-space step method exists.
  - The private inactive space would have to become an active, stepped space.
  - Solver contact replaces the tuned owner-authoritative bump model.
  - Remote karts are never simulated anyway.
- **Rejection Reason:** ADR-0001's tick ownership and feel parity.

### Alternative 3: Fixed ride height (no spring)
- **Rejection Reason:** feel parity. It snaps on steps and kerbs, and the frozen landing settle and crest float are lost.

### Alternative 4: Per-wheel springs
- **Rejection Reason:** no feel requirement needs it. It costs 4× the state and adds pitch dynamics the owner has never tuned, with a jitter risk at 60 Hz on triangle seams. Cosmetic lean is already handled in presentation (ADR-0001 §4).

### Alternative 5: Ground cast before the wall sweep (the brief's suggested order)
- **Rejection Reason:** rays at the point before the slide read the ground past a wall (§4). The TD approved the deviation.

### Alternative 6: Capsule sweep along the heading
- **Rejection Reason:** deferred. A sphere matches the frozen radial wall clamp and costs the least. A capsule is reconsidered if story 022 shows the nose clipping walls in tight hairpins.

### Alternative 7: All 66 pairs, no broadphase. **Chosen in v6**
- First rejected on the frozen game's 0.28 ms for 132 ordered pairs. The new solver measures a worst p95 of 6 µs for 66 pairs (story 050, `castle/allpairs/`), and the course-distance broadphase it was rejected for misses contacts on real corners (§7 item 4).

### Alternative 8: Platform carry by point velocity × dt
- **Rejection Reason:** it drifts outward by about r(ω dt)²/2 per tick on a rotating platform, and the error compounds. The pose delta is exact (§9).

## Consequences

### Positive
- The feel and the network bump model stay where the owner tuned them. Driving's control law and the owner-authoritative contact carry over nearly line for line; only the geometry path is new.
- Clean layering: Core physics knows nothing about drift, boost, surfaces or the network. Gameplay knows nothing about collision.
- The frozen tick's dominant costs disappear:
  - spline scans are replaced by ADR-0002 queries;
  - the 3-pass separation with wall re-clamps is replaced by a deferred, swept push.
- Every collision path is bounded: at most 3 sweeps and 4 rays per kart per tick.
- Anti-gravity (ADR-0009) only changes `gravity` and the up target.

### Negative
- All slide, snap and depenetration policy is ours to maintain, and edge cases (corners, seams, thin decks) are ours to find.
- Kart-kart overlap persists for up to one tick. Two remote karts may overlap on screen, because the frozen display-only push is dropped.
- One-sided walls mean a fully tunnelled kart is not pushed back. It is recovered by respawn.
- `VehicleStats` grows by 7 fields that the frozen game ignores.
- The snapshot is written three times per tick (refresh, pre-contact, end of tick). Each write is a few field copies.
- Track authoring is bound by the step-up contract, enforced by ADR-0005's `track_check`.

## Risks
- **Closed: rest-info geometry and `WallHit` content.** The probes verified rest geometry for faces and edges (`probe_adr3_rest.txt`). The ADR-0002 v5 amendment fixes `WallHit` on `started_inside` (§6). Remaining risk: the wall-top guard fires, so the kart is neither pushed nor slowed by that wall. Mitigation: ground or Fall & Respawn takes over, and story 022 counts the `depenetrated` guard events per track.
- **Closed: broadphase misses.** All pairs are tested (v6). The story 022 brute-force cross-check compares the shipped path with all pairs; it keeps a corner case on Castle (story 050).
- **Contact cost grows with kart count.** 66 pairs at 12 karts is about 6 µs p95. A mode with many more karts would need a spatial broadphase on world position, never on course distance.
- **Remote pose latency.** A remote kart is tested where it is drawn (`view_delay` in the past), as in the frozen game. Its owner sees the contact at a different moment. The max-merge dedup and the next-tick event keep that from being felt twice. Mitigation: the 4-PC test in story 022 compares bump counts per PC.
- **Depenetration cap too low for fast movers.** A hammer faster than 15 m/s could stay inside the kart across ticks. Mitigation: the knock shove (§6), and hazards usually spin the kart. Story 022 tests the fastest planned mover.
- **Up smoothing on loops and sharp crests.** The slerp can lag a fast change of normal and cause a takeoff at a crest. Mitigation: tune `up_smoothing` per vehicle. ADR-0009 revisits loops.
- **Parity fails because of geometry, not physics.** Mitigation: the trace-following pilot holds the driver constant, and the tolerances sit above its measured noise floor (Validation Criteria).
- **Budget.** 12 × (4 rays + 3 sweeps) is about 0.1 ms of collision, inside ADR-0002's 0.3 ms. The up slerp plus basis rebuild measured 0.41 µs per kart (debug). The rest of the body math and `drive()` is unmeasured. Mitigation: story 022's first slice measures body + `drive()` against 0.3 ms.
- **Closed: from-memory engine claims.** The no-per-space-step claim and the `Geometry3D` allocation claim were verified by the probes. The `CharacterBody3D` jitter claim was removed. No rejection rested on any of them.

## GDD Requirements Addressed

| GDD System | Requirement | How This ADR Addresses It |
|------------|-------------|--------------------------|
| systems-index.md row 6: Kart Physics | Mesh collision; body, contact, kart-vs-kart bumps, variable up vector | Custom kinematic `KartBody` on `CollisionQuery`; wall slide loop and overlap push-out; all-pairs owner-authoritative contact; up from the smoothed ground normal with an exact-up basis |
| systems-index.md row 9: Driving & Drift | Control law, drift, boost, surface grip and caps | `DriveState.drive()` owns them all. `KartIntent` (`yaw_rate`, `target_speed`, `grip`, `hop`) is the only boundary. Physics losses reach it through the snapshot refresh |
| systems-index.md row 13: Track Features | Boost pads via Driving; ramps, jumps, cannons via Physics | Pads are same-tick tests feeding `drive()`. Ramps go through the ground rays, spring, takeoff and landing. Cannons use the `launch` event with teleport |
| systems-index.md row 14: Track Hazards | Dynamic colliders | Pose-delta carry on platforms, `collider_velocity` on moving walls, `started_inside` push-out with the shove into knock |
| systems-index.md row 12: Fall & Respawn | Respawn on the new core | `respawn` event, teleport flag; tunnelled karts are left to respawn |
| systems-index.md row 26: Air Tricks | Air state and landing | Air state, airtime, impact and `hop_airborne` in the snapshot events. The trick boost stays in Driving |
| systems-index.md row 27: Anti-Gravity & Wall-Riding | Variable up | Per-body gravity and up target only (ADR-0009) |
| architecture.md Data Flow 1 and 3 | Local hits apply in the same tick, remote events on the next tick; each PC simulates its own karts | §4 steps 1, 11-13; §7 remote contact |
| architecture.md Performance Budgets (amended 2026-11-22) | Kart physics and driving 0.3 ms; contact 0.2 ms p95 for 12 | Bounded queries, zero-allocation step, all pairs, measured 6 µs p95 (Performance Implications) |

This table cites `design/gdd/systems-index.md` rows and `architecture.md`. The Kart Physics GDD (`design/gdd/kart-physics.md`) now exists. v4 folds in its Open decisions P1, P2, P4, P5, P6, P8 and P9; P3 and P7 are owned there.

The GDD sync check is **NOT ASSESSED** for v4. This pass read only the GDD's Open decisions table, not its §3-§8. Whether its names match this ADR's Key Interfaces (for example `throttle`, the event bit names, `mode`) was not compared.

## Performance Implications
- **CPU, kart physics and driving (budget 0.3 ms p95, 12 karts):**
  - The frozen body dynamics measured about 0.1 ms. That is the share of `KartSim.tick` outside the track queries; in total it is 0.81 ms median, mostly `TrackModel.query`.
  - The new step adds the slerp and basis rebuild (measured 0.41 µs per kart, debug) and up to two `mover_pose` calls per kart on a platform.
  - Its queries are charged to ADR-0002's row: about 4 × 0.8 + 3 × 1.6 µs per kart, so ≤ 0.1 ms for 12 in the worst case.
  - Estimate: 0.1-0.2 ms. Unmeasured; story 022's first slice measures it.
- **CPU, kart-vs-kart contact (budget 0.2 ms p95):** the frozen contacts cost 1.88 ms mean (47% of the tick), of which 1.52 ms was separation passes with wall re-clamps. The new solver has one pass and no re-clamps, and it tests all 66 pairs. Measured p95 is 3-6 µs on Castle and the test track, including 12 stacked karts with 66 hits every tick (story 050, debug DLL).
- **Memory:** about 1 KB per kart. The per-slot pair arrays are 2 × 12 floats. The `KartEvent` pool is preallocated. Nothing is allocated per tick.
- **Load time:** none beyond loading three `.tres` files.
- **Network:** bump events use the reliable channel, at the same rate as the frozen `send_bump`. The `KartSnapshot` fields, including `distance`, are encoded by ADR-0006.

## Migration Plan
- The frozen `KartSim` and `main.gd` stay untouched in `src/legacy/`. The new code is written fresh.
- `DriveState.drive()` is a re-implementation of the frozen control law in `src/gameplay/driving/`:
  - drift block, steering curve and air yaw from `tick()`;
  - `_update_speed` without slope gravity;
  - `_update_surface`;
  - `_end_drift`;
  - the start and slowdown functions.
  It is re-typed against `KartSnapshot` and `KartIntent`. Nothing is imported from `src/legacy/`.
- `KartContactSolver` re-implements `_resolve_kart_contacts`, `_push_of`, `resolve_kart_contact` and `_take_bump`, as §7 changes them.
- Order:
  1. Fork the vehicle `.tres` files and `bot_push_mult` into `assets/data/core/`, and add the `VehicleStats` fields with their defaults.
  2. Build `KartBody` with its unit tests on fixture meshes. In story 022's first slice, measure body + `drive()` against 0.3 ms.
  3. Build `DriveState` and its tests (the Driving migration story).
  4. Build the contact solver.
  5. Build the parity harness. It needs ADR-0005's generator bake path.

## Validation Criteria
- **Unit tests (gdUnit4, `tests/unit/kart/`, `tests/unit/driving/`):**
  - flat-ground acceleration reaches `max_speed` and never exceeds the cap under boost;
  - a 90° wall hit loses `wall_impact_max_speed_loss`, and a 15° graze scrapes;
  - a sphere started 0.3 m inside a wall is pushed out by at most `max_depenetration_per_tick` per tick and is clear within 2 ticks. This holds for a vertical wall, a sloped wall and an edge contact (the `d / (n·n̂_h)` formula);
  - an inner corner clears in 2 push-out sweeps;
  - a kart over a wall top (`|n_h| < WALL_NORMAL_MIN`) gets no horizontal push and no wall response, and has `depenetrated` set with the guard cause;
  - a clear cast with a rest hit at `to` moves the full motion with no slide;
  - the antiparallel up guard: a target exactly opposite to up gives no NaN and an orthonormal basis;
  - the slide loop never runs more than 3 sweeps (counter);
  - a ramp lip at 26 m/s takes off, and the landing reports airtime and impact;
  - **trick boost (`tests/unit/driving/`):** a takeoff within `trick_window` of the hop press, then a landing with airtime ≥ `trick_min_airtime`, pays `trick_boost_time` exactly once. The events arrive through the step 13 copy into `DriveState`. A takeoff outside the window pays nothing. Frozen reference: `kart_sim.gd:916` sets `_trick_pending`, and `:931` pays it in `_land`;
  - leaving a moving platform and landing back on it: no velocity is double-counted (speed relative to the platform is unchanged within 1e-3 across the flight, with no driver input);
  - with `hop_speed > 0` (test fixture only), a hop is an explicit takeoff on the same tick. The ride clamp is bypassed for that tick, and `EV_TOOK_OFF`, `EV_HOP_AIRBORNE` and, at landing, `hop_airborne` are set. A hop-only flight pays no trick boost;
  - wall rebound: with bounce 1.0, the into-wall speed comes back at 0.4 (cart) and 0.9 (bike), matching the frozen `bump_knockback`. With bounce 0 it is removed only; with bounce 10 the factor clamps to 2 and the kart leaves at its into-wall speed (2026-12-03);
  - wall impact at exactly `wall_impact_threshold_angle` counts as an impact (`>=`);
  - turnback: a kart scraping a wall at 20° turns toward the wall tangent at no more than `turnback_rate × dt` per tick, and is not wall-stuck after 1 s;
  - pair restitution: a cart-bike pair is resolved once, and each kart's knock uses its own `bump_restitution`. The vertical gate uses the smaller `bump_max_height_diff`;
  - frozen mode: a FROZEN body runs no queries, holds zero speed, is excluded from contact, and drops received bumps;
  - a received bump whose tick is earlier than `last_teleport_tick` is dropped;
  - `contact_eligible` = 0 (STALE, EMPTY, extrapolated > 0.1 s) removes the kart from every pair;
  - the remote kart is tested at the pose sampled at the drawn time; its sampled `distance` feeds ranking and the debug cull, not shipped contact;
  - on a 30° bank, the basis' up equals the smoothed normal within 1e-4, and `basis` is orthonormal within 1e-5 after 36,000 ticks;
  - on a translating platform the kart is carried with zero relative drift;
  - **on a platform rotating at 1 rad/s, a parked kart 5 m from the axis keeps its radius within 1 mm over 600 ticks (10 s)**, and its heading turns with the platform;
  - a mover moving into the kart sets `started_inside`, and the shove lands in `knock`;
  - **bump ordering:** after a local contact and after a received bump event, the next `drive()` reads the reduced `speed` and the `bumped` bit is in the end-of-tick snapshot;
  - kart pair, both local:
    - weight-share separation via `pending_push`;
    - no position write during contact;
    - `bot_push_mult` reduces a bot's push on a human;
    - karts 2 m apart vertically never touch;
  - kart vs remote: the local kart takes the full separation and only its knock share, and one `KartEvent` is produced; a pair of two remote karts is skipped;
  - **max-merge dedup:** the same contact reported locally (magnitude 3) and by event (magnitude 5) adds knock of total magnitude 5, not 8 and not 3;
  - shipped contact finds the same pairs as brute force over a 12-kart race and at Castle's worst corner sites (zero misses);
  - **determinism:** two runs with the same inputs give bit-identical `KartSnapshot` streams on one machine. This covers offline runs and host-bot runs, and runs with **recorded remote events** replayed at their recorded ticks.
- **Parity rule against the frozen kart** (`production/qa/evidence/core-rebuild-story-001/golden/`). This is not bit-identical; it uses stated tolerances.
  - **Setup:**
    - A mesh baked through ADR-0005's generator path from the same track (Castle Circuit, Dungeon Depths).
    - A trace-following pilot steers along each golden trace's `x, z, height` path.
    - It replays the golden `drifting` / `drift_dir` and throttle timing **by distance travelled along the golden trace's own path**: neither by time nor by `CourseProgress.s`.
  - **Noise floor first:**
    - The same pilot is first run on the **frozen kart** (`src/legacy/`, through the regression tools that ADR-0001 allows) against its own golden traces.
    - Every tolerance below must sit **above that measured self-error**.
    - If a tolerance does not, the harness is fixed before any rebuild run counts.
  - **Gate, solo traces** (cart and bike on both tracks, 4 runs):
    - lap time within **±2%** of the golden time (for example Castle Circuit cart 42.27 s gives 41.42-43.11 s);
    - **per-checkpoint sector splits** within **±3%**;
    - top speed within **±1%**;
    - drift boosts within **±1 per tier per lap**;
    - takeoff count, landing count and lap count **exact**;
    - no wall-stuck interval (speed < 2 m/s for more than 1 s after the start).
  - **Advisory, bot traces** (`bots_*.csv`): the race finish spread is reported. Bots are rebuilt, so this does not gate.
  - **Owner A1 sign-off on feel:** the owner drives the cart and the bike on the baked Castle Circuit and signs off. **Feel decision:** the owner may move any tolerance above at that sign-off.
- **Benchmark (story 022):**
  - 12 karts, in a running tree, on the owner's PC.
  - Kart physics and driving ≤ 0.3 ms p95; contact ≤ 0.2 ms p95.
  - The target is a release export. No export templates exist for 4.8-beta3 yet, so until they do, the debug editor build is accepted as an upper bound (`architecture.md` Performance Budgets).
- **Grep:**
  - no `src/legacy`, `src/gameplay` or `src/networking` reference under `src/core/kart/`;
  - no `Vector3.DOWN`, `randf`, `randi` or `delta` in `src/core/kart/`;
  - no `Dictionary(` or `Geometry3D.get_closest_points_between_segments` in the per-tick paths. `get_closest_point_to_segment` returns a `Vector3` and is allowed.

## Related
- ADR-0001 Simulation conventions (depends on: §3 orientation, §5 tick, §6 determinism, §8 teleport and interpolation, §9 data forks)
- ADR-0002 v5 Collision backend (depends on: `CollisionQuery`, `WallHit.started_inside`, `collider_velocity`, `mover_pose`). This ADR decides the overlap resolution, the sweep shape and radius, and the slide cap that ADR-0002 delegated.
- ADR-0004 Course data (depends on: `CourseProgress.s` / `distance` for ranking and the debug contact cull; respawn poses)
- ADR-0005 Blender track pipeline (depends on: the generator bake path for parity meshes. Requirement on it: `track_check` enforces the step-up contract, §5)
- ADR-0006 Network snapshot for 3D (enabled: encodes `KartSnapshot` including `distance`; bump `KartEvent` on the reliable channel)
- ADR-0009 Anti-gravity and wall-riding (enabled: per-body gravity and up target)
- **Amended 2026-11-22** by ADR-0007 (native simulation core): §4 tick order as `RaceSim` stages, Key Interfaces (`create(packed)`, `drive(...)` parameters, `KartIntent` internal, event pair), `hold`.
- **Amended 2026-12-03** (owner, story 014): §5 rebound factor clamped to [1, 2] (Track Collision C5 = B); §4 step 8 wall timers age between steps 3 and 4 (kart-physics AC-4, AC-5).
- **Amended 2026-12-03** (owner, story 015): §5 hop takeoff wording (explicit, §3); landing at gap <= 1e-4 m (`LANDING_GAP_EPSILON`); §8 EV_LANDED payload adds `land_hop_airborne`. `ride_velocity` is meaningful only while grounded (it keeps its takeoff value in the air and is reset at landing).
- `docs/architecture/architecture.md` (API Boundaries: Kart Physics, Driving & Drift; Data Flow 1-3; Performance Budgets amended 2026-11-22)
- `design/gdd/systems-index.md` rows 6, 9, 12, 13, 14, 26, 27
- `production/qa/evidence/core-rebuild-story-001/perf-per-system.md`, `golden/`
- Frozen reference (feel and contact model only, never imported): `src/legacy/vehicle/kart_sim.gd`, `src/legacy/main.gd`, `assets/data/vehicles/armored_cart.tres`, `war_bike.tres`, `assets/data/net/net_config.tres`
