# Development

Run `setup.cmd` to install the Godot binary in `tools/godot/` and import assets. After adding scripts with `class_name` or new assets, rerun the import. Launch the game with `play.cmd`.

The first level uses `art/route/jungle_shortcut.blend`. Run `blender -b --python-exit-code 1 -P tools/blender/export_jungle_shortcut.py` to rebuild the Blender source, terrain GLB, and Godot scene. Reimport in Godot before running the game.

The desert canyon level uses `art/route/desert_shortcut.blend`. Run `blender -b --python-exit-code 1 -P tools/blender/export_desert_shortcut.py` to rebuild it the same way.

The winter pass level uses `art/route/winter_shortcut.blend`. Run `blender -b --python-exit-code 1 -P tools/blender/export_winter_shortcut.py` to rebuild it the same way.

The crew's house (the lobby) uses `art/lobby/house.blend`. Run `blender -b --python-exit-code 1 -P tools/blender/export_house.py` to rebuild it and export `assets/lobby/house.glb`. It takes the wardrobe, fridge and workshop corner from the CC BY models in `art/lobby/sources/` (credited in `assets/lobby/house.ATTRIBUTION.txt`).

The built-in TV channels in `content/packs/core/channels/` are camera flights over the levels recorded with Godot's Movie Maker. Run `python tools/video/render_channels.py` to render them again.

Run `blender -b --python-exit-code 1 -P tools/blender/export_phone.py` to rebuild the phone source in `art/items/` and export its GLB and its right-hand socket for filming upright.

Put recorded sound sources in `assets/sounds/guns/` and `assets/sounds/objects/`. Then run `python tools/audio/cut_sounds.py` (requires ffmpeg) to cut them into normalised clips in `assets/sounds/gameplay/`. Register each clip as a `sound` entry in the pack manifest and reimport in Godot.

## Multiplayer

Sessions run over Steam through the GodotSteam GDExtension in `addons/godotsteam/` (version 4.24, Steamworks 1.65). Keep Steam running and signed in. `project.godot` sets the Steamworks App ID under `steam/initialization/app_data/app_id`. It is currently `480`, Valve's shared test app, so replace it with the game's own ID once it is registered. Steam also needs eight message channels (`steam/multiplayer_peer/max_channels`) because the game sends RPCs on channels up to 7.

Creating a game opens a friends-only Steam lobby. Friends join from an invite, from «Join Game» in the Steam friends list, or from the list of friends' games and received invites on the «Приєднатися» page. «Запросити друзів» (gathering screen and camp menu) opens the Steam overlay's invite dialog when Steam launched the game. `play.cmd` starts Godot outside Steam, where the overlay is unavailable, so the button opens an in-game list of online friends that sends Steam lobby invites instead. A closed game started from Steam with `+connect_lobby <id>` enters that lobby. The lobby records the protocol version, and the content fingerprint is still checked when a player registers.

Run `play.cmd --test-companion` and host normally (requires Steam), then press «Почати експедицію» to test two-person interactions in one process. The companion spawns beside you and stands in place. Aim at ground or the bottom of the swamp and press F7 to reposition or reset them. F8 makes them jump so you can test the timed catch with F. The companion is excluded from the campaign results and is removed while another player is connected.

```powershell
& tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --import
```

## Foundational tests

Run the existing scenarios headless from the repository root. Set `APPDATA` to a separate empty temporary directory for each process. A passing process exits with code 0.

```powershell
& tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . res://tests/content_test.tscn
```

- `content_test` checks pack registration, atomic rejection, removal, and the content fingerprint.
- `team_session_test` checks that a client request updates shared state once, reaches the client, and persists on the host. It attaches a loopback ENet peer through `Main.start_session`, so it runs without Steam. Start the host on port 24739, then run the same scene in a separate process with `-- --client`.

## Architecture audit

In this project's Codex chat, send `audit` or `$architecture-audit`. The first run is BASELINE and later runs are PERIODIC. Send `audit DEEP` for a full re-examination. Reports are saved under `audit/results/`. See [the audit procedure](../AUDIT.md).

## Character export

Edit the partner throw and pull body curves in `art/characters/partner_motion.blend`. Export them with `blender -b art/characters/partner_motion.blend --python-exit-code 1 -P tools/blender/export_partner_motion.py`. Godot solves the palms and feet against the shared contact points during play.

Edit a source matching `art/characters/*_hats.blend` and run `tools/export_characters.cmd` to export the corresponding GLBs and reimport them in Godot. The exporter uses `BLENDER` or searches the standard Steam and Program Files locations. Register a new body and its rig in the pack manifest.

Export the fitted explorer with `blender -b art/characters/man1_boot_fitting.blend --python-exit-code 1 -P tools/blender/export_fitted_explorer.py`. The game registers it as `man1`. The exporter retains the fitted tank top and shorts and adapts the wardrobe from `archive/characters/man1-legacy/export/man1.glb` to the fitted rig.

Rebuild the headwear from its source GLBs with `blender -b --python-exit-code 1 -P tools/blender/export_headwear.py -- PATH_TO_HAT_SOURCES`. Each hat model uses the origin as the center of its crown opening, with its X and Z dimensions expressed in units of head width and depth. The wardrobe fits it to the selected character and attaches it to the head bone.

Run `blender -b INPUT.blend --python-exit-code 1 -P tools/blender/clean_character_surfaces.py -- BODY_ID OUTPUT.blend` on an original wardrobe-ready source to rebuild the fragmented torso and author four-digit hands. The index, middle, little finger and thumb use their existing rig chains. Then run `blender -b INPUT.blend --python-exit-code 1 -P tools/blender/finish_hand_details.py` on the resulting file to replace everything past the forearm with the final wrist, square palm, fingers, side-set thumb and palm creases. It also moves the digit bones to match, and running it again rebuilds the same hand. The separate eye and brow meshes bind to `eye.L`, `eye.R`, `brow.L`, and `brow.R` under `head`.

`python tools/blender/export_character_motion.py SOURCE.glb OUTPUT.json` converts the standard UAL2 clips. The shipped input is `Unreal-Godot/UAL2_Standard.glb` inside the UAL2 Standard archive in `assets/free/`. For another selection, add `--mapping MAPPING.json` with `clips` mapping Blender clip names to output keys and, optionally, `bones` mapping source bone names to logical rig joints. The converter requires NumPy. Point the rig entry at the output and bind its roles using the [rig contract](architecture/authoring.md#character-rigs-and-clips).
