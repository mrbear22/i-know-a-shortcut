# Development

Run `setup.cmd` to install the Godot binary in `tools/godot/` and import assets. After adding scripts with `class_name` or new assets, rerun the import. Launch the game with `play.cmd`.

Export the prototype terrain from its edited `.blend`, then reimport in Godot. The route's `src/route/*_shortcut.tscn` contains its Godot markers, supplies and environment.

```powershell
blender -b art/route/jungle_shortcut.blend --python-exit-code 1 -P tools/blender/export_asset.py -- assets/route/jungle_shortcut.glb
blender -b art/route/desert_shortcut.blend --python-exit-code 1 -P tools/blender/export_asset.py -- assets/route/desert_shortcut.glb
blender -b art/route/winter_shortcut.blend --python-exit-code 1 -P tools/blender/export_asset.py -- assets/route/winter_shortcut.glb
```

Export the edited house with `blender -b art/lobby/house.blend --python-exit-code 1 -P tools/blender/export_house.py -- assets/lobby/house.glb`. The exporter bakes mesh modifiers in memory, batches static geometry by material and carries marker metadata into the GLB. The host fills the `Photo_*` frames with stills from recorded expeditions. The `Spawn` marker's `View` extra names the camera mode on arrival (`first_person`, `third_person`, `front` or `combined`); F5 still cycles it. See `assets/lobby/house.ATTRIBUTION.txt` for credits.

The original prototype recipes are `tools/blender/bootstrap_house.py` and `tools/blender/bootstrap_{jungle,desert,winter}_shortcut.py`. To generate a fresh copy, run `blender -b --python-exit-code 1 -P tools/blender/bootstrap_jungle_shortcut.py -- NEW_DIRECTORY`, substituting the recipe you need. The recipe creates the requested directory and writes the corresponding `art/`, `assets/` and route `src/` files inside it. The house recipe reads its furniture from `art/lobby/sources/` and Quaternius objects from `assets/free/`.

The built-in TV channels in `content/packs/core/channels/` are camera flights over the levels recorded with Godot's Movie Maker. Run `python tools/video/render_channels.py` to render them again.

Edit item meshes and grip sockets in their `.blend` sources. Export a standalone item scene with `blender -b SOURCE.blend --python-exit-code 1 -P tools/blender/export_asset.py -- OUTPUT.glb`. For the phone the source is `art/items/phone.blend` and the output is `assets/items/phone.glb`. Save the edited `.blend` in Blender before exporting.

Put recorded sound sources in `assets/sounds/guns/` and `assets/sounds/objects/`. Then run `python tools/audio/cut_sounds.py` (requires ffmpeg) to cut them into normalised clips in `assets/sounds/gameplay/`. Register each clip as a `sound` entry in the pack manifest and reimport in Godot.

## Multiplayer

Sessions run over Steam through the GodotSteam GDExtension in `addons/godotsteam/` (version 4.24, Steamworks 1.65). Keep Steam running and signed in. `project.godot` sets the Steamworks App ID under `steam/initialization/app_data/app_id`. It is currently `480`, Valve's shared test app, so replace it with the game's own ID once it is registered. Steam also needs eight message channels (`steam/multiplayer_peer/max_channels`) because the game sends RPCs on channels up to 7.

Creating a game opens a friends-only Steam lobby. Friends join from an invite, from «Join Game» in the Steam friends list, or from the list of friends' games and received invites on the «Приєднатися» page. «Запросити друзів» (gathering screen and camp menu) opens the Steam overlay's invite dialog when Steam launched the game. `play.cmd` starts Godot outside Steam, where the overlay is unavailable, so the button opens an in-game list of online friends that sends Steam lobby invites instead. A closed game started from Steam with `+connect_lobby <id>` enters that lobby. The lobby records the protocol version, and the content fingerprint is still checked when a player registers.

Run `play.cmd --test-companion` and host normally (requires Steam), then press «До штабу» and stand on the garage overlay for three seconds to test two-person interactions in one process. The companion spawns beside you and stands in place. Aim at ground or the bottom of the swamp and press F7 to reposition or reset them. F8 makes them jump so you can test the timed catch with F. The companion is excluded from the campaign results and is removed while another player is connected.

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

Run `tools/export_characters.cmd` to export the four current explorers and reimport them in Godot. The exporter uses `BLENDER` or searches the standard Steam and Program Files locations. Register a new body and its rig in the pack manifest.

Export Jacques with `blender -b art/characters/jacques.blend --python-exit-code 1 -P tools/blender/export_fitted_explorer.py`. The game registers `jacques.glb` as `man1`. The exporter retains the fitted tank top and shorts and adapts the wardrobe from `archive/characters/man1-legacy/export/man1.glb` to the fitted rig.

Export Henri, Brian, and Caspar with `blender -b art/characters/retopology_review/henri_brian_caspar.blend --python-exit-code 1 -P tools/blender/export_explorer_lineup.py`. The export bakes the lineup proportions into the rest rig and mesh, strips the review pose, and fits Jacques's wardrobe to the three bodies. The catalog retains their original body IDs.

Rebuild the headwear from its source GLBs with `blender -b --python-exit-code 1 -P tools/blender/export_headwear.py -- PATH_TO_HAT_SOURCES`. Each hat model uses the origin as the center of its crown opening, with its X and Z dimensions expressed in units of head width and depth. The wardrobe fits it to the selected character and attaches it to the head bone.

Run `blender -b INPUT.blend --python-exit-code 1 -P tools/blender/clean_character_surfaces.py -- BODY_ID OUTPUT.blend` on an original wardrobe-ready source to rebuild the fragmented torso and author four-digit hands. The index, middle, little finger and thumb use their existing rig chains. Then run `blender -b INPUT.blend --python-exit-code 1 -P tools/blender/finish_hand_details.py` on the resulting file to replace everything past the forearm with the final wrist, square palm, fingers, side-set thumb and palm creases. It also moves the digit bones to match, and running it again rebuilds the same hand. The separate eye and brow meshes bind to `eye.L`, `eye.R`, `brow.L`, and `brow.R` under `head`.

`python tools/blender/export_character_motion.py SOURCE.glb OUTPUT.json` converts the standard UAL2 clips. The shipped input is `Unreal-Godot/UAL2_Standard.glb` inside the UAL2 Standard archive in `assets/free/`. For another selection, add `--mapping MAPPING.json` with `clips` mapping Blender clip names to output keys and, optionally, `bones` mapping source bone names to logical rig joints. The converter requires NumPy. Point the rig entry at the output and bind its roles using the [rig contract](architecture/authoring.md#character-rigs-and-clips).

## Windows packaging

The Windows CI job runs the existing content and ENet scenarios, exports the Windows data pack, and starts the packed project. To build a Windows executable locally, install export templates matching the Godot version in `tools/setup.ps1`, choose an existing output directory, and use the `Windows Desktop` preset.

```powershell
& tools/godot/Godot_v4.7.2-stable_win64_console.exe --headless --path . --export-release 'Windows Desktop' 'C:/Builds/Shortcut/Shortcut.exe'
```

Keep the executable, its PCK and the GodotSteam DLLs produced by the export together. For a data pack only, use `--export-pack 'Windows Desktop' PATH.pck`.
