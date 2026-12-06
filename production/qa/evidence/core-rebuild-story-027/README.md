# Story 027 screenshots (AC3)

Story: `production/epics/core-rebuild/story-027-checkpoint-a1-feel-signoff.md`. Owner sign-off form:
`production/qa/evidence/core-rebuild-story-027-evidence.md`.

Every picture was made by the drive scene's capture mode (`tools/drive_test/drive_test.gd`): a windowed run at
1280x720 drives scripted inputs to the moment, saves the viewport and quits. One run at a time, inside the Godot lock.
The run log of each picture is in `run-logs/` (copies of the ignored `logs/` folder the capture script writes) (the `[drive_test] CAPTURE` line gives the tick, speed, surface, airtime and
note). `stamp.txt` hashes the files the pictures prove.

Reproduce one picture (from the repository root; needs `build/legacy_tracks/*.json`):

```
C:/Godot/Godot_v4.8-beta3_win64_console.exe --path . --windowed --resolution 1280x720 res://tools/drive_test/drive_test.tscn -- --capture=<shot> --track=<track> --vehicle=<vehicle> --out=production/qa/evidence/core-rebuild-story-027
```

Each picture was opened and checked against its name. The HUD at the top shows track, vehicle, tick, speed, the surface
id under the kart (from the RaceSim snapshot), ground/AIR, drift held, boost and the last event.

## Per vehicle (Castle Circuit)

| File | What it shows |
|---|---|
| `castle_circuit_cart_drift_t3.png` | Cart drifting through a bend at 26.0 m/s, drift held 3.33 s; the release right after the picture paid 1.58 s of boost = tier 3 (log). |
| `castle_circuit_bike_drift_t3.png` | Bike drifting through the same bend at 25.0 m/s, drift held 2.75 s; release boost 1.58 s = tier 3 (log). |
| `castle_circuit_cart_wall_impact.png` | Cart nose into the outer wall, HUD "WALL IMPACT", speed down to 14.5 m/s. |
| `castle_circuit_bike_wall_impact.png` | Bike nose into the outer wall, HUD "WALL IMPACT", speed down to 9.9 m/s. |
| `castle_circuit_cart_landing.png` | Cart on the road after the main ramp (s 907.9), HUD "LANDED (air 0.67 s)" at 25.9 m/s. |
| `castle_circuit_bike_landing.png` | Bike after the same ramp, HUD "LANDED (air 0.67 s)" at 25.0 m/s. |

The drift tier is not on the HUD (the snapshot has no drift state yet, TD-024); the capture proves tier 3 by the
release boost against VehicleStats.drift_boost_times (0.7 / 1.1 / 1.6 s).

## Per surface kind (Cart, standing still; raised camera)

Ground colours are the drive scene's debug colours (KIND_COLORS): road grey, grass green, mud brown, shallows blue,
slick pale cyan, boost pad orange, trick ramp purple, rubble grey-violet, sand tan.

| File | What it shows |
|---|---|
| `castle_circuit_cart_surface_road.png` | Cart standing on the grey road, HUD "surface road"; two boost pads ahead. |
| `castle_circuit_cart_surface_grass.png` | Cart on the green grass verge beside the road, HUD "surface grass". |
| `castle_circuit_cart_surface_mud.png` | Cart on the brown mud patch inside a fence, HUD "surface mud". |
| `castle_circuit_cart_surface_shallows.png` | Cart in the blue shallows, HUD "surface shallows". |
| `castle_circuit_cart_surface_slick.png` | Cart on the pale cyan slick strip on the road, HUD "surface slick". |
| `castle_circuit_cart_surface_boost_pad.png` | Cart on the orange boost pad, HUD "surface boost_pad". |
| `castle_circuit_cart_surface_trick_ramp.png` | Cart on the purple ramp deck beside a wall, HUD "surface trick_ramp" (and "wall scrape"). |
| `dungeon_depths_cart_surface_road.png` | Cart on the Dungeon road beside a wall, HUD "surface road". |
| `dungeon_depths_cart_surface_rubble.png` | Cart on the grey-violet rubble zone, HUD "surface rubble". |
| `dungeon_depths_cart_surface_sand.png` | Cart on the tan sand zone, HUD "surface sand". |
| `dungeon_depths_cart_surface_slick.png` | Cart on the slick strip, HUD "surface slick". |
| `dungeon_depths_cart_surface_boost_pad.png` | Cart on the orange boost pad, HUD "surface boost_pad". |
| `dungeon_depths_cart_surface_trick_ramp.png` | Cart on the purple ramp deck, HUD "surface trick_ramp". |

Surface kinds per track come from the baked ground (Castle: road, grass, mud, shallows, slick, boost_pad, trick_ramp;
Dungeon: road, rubble, sand, slick, boost_pad, trick_ramp). Every kind present has its picture.

## Runs

The six vehicle shots are from the second capture batch (`run-logs/` (copies of the ignored `logs/` folder the capture script writes)); the 13 surface shots from the final passes after two
fixes that only touch surface shots (the stand-on triangle must face up, so a ramp's side face is never picked; a raised
camera, because the first mud picture hid the kart behind a wall). The final `drive_test.gd` reproduces the vehicle
shots unchanged (neither fix runs for them). Gates: `gates/README.md`.
