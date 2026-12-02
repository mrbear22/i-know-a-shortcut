# Development

Run `setup.cmd` to install the Godot binary in `tools/godot/` and import assets. After adding scripts with `class_name` or new assets, rerun the import. Launch the game with `play.cmd`.

The first level uses `art/route/jungle_shortcut.blend`. Run `blender -b --python-exit-code 1 -P tools/blender/export_jungle_shortcut.py` to rebuild the Blender source, terrain GLB, and Godot scene. Reimport in Godot before running the game.

Run `play.cmd --test-companion` and host normally to test two-person interactions in one process. The companion spawns beside you and stands in place. Aim at ground or the bottom of the swamp and press F7 to reposition or reset them. F8 makes them jump so you can test the timed catch with F. The companion is excluded from the campaign results and is removed while another player is connected.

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

Edit the partner throw and pull body curves in `art/characters/partner_motion.blend`. Export them with `blender -b art/characters/partner_motion.blend --python-exit-code 1 -P tools/blender/export_partner_motion.py`. Godot solves the palms and feet against the shared contact points during play.

Edit a source matching `art/characters/*_hats.blend` and run `tools/export_characters.cmd` to export the corresponding GLBs and reimport them in Godot. The exporter uses `BLENDER` or searches the standard Steam and Program Files locations. Register a new body and its rig in the pack manifest.

`python tools/blender/export_character_motion.py SOURCE.glb OUTPUT.json` converts the standard UAL2 clips. The shipped input is `Unreal-Godot/UAL2_Standard.glb` inside the UAL2 Standard archive in `assets/free/`. For another selection, add `--mapping MAPPING.json` with `clips` mapping Blender clip names to output keys and, optionally, `bones` mapping source bone names to logical rig joints. The converter requires NumPy. Point the rig entry at the output and bind its roles using the [rig contract](architecture/authoring.md#character-rigs-and-clips).
