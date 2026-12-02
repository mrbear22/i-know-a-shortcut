# Development

Run `setup.cmd` to install the Godot binary in `tools/godot/` and import assets. After adding scripts with `class_name` or new assets, rerun the import. Launch the game with `play.cmd`.

```powershell
& tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --import
```

## Foundational tests

Run the existing scenarios headless from the repository root. Set `APPDATA` to a separate empty temporary directory for each process. A passing process exits with code 0.

```powershell
& tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/route_test.tscn
```

- `content_test` checks pack registration, atomic rejection, removal, and the content fingerprint.
- `route_test` checks seed reproducibility, variation across seeds, and section continuity.
- `team_session_test` checks that a client request updates shared state once, reaches the client, and persists on the host. Start the host on port 24739, then run the same scene in a separate process with `-- --client`.

## Character export

Edit `art/characters/man{1,3,4,5}_hats.blend` and run `tools/export_characters.cmd` to export GLBs and reimport them in Godot. The exporter uses `BLENDER` or searches the standard Steam and Program Files locations.
