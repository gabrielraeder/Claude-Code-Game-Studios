# Story 027 evidence: Checkpoint A1, the owner's drift and feel sign-off

> **Story**: `production/epics/core-rebuild/story-027-checkpoint-a1-feel-signoff.md`
> **Type**: Visual/Feel
> **State of this file**: a sign-off FORM. AC1 (drive scene) and AC3 (screenshots) were done by the agent; AC2 (owner
> sign-off) and AC4 (this record, filled in) are the owner's. Nothing below is signed until the owner ticks it.

---

## 1. How to launch the drive scene

The scene needs the extractor JSON of the frozen tracks in `build/legacy_tracks/` (git-ignored). If the folder is
missing, run first: `godot --headless --path . -s res://tools/legacy_track_export.gd`.

From the repository root (Git Bash):

```
C:/Godot/Godot_v4.8-beta3_win64_console.exe --path . --windowed --resolution 1280x720 res://tools/drive_test/drive_test.tscn -- --track=castle_circuit --vehicle=cart
```

`--track=castle_circuit|dungeon_depths` and `--vehicle=cart|bike` are optional (default Castle Circuit, Cart). Both can
also be switched in the scene. Loading bakes the track first (a few seconds of black window).

| Action | Keyboard | Gamepad |
|---|---|---|
| Throttle | W or Up | A or right trigger |
| Brake / reverse | S or Down | B or left trigger |
| Steer | A/D or Left/Right | left stick or d-pad |
| Drift (hold) | Space or Shift | RB or LB |
| Switch vehicle (Cart / Bike) | V | Y |
| Switch track (Castle / Dungeon) | T | Back |
| Reset onto the road | R | X |
| Quit | Esc | |

The HUD shows track, vehicle, speed, surface under the kart, ground/AIR, how long drift is held, boost seconds, and the
last event (WALL IMPACT, wall scrape, LANDED with the airtime, BUMP). It cannot show the drift tier: the published
snapshot has no drift state yet (TD-024) and the RaceSim test seams are not allowed in tools/. The release boost shows
the tier reached: Cart/Bike drift_boost_times 0.7 / 1.1 / 1.6 s for tiers 1 / 2 / 3. The blue kart is a scripted kart that follows the main road at
75 % throttle: catch it to judge bumps. The red kart is yours (yellow nose = front).

**What it runs**: the rebuilt sim that parity measured (native `RaceSim`: `KartBody` + `DriveState`, over the
generator-baked mesh of `tools/legacy_test_bake.gd`, built as `tests/integration/parity/new_kart_adapter.gd` builds it).
**Known gaps of the tool** (not of the kart): no countdown or start boost (RaceSim start logic is a stub until stories
016-020); **boost pads do not boost** (RaceSim's pad test is a stub until stories 031-032; the parity adapter injects
pad boosts through a test seam that tools/ may not use), so judge boost on drift releases only; moving colliders (drawbridge, portcullis, barrels, carts) collide but are not drawn; hazard spins are
not run; placeholder boxes and a simple follow camera (stories 058-059 own the real ones).

**Pad boost: owner's choice.** Pad boost cannot be felt in the drive scene: RaceSim's pad test is a stub, and the only way
to inject it (the RaceSim `debug_` test seam the parity adapter uses) is forbidden in tools/ by `tools/core_greps.sh`
(story 068 rule). Two options:

- [ ] **1. Judge pad boost later**, in the shipping game, once RaceSim's pad test lands (stories 031-032).
- [ ] **2. Move the drive scene's tick driver into a tests/ harness** (like `tests/integration/parity/new_kart_adapter.gd`),
      where the seam is allowed, so the drive scene can inject pad boosts now.

## 2. What to drive

- [ ] Cart on Castle Circuit (at least one full lap)
- [ ] Bike on Castle Circuit (at least one full lap)
- [ ] Cart and Bike on Dungeon Depths (surfaces: rubble, shallows, slick and the rest)

## 3. What to judge (compare with the frozen game)

**Driving & Drift AC-X1**
- [ ] Drift: entry, hold, the yaw range, the tier build-up (tier 1, 2, 3) and the release.
- [ ] Boost: drift-tier release boosts (strength, length, how it feels). Pad boosts cannot be judged here yet (see the gaps above).
- [ ] Surfaces: grass, sand, mud, rubble, shallows, slick, boost pad, trick ramp: slowdown, grip, tails.

**Kart Physics AC-X1**
- [ ] Wall scrapes (shallow contact) and wall crashes (steep impact), including the narrowing walls of Castle
      sector 7 (see section 4).
- [ ] Landings (the Castle ramp; drops).
- [ ] Bumps against the scripted kart.

## 4. Decision to take here: Castle Circuit sector 7 waiver (from story 026)

`tools/parity/parity_waivers.json` waives sector 7 of Castle Circuit for the Bike (cap 0.095; measured 0.0875, 0.0917
before the sector 4 fix) and the Cart (cap 0.040; measured 0.0364), reason "rebuilt wall response at narrowing walls".
Finding (`production/qa/evidence/core-rebuild-story-026/wall-diagnosis.md`): the wall line and the impact law and its
constants are the same in both games; the rebuilt `KartBody` measures the incidence against the real wall face, the
frozen clamp against the road direction, so where the frozen wall narrows (Bike s 725.9, Cart s 764.2) the rebuilt kart
hits harder (Bike: an impact where the frozen kart scraped; Cart: 34 % speed lost vs 18 %). Drive that stretch and pick
one:

- [ ] **A. Keep the waiver**: accept the rebuilt wall response.
- [ ] **B. Move the sector tolerance** in `tools/parity/parity_config.json` (state the new value below) and retire the
      waiver.
- [ ] **C. Change the course art**: soften the narrowing walls (for real courses, the Blender stories 037+).

(Changing the native impact law to the road direction was not recommended by story 026.)

## 5. Screenshots (AC3)

Captured by the drive scene's capture mode into `production/qa/evidence/core-rebuild-story-027/`; the list and the
reproduction commands are in that folder's `README.md`.

## 6. Owner sign-off (AC2, AC4)

| Item | Approved | Date | Build (`git rev-parse --short HEAD`) | Moved tolerance (file, key, old -> new) | Notes |
|---|---|---|---|---|---|
| Cart, Castle Circuit: drift, boost, surfaces | [ ] Approved | | | | |
| Cart, Castle Circuit: wall scrapes and crashes, landings, bumps | [ ] Approved | | | | |
| Bike, Castle Circuit: drift, boost, surfaces | [ ] Approved | | | | |
| Bike, Castle Circuit: wall scrapes and crashes, landings, bumps | [ ] Approved | | | | |
| Dungeon Depths surfaces (both vehicles) | [ ] Approved | | | | |
| Sector 7 decision (A / B / C) | [ ] Approved | | | | |
| P1 / P2 / D3 decisions, if any land here | [ ] Approved | | | | |

Owner: ____________  Date: ____________
