# Proposal: ADR-0004 §5, ranking key is lap, then distance

**Status:** Proposed — awaiting owner (written by Claude under delegation, 2026-12-05)
**Amends:** `docs/architecture/adr-0004-course-data-format.md` §5 "Laps and ranking", the **Ranking** bullets. The ADR is not edited by this proposal.
**Affects:** story 033 (closed 2026-12-05, deviation 3 left open for this amendment); GDD `design/gdd/course-data.md` §3.3.4 (same change, game-designer edit); Lap & Position stories that consume `KartRanking` (051, 057).

## Problem

Story 033's criterion orders "by finish, then lap, then `distance`". ADR-0004 §5 and GDD §3.3.4 say distance only. Story 033 kept the criterion and recorded the gap:
- `production/epics/core-rebuild/story-033-race-ranking-and-progress-budget.md`, Completion Notes deviation (3): "Ranking keeps lap before distance (story criterion) while ADR-0004 §5 and GDD §3.3.4 say distance only; an amendment is proposed to the owner, not made."
- Calls beyond the design: "Lap before distance, using `get_lap()` not `max_lap` (`kart_ranking.cpp`, `test_a_higher_lap_ranks_first_even_with_less_distance`)" and "Finish state is an input (`finish_tick` per slot, -1 while racing); finished karts are ordered by finish tick, then slot".
- `native/src/race/kart_ranking.h` header: the lap key is a guard; `distance` is continuous across laps, so lap and distance agree except around a refused line crossing and on wire values where the two disagree.

## Current text (ADR-0004 §5, quoted)

> **Ranking** (Lap & Position):
> - Finished karts come first, ordered by finish time.
> - The rest are ordered by `distance`, descending.
> - Ties are broken by `RacerRegistry` slot on every PC.

## Proposed text (ready to paste)

> **Ranking** (Lap & Position; amended v3.5, owner decision YYYY-MM-DD, story 033):
> - Finished karts come first, ordered by finish tick (the tick of the line crossing that finished the race), then slot.
> - The rest are ordered by `lap` (the current `lap`, not `max_lap`), descending, then by `distance`, descending.
>   - For a local kart the two keys give the same order, because `distance` is continuous across a valid crossing. The lap key is a guard for the cases where they can disagree: the ticks around a refused or reversed line crossing, and remote karts, whose wire `lap` and `distance` are quantised and sampled separately.
>   - The current `lap` is used, not `max_lap`, so a kart that reversed over the line ranks by where it is now, consistent with its `distance`.
> - The wrong-way flag plays no part in ranking.
> - Ties are broken by `RacerRegistry` slot on every PC.

## Consequences

- **Code and tests:** none. `KartRanking` (`native/src/race/kart_ranking.cpp`) and `tests/unit/race/race_ranking_test.gd` (11 tests, mutants M1-M6 killed) already implement this text. The `kart_ranking.h` comment saying an amendment is pending should be updated once accepted.
- **Schema, `bake_key`, golden hash:** unaffected (ranking is not stored and not in the frozen traces).
- **GDD:** §3.3.4 "the rest by `distance`, descending" needs the same wording.

## Alternatives considered

1. **Distance only (the ADR as written):** simplest, and equal on local karts; but a remote kart whose wire `distance` lags its wire `lap` by a quantisation step can rank one place wrong for a tick at the line. Rejected because the guard costs one integer compare.
2. **`max_lap` instead of `lap`:** a kart that reversed over the line would rank ahead of a kart with more `distance`, contradicting what the HUD shows. Rejected.

## Owner choices

1. **Accept lap, then distance (Recommended):** records what is built and tested; no code change.
2. **Revert to distance only:** code and tests change in `KartRanking`; story 033 reopens.
