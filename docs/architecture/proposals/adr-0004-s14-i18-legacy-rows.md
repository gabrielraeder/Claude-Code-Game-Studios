# Proposal: I18 rows for the legacy waiver allow-list (Castle Circuit, Dungeon Depths)

**Status:** Accepted 2026-12-11 (Claude, under owner delegation; for owner review), coordinator decision D9 (below)
**Date:** 2026-12-11
**Amends:** ADR-0004 §14 (v3.5, the legacy waiver allow-list) and ADR-0005 §5 I18 (v3.4, "Legacy tracks"). Nothing is changed in either ADR by this file.
**From:** core-rebuild story 069 AC9 / AC10 (tools-programmer, under the coordinator's instruction of 2026-12-11: "if an I18 waiver row would be needed, stop AC9 and write this proposal").
**Affects:** `src/pipeline/legacy_track_waivers.gd` (allow-list constant), `assets/data/core/legacy_track_waivers.tres`, `src/pipeline/track_checks_bake.gd` `check_i18_sector_metric`; story 069 AC9 (Castle through the pipeline) and story 042 AC2, which wait on it.

## Finding

Castle Circuit now imports with no I9 FAIL and with the first-corner waiver applied (I15 passes, `lane_key_separation`
and `fork_lanes` included). The import still refuses it: `TRACK_IMPORT RESULT FAIL 606 fail, 0 not assessed, 2500 warn`
= one I16 slope FAIL (below, not an I18 matter) and 605 I18 FAILs. ADR-0005 I18 says the I18 allow-list rows are added
"by amendment only if the measurement needs them". The measurement needs them, and one part cannot be waived at all.

Measured 2026-12-11 by `check_i18_sector_metric` itself, uncapped, with the shipped limits (outside 0.5 m, metric
[0.9, 1.1], edge WARN 1.7):

- **Castle**: the importer's own inputs from the committed `.glb` (waivers applied as the bake applies them), 9 381
  samples.
- **Dungeon Depths**: replica on the story-034 generator bake (authoring from `tools/legacy_test_bake.gd`
  `build_course`). Its own build refuses on `lane_key_separation` (forks 36 and 144; coordinator decision D6: story
  061), so the course data is the story-034 oracle course `build/legacy_tracks/dungeon_depths_course.res`. 10 157
  samples.

| | Castle | Dungeon |
|---|---|---|
| (a) road edge / line outside its sector, FAIL count | 594 | 358 |
| (a) largest outside | 10.478 m (main left edge, sectors 137-141) | 5.051 m (main left edge, sectors 115-123) |
| (a) by route and line | main left 299 (max 10.478), main right 58 (2.423), drawbridge left 107 (4.501), drawbridge right 125 (5.583), secret_passage right 5 (1.861) | main left 221 (5.051), main right 137 (4.747) |
| (a) sample outside every sector | 0 | 0 |
| (b) main centre metric FAIL count | 11 | 12 |
| (b) range of the failing values | -2.3304 .. 3.7199 | -5.7958 .. 7.2165 |
| (c) grid pose outside its sector | 0 (max 0.000 m) | 0 (max 0.000 m) |
| WARN main edge ratio over 1.7 | 158, max 45.715 | 117, max 48.159 |

Every (a) FAIL is on a sequential sector (gate k to k+1), none on a fork link: the road is wider than the gates there
(the frozen tracks' gates span the kart line, not the full deck), so the edges leave the sectors.

**Coordinator decision D7 split** (FAILs inside vs outside sharp-corner windows; window = one road half width, the
larger of the baked main `half_left` / `half_right` at the nearest baked sample, around an authored main vertex whose
horizontal turn exceeds the threshold): at 30 deg **neither track has a single such vertex**, and at 15 deg neither
does either (the frozen polylines are dense: Castle main 922 points, turns are spread over many vertices). So every
FAIL of both tracks is outside a corner window; `adr-0005-i18-corner-metric.md` does not bear on them.

**Every (b) FAIL is at a fork**, on both tracks: the main centre sample falls in the fork gate's sector towards the
branch (Castle 29>222 and 96>203; Dungeon 36>188, 84>218, 144>232) or in the first main sector after it (Castle
30>31, 97>98; Dungeon 38>39, 85>86, 145>146). Away from forks the main metric of both tracks is inside [0.9, 1.1]
(no other (b) line). The negative values (`s` running backward across the fork) cannot be waived under the rows ADR-0005
I18 proposes (`sector_metric_min` lower only and above 0).

## Options

1. **Waiver rows for (a) only, and fix (b) in the check (recommended).**
   - Allow-list row `sector_outside_max_m`: raise only, `measured` rounded up to 0.1 m, per legacy track, as ADR-0005
     I18 already drafts. Values: Castle 10.5 (measured 10.478), Dungeon 5.1 (measured 5.051). Castle's 10.5 m is
     large next to the 0.5 m rule: what a kart on that edge reads as its course distance there was not measured
     here (not assessed). Accepting the row accepts it for the frozen tracks only (no Blender-authored track gets a
     row).
   - (b): measure `main`'s centre line in main's own lane, that is, when a sample's sector is a fork link to a
     branch gate (or the first main sector after a fork whose s jumped), use the main link's sector at that gate
     (the fork lanes of `CourseBuilder.fork_lanes` give the lane). This is a change to `check_i18_sector_metric`'s
     sector choice, not a limit, so it needs the ADR-0005 I18 text to say which sector a main sample is measured in.
     No waiver row for the metric is then needed by today's numbers.
2. **Rows for (a) and the metric.** `sector_metric_max` raise to 3.72 (Castle) / 7.22 (Dungeon) is above the 1.74
   window bound the draft rows forbid, and `sector_metric_min` would have to go below 0. Not possible within ADR-0005's
   own limits; listed for completeness.
3. **Fix the data instead of waiving (a).** Widen the legacy gates over the failing stretches on the extractor side
   (story 034 owns `gate_s` and gate geometry of the oracle) so the sectors cover the deck. Keeps the rule whole and
   costs a re-extraction, a re-run of story 034's equivalence and a new Castle `.blend`. Dungeon would follow in story
   061.
4. **Exempt legacy tracks from I18 (a) entirely.** Simplest; loses the coverage guarantee on the two tracks that will
   be raced most.

Recommendation: option 1 for (b) (check fix, needed whatever is chosen for (a), since no waiver can cover it), and
option 1 or 3 for (a) at the coordinator's call. No row is added in code before a decision (story 069 Implementation
Notes, "Legacy I18 waivers").

## Also blocking AC9 (not I18; reported here so the decision sees all of it)

- **I16 slope clause** (ADR-0003 v5 §5, ADR-0005 I16 v3.4): `TRACK_IMPORT FAIL I16 Climbable: ground_road surface 0
  triangle 29231 at (-100.847, -162.494, 5.522) (Blender): ground slope 31.3 deg over ground_max_slope_deg 26.5 and
  0.585 m tall (over max_step_up 0.5 m) inside the corridor of route main at sample 759`. One frozen road triangle.
  The legacy allow-list has no slope row. Options: a per-track, per-triangle-region row (an amendment), or move that
  face to the wall layer in the blend source (changes collision: AC3's "collision unchanged triangle for triangle"
  would no longer hold for one triangle).
- **Mesh `track_check` (`mesh.slope`, story 035, now that `ground_max_slope_deg` exists)**: `FAIL
  unmirrored.mesh.slope route main sample 767 lateral -9.0 m: ground 85.0 deg steep` and the mirrored twin at +9.0 m.
  The same stretch (main samples 759-767). Reported for AC10; it does not gate the import.

## Evidence

- `production/qa/evidence/core-rebuild-story-069/castle_run/` (the Castle chain of 2026-12-11: `track_build.txt`,
  `castle_circuit.import.log.txt`, `compare_waived.txt`, `audit.txt`, `blend_source.txt`, `exit_codes.txt`).
- `production/qa/evidence/core-rebuild-story-069/ac10_i18/i18_measure_corner30.txt`, `i18_measure_corner15.txt`
  (every I18 line of both tracks, uncapped, and the split tables), `i18_measure.gd.txt` (the diagnostic that made
  them).

## Decision D9 (2026-12-11, coordinator, under owner delegation; for owner review)

- **(b) metric:** option 1. `check_i18_sector_metric` locates a `main` centre sample in `main`'s own lane at a fork (ADR-0005 §5 I18, amended v3.5). No metric row.
- **(a) coverage:** option 1. Allow-list row `sector_outside_max_m` (raise only, per track, `measured` rounded up to 0.1 m): Castle 10.5 m, Dungeon 5.1 m (ADR-0004 §14 v3.6). Option 3 (widen the frozen gates) was not taken now because it re-opens story 034's equivalence baseline and the Castle `.blend`; it is logged as tech debt (widen the gates in Castle's `.blend`; Dungeon in story 061; then remove the rows). Story 069 also measures how many Castle (a) samples lie more than `CourseTuning.lost_distance` (4.0 m) outside their sector, i.e. road positions where a kart would be judged off course, and retains it.
- **I16 slope triangle 29231:** no waiver row. ADR-0005 I16 says such a triangle must be on the wall layer, so the blend source moves that one face to the wall layer (geometry unchanged, layer changed), and story 069 shows bots still complete Castle laps (`castle_laps_respawn_test`). If they do not, it stops and reports.

