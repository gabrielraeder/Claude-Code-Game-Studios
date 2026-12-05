# Story 038: real fixtures (run "a" before the final code, run "b" on the committed code) through the post-import script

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
