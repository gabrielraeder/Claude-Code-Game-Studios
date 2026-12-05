# Story 038: real fixtures through the post-import script

`run_fixture_import.sh` builds a scratch project outside the repo with a minimal `project.godot` and copies of
`src/pipeline/*`, the registries, the limits, `tools/track_import_preset.gd` and the four story-037 fixtures.
Each fixture goes to `tracks/<id>/<id>.glb`. A fifth file, `tracks/wrong_folder/wrong_folder.glb`, is a copy
of asymmetric_track (a negative case for I2). The script writes each preset with the real preset tool, then
runs `godot --headless --path <scratch> --import`.

- `preset_a.txt`: the five presets written (`import_script/path` = the pinned post-import script).
- `import_a.txt`: the full `--import` output.
  - asymmetric_track, far_vertex and mover_track: I1-I8 PASS, then `RESULT PASS`.
  - failing_unknown_surface: `FAIL I5` (surf_not_registered), then `RESULT FAIL`.
  - wrong_folder: `FAIL I2` (the track id is not the folder name), then `RESULT FAIL`.
  - `import rc=0`: a refusal does not change the exit code (NV-5); success is read only from the RESULT line.
- `imported_a.txt`: `.godot/imported/`. The refused files have an `.md5` and no `.scn`, because the script
  returned null and the importer wrote nothing for them.
- `files_added_by_import.txt`: outside `.godot/`, the run added only engine `.uid` files and the preset
  `.import` files. The post-import script wrote no file.

## Correction (story 038 revise, review B1)

Runs "a" and "b" (the `*_a.txt`, `*_b.txt` files) ran on the working tree before commit 44f5ed9. They
recorded no HEAD and no clean-tree check, so "b" is not proven to be the committed code. `run_fixture_import.sh`
in this folder is now the revise script, not the one that made a and b.

Both runs are superseded by `production/qa/evidence/core-rebuild-story-038/revise/fixture_import/`. That run
copies the scripts from `git show HEAD:` and records HEAD, a clean-tree check and the sha256 of the scripts
(`head.txt`). It also covers the review E1 behaviour:
1. a first import;
2. a plain second `--import`, which prints no TRACK_IMPORT line;
3. a forced reimport, after deleting each track's `.md5` and `.godot/editor/filesystem_cache10`, which
   prints one RESULT line per track (`summary.txt`).
