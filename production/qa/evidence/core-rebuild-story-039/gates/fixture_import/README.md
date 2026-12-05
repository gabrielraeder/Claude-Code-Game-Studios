# Superseded fixture run (story 039 gates, 2026-12-05)

This run (gates2.sh -> runfix2.sh) is kept for two findings and is superseded by `../fixture_import_v4/`:

- The story 037 fixtures asymmetric_track, far_vertex and mover_track (and the wrong_folder copy) FAIL I15 on
  three CourseBuilder checks: `respawn_progress`, `respawn_drop` and `grid_spacing` (summary.txt). The checks
  are right and the fixtures lack what ADR-0004 requires (see the story's gates record). No package was
  written, so the NV-10 phases had nothing to test.
- `pck_read.txt` is empty of results: the first reader loaded and instantiated the packed scene and hung at
  engine exit; its printed lines were lost when it was stopped (by this story's agent, its own process).
  The reader now writes a report file and runs under a timeout.
