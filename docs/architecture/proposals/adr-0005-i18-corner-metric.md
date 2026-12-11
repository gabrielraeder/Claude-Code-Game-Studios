# Proposal: I18 metric across a sharp POLY corner

**Status:** Accepted 2026-12-11 (owner decision: option 1), folded into ADR-0005 v3.6
**Date:** 2026-12-11
**Amends:** ADR-0005 §5 I18 (v3.4), the "Metric" sentence. Nothing is changed in the ADR by this file.
**From:** core-rebuild story 069 AC6 (tools-programmer, under the coordinator's instruction of 2026-12-11).
**Affects:** `src/pipeline/track_checks_bake.gd` `check_i18_sector_metric`; the story 069 QA case "a sharp 90 deg POLY corner measured along the authored line passes"; any Blender-authored track with a sharp corner.

## Finding

I18 (b) measures, along the authored `main` polyline with its corners kept, the ratio of the change in `s` to world distance, and FAILs outside [`sector_metric_min`, `sector_metric_max`] = [0.9, 1.1]. The story's QA case expected a sharp 90 deg POLY corner to PASS when measured along the authored line. Measured on a square course (half side 60 m, road half width 5 m, side-mid gates, 10 m gates; `tests/unit/pipeline/import_check_i18_test.gd`, `test_sharp_square_corner_fails_the_metric_in_every_measured_gate_layout`), no gate layout PASSes:

| Gate layout at each corner | Main metric along the authored line | Outside max |
|---|---|---|
| One gate on the corner bisector (14.1 m wide) | 0.7088 .. 1.4093 | 14.50 m |
| Gates 10 m before and after the corner, none on it | 0.5128 .. 1.9048 | 10.25 m |
| Gates 10 m before and after, plus the bisector gate | 0.7176 .. 1.3855 | 10.25 m |
| Gates 3 m before and after (with or without bisector) | refused by CourseBuilder `gate_sectors` (the 10 m gates cross at the corner) | n/a |

For comparison: a stadium with gates every 11.25 deg on its 40 m arcs reads 0.9991 .. 1.0010, and the same stadium with gates every 45 deg reads 0.9427 .. 1.1014 (the stretched-sector FAIL case).

Why: `s` inside a sector is `gate_s` lerped by `sector_fraction`, which is set by the distances to the two gate planes (ADR-0004 §3). Between non-parallel gate planes that fraction is not proportional to path length, and a sharp corner turns the path by 90 deg at one point, so a sector spanning it cannot read near 1. Adding gates does not help: gates cannot fan out at a single point, and short legs make the gates cross (`gate_sectors` FAIL). The outside distance also passes 0.5 m at the outer corner of the road. This holds for any planar-gate layout, not just the ones measured.

## Options

1. **Exempt a corner window from the metric (recommended).** Skip the (b) ratio for authored-line samples within one road half width (the baked `half_left` / `half_right`, whichever is larger) of a `main` polyline vertex that turns more than a threshold angle. That needs one new `TrackImportLimits` field (for example `sector_corner_turn_deg`). Keep (a) coverage and (c) grid everywhere. The metric still guards every straight and curve. A kart never drives the apex point itself. Cost: a new field and an ADR line. The window is bounded by the road width, so it cannot hide a long stretched sector.
2. **Measure along a rounded line.** Replace each sharp vertex of the authored line with an arc of radius equal to the road half width before sampling, so the metric follows a drivable path. No new field. But it is a heuristic reshaping of the authored line, close to the corner restoration ADR-0005 rejected, and the result depends on the radius chosen.
3. **Keep the rule and ban sharp corners.** A Blender-authored track must bevel its corners (Bezier or a POLY fillet with gates every <= 11.25 deg of turn); the exporter or I18 names the corner. No code change to the metric, but authors carry it, and it contradicts §3 Curves' purpose (POLY vertices exist so sharp corners are measured as authored).

Recommendation: option 1. It keeps [0.9, 1.1] and the authored line, and adds the smallest blind spot.

## Effect on story 069

The QA case is replaced by the measured result: the square-corner test asserts the FAIL in every measured layout, and cites this file. The bounds and the metric are unchanged in code. Castle Circuit and Dungeon Depths are measured under AC10; if either has a sharp POLY corner that FAILs (b), that measurement joins this proposal before any waiver row is considered.

## Decision (2026-12-11)

The owner chose option 1, exempt a corner window from the metric. ADR-0005 §5 I18 states the rule (v3.6). Story 069 implements it: the new `TrackImportLimits.sector_corner_turn_deg` field, its value set from measurement (the smallest single-vertex turn whose window the metric cannot pass with the best gate layout, checked against the stadium cases above), its pin in `pipeline_pins_test.gd`, and the square-corner test turned into a PASS with the window and a FAIL without it. Castle, Dungeon and `test_track` imports must give the same results as before.
