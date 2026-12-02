# Development

Run `setup.cmd` to install the Godot binary in `tools/godot/` and import assets. After adding scripts with `class_name` or new assets, rerun the import. Launch the game with `play.cmd`.

```powershell
& tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --import
```

## Foundational tests

Run the existing scenarios headless from the repository root. Set `APPDATA` to a separate empty temporary directory for each process. A passing process exits with code 0.

```powershell
& tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/content_test.tscn
```

- `content_test` checks pack registration, atomic rejection, removal, and the content fingerprint.
- `team_session_test` checks that a client request updates shared state once, reaches the client, and persists on the host. Start the host on port 24739, then run the same scene in a separate process with `-- --client`.

## Architecture audit

In this project's Codex chat, send `audit` or `$architecture-audit`. The first run is BASELINE and later runs are PERIODIC. Send `audit DEEP` for a full re-examination. Reports are saved under `audit/results/`. See [the audit procedure](../AUDIT.md).

## Character export

Edit a source matching `art/characters/*_hats.blend` and run `tools/export_characters.cmd` to export the corresponding GLBs and reimport them in Godot. The exporter uses `BLENDER` or searches the standard Steam and Program Files locations. Register a new body and its rig in the pack manifest.

`python tools/blender/export_character_motion.py SOURCE.glb OUTPUT.json` converts the standard UAL2 clips. The shipped input is `Unreal-Godot/UAL2_Standard.glb` inside the UAL2 Standard archive in `assets/free/`. For another selection, add `--mapping MAPPING.json` with `clips` mapping Blender clip names to output keys and, optionally, `bones` mapping source bone names to logical rig joints. The converter requires NumPy. Point the rig entry at the output and bind its roles using the [rig contract](architecture/authoring.md#character-rigs-and-clips).

## Jungle environment

The editable terrain is `art/route/test_spiral.blend`. Keep the `-col` suffix on solid terrain meshes for Godot collision. Run `blender -b --python-exit-code 1 -P tools/blender/export_test_spiral.py` to rebuild the Blender source, both Y-up GLBs, the foliage scene and the existing expedition scene. The exporter clips the pool surface to the submerged ground. Reimport the assets and start a new campaign through **Створити гру**.
