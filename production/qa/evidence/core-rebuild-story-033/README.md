# Core-rebuild story 033 evidence

- `gates/`: SUPERSEDED. The first gate run, hung in `regression/bump/`: the native class was then named `RaceRanking`, which clashed with `src/legacy/race/race_ranking.gd` `class_name RaceRanking`, so `src/legacy/main.gd` failed to parse (see the top of `gates/regression/bump/host.txt`) and the game never reached `--quit-after`. The processes were stopped by hand. Kept as the record of the clash; not evidence for the story.
- `gates2/`: gates after the rename to `KartRanking` (commit b1350142's code).
- `gates3/`: gates after the revise (review fixes).
- `bench/`: the budget evidence, `tools/bench_course.gd`, 3 runs; `bench_course-report.txt` aggregates them. Debug build (upper bound), GDScript stand-in for the bot route reads, net send not measured.
- `mutation/`: `mutation.txt` (M1-M8, the first pass; M7/M8 copied from `mutation_run1_badpath.txt`, whose M1-M6 ran against a wrong suite path and count for nothing); `gates3/mutation/mutation.txt` re-runs M1-M8 and adds the revise mutants.
