# I Know a Shortcut! architecture audit

## Snapshot

- Audit date and time at inspection start: 2026-12-03 13:46 EET (+02:00).
- Mode: PERIODIC. Compared with `audit/results/2026-12-02_e05755d_BASELINE.md`.
- Git: `main`, `70e1cee` (`Merge origin/main and preserve combined gameplay and animation changes`). Nine commits since the baseline commit `e05755d`, including `927791b Major refactoring`, `f50dbc3 Build jungle shortcut and cooperative traversal` and `ac681dd Gear stall, backpack…`.
- Working tree: not clean. There are 24 modified tracked files (682 insertions and 239 deletions in `src`, `content`, `docs`, four `*_hats.blend` sources and four character GLBs). Untracked files include `art/items/phone.blend`, `assets/items/phone.glb`, four character atlas PNGs, five new Blender scripts and `tools/trailer/`. Findings that come only from uncommitted code are marked as such. They are not part of the committed `70e1cee` state.
- Toolchain: Godot `4.7.2.stable.official.ed1daf0bf` (console `--version`). GDScript, Forward Plus, D3D12, Jolt and ENet (`project.godot`). Sampled GLBs record `Khronos glTF Blender I/O v5.3.43`.

## Executive summary

The architecture is trending better. Three of the baseline's eight findings are resolved with current evidence:
- Route settlement now commits before publishing and lets the crew retry.
- Optional item removal keeps the saved selection.
- Body packs are validated against a rig contract with data-bound clip roles.

Shipped items, bodies, rigs, cosmetics and props now load through `content/packs/core/manifest.json`, using the same resolver as mods. The first level is now Blender-authored, with markers and seeded variant slots.

Two new problems lead the remaining risk:
- **Weapon behaviour is keyed by item ID in code (HIGH).** It ignores the manifest `use` capability, so derived or modded melee and firearm items do not work without code edits. The uncommitted axe and shovel extend this pattern.
- **Headless runtime error spam (MEDIUM regression, uncommitted).** An uncommitted change produces 91 runtime errors per run in the headless shared-state test.

Route topology still depends on the procedural `RoutePlan` themes, and level selection is a single scene reference outside the pack system.

## Project map

| Area | Implementation and entry points |
| --- | --- |
| App and UI | `src/main.tscn` → `Main` (`src/core/main.gd`) owns menu, camp, navigation cutscene, journey and settlement. `course_scene` is a single exported `PackedScene` (`main.gd:10,176–189`, `main.tscn:8`). |
| Definitions | `Content` autoload (`src/content/catalog.gd`) discovers `res://content/packs/*/manifest.json` and `user://mods/*/manifest.json` in one `rebuild()`, with dependency ordering, atomic `_install()` and per-kind `_validate()` (`catalog.gd:27–131,133–188,220–290`). The core manifest has 24 items, 8 contracts, 50 props, 4 bodies, 1 rig and 32 cosmetics. `src/data/*_db.gd` are now thin query facades (`item_db.gd:7–15`). |
| Models and rigs | `ContentModel.read` takes bounded, embedded-only GLBs from mods (`content_model.gd:8–39`). `CharacterRig` validates the skeleton, required logical bones, skinning, calibration and motion-role bindings (`character_rig.gd:11–73`). `PlayerModel` reads its rig and motion from the catalog (`player_model.gd:120–121,679`). |
| Items and interactions | `RouteResources._spawn_equipment` builds bodies, box collision and authored `GripLeft`/`GripRight` markers (`route_resources.gd:142–170`). `ItemModels.build` handles layouts (`item_models.gd:60–103`) and falls back to ID-named procedural meshes (`105–180`). `ExpeditionGrip` turns markers or geometry into hand contacts (`expedition_grip.gd:193–224`). `RouteWeapons` holds melee and firearm stats by item ID (`route_weapons.gd:8–21`). |
| Level and generation | `jungle_shortcut.tscn` (from `art/route/jungle_shortcut.blend` via `tools/blender/export_jungle_shortcut.py`) supplies the start, finish, recovery, rest, wet zones, checkpoints, supplies, equipment, vehicle spawn, 374 markers and `CourseModules` slots. `RouteJourney.setup` dresses authored markers through `Content.prop` and picks one variant per slot from the run seed (`route_journey.gd:126–176`). `RoutePlan` (`THEMES`, `LENGTH`, `SEGMENT`) still drives streamed terrain, currents, checkpoint placement and resource positions (`route_plan.gd:3–60`, `route_journey.gd:2307,2378`, `route_rescue.gd:192,301`, `route_resources.gd:210,225,387–406`). |
| Authority and persistence | `Net` handles membership and the handshake (protocol 34 in the working tree). `Game._commit` writes before it installs state and snapshots (`game.gd:83–94`). `TeamRules.restore` handles migration and unavailable content (`team_rules.gd:21–64`). `RouteJourney` runs the host simulation and replication. |
| Development | `tools/setup.ps1`, `play.cmd` and `tools/export_characters.cmd`. Blender scripts handle the level, phone, partner motion and characters. There are two foundational scenes under `tests/`. No CI workflow (`.github` is absent) and no export presets are tracked. |

## Compliance matrix

| Principle | Status | Maturity | Confidence | Trend | Evidence and reason |
| --- | --- | ---: | --- | --- | --- |
| Generic runtime and editable content properties | PARTIAL | 2 | HIGH | UNCHANGED | Item stats, layouts, rotations and sizes are now in the manifest. Melee and firearm numbers, the axial-tool list and the building list are keyed by ID in code (`route_weapons.gd:8–24`, `expedition_grip.gd:25`). Tree heights and tree model names are in `route_terrain.gd:8–11`, and procedural templates are named by ID in `item_models.gd:107–177`. The vehicle's parts and seats are in `route_vehicle.gd:5–50`. |
| Unified built-in and mod discovery, validation, registration and loading | PARTIAL | 3 | HIGH | IMPROVED | Both origins go through one `rebuild()`/`_install()` path, and `core` is just a reserved pack (`catalog.gd:74–131`). Several things bypass it: the level (`main.gd:10`), partner motion (`player_model.gd:1052` preload), and route textures and shaders. The `user://mods` discovery path is exercised only through in-memory dictionaries in the test. |
| Pack schema, conflicts and safe optional removal | PARTIAL | 3 | HIGH | IMPROVED | The schema and an `api` field are checked (`catalog.gd:97`). Packs use namespaces, reserved fields, exact-version `requires`, cycle detection and atomic rejection. Removed gear is kept in `unavailable_loadout` and comes back on reinstall (`team_rules.gd:36–55`). The fingerprint covers definitions, including model and motion digests (`catalog.gd:130,176,229`). |
| Blender ownership and reproducible exports | PARTIAL | 3 | MEDIUM | IMPROVED | The level, phone (with sockets), partner motion and characters have scripted Blender exports (`docs/development.md`). The jeep's seats, parts and collision are still in code. Template item collision persists for model derivatives (Finding 5). The phone source and exporter are untracked. |
| Rig and clip contract | PARTIAL | 3 | HIGH | IMPROVED | Body acceptance validates the skeleton, required bones, clavicles, skinning and calibration. Rig roles bind clip, mask and offset with sample checks (`character_rig.gd`). The role set is fixed in code (`ROLES`), and partner motion bypasses the rig entry. |
| Seeded assembly from authored modules, validation and fallback | PARTIAL | 2 | HIGH | IMPROVED | Authored markers and `CourseModules` variants are chosen by seed (`route_journey.gd:144–149`). There are no sockets or compatibility rules between modules, no connectivity, clearance or overlap acceptance, and no failure diagnostics. Procedural `RoutePlan` themes still shape topology. |
| Runtime boundaries, lifecycle, and definition/instance split | PARTIAL | 3 | HIGH | UNCHANGED | Catalog definitions are duplicated on read (`catalog.gd:53`). `RouteJourney` is 3588 lines and combines input, simulation, presentation and replication. `TeamRules.describe` still calls `UIK.money` (`team_rules.gd:153`). |
| Multiplayer authority and save evolution | PARTIAL | 3 | HIGH | IMPROVED | Settlement and campaign reset are commit-first, with retry and late-joiner error sync (`game.gd:62–81`, `main.gd:162–232`). Protocol and save-schema gates exist. Reconnect identity and contention are not defined (`net.gd` has no resume token). |
| Foundational checks and regression controls | PARTIAL | 2 | HIGH | UNCHANGED | Both scenarios pass. They cover catalog registration and removal, plus one host/client purchase. They do not detect the new headless runtime errors (both exit 0 regardless), mod disk discovery, settlement or level loading. There is no CI. |
| Diagnostics, build controls and performance | PARTIAL | 2 | MEDIUM | UNCHANGED | Pack rejections name the pack, ID and reason. `export_characters.cmd` now stops on failure. `setup.ps1:19–21` still ignores the import exit code and downloads Godot without a checksum. No performance budgets were found. |
| Repository conventions and Ukrainian UI | PARTIAL | 2 | HIGH | UNCHANGED | Player strings are Ukrainian (manifest, `main.gd:212`, `game.gd:52,58`). There are 2338 inferred `:=` declarations under `src`, 31 of them added in the current diff. A tracked `src/data/task_db.gd.uid` has no script. |

## Required architectural probes

### A. Add and remove a representative content pack

**Phone (`camera` ID).** The definition is at `content/packs/core/manifest.json` (item `camera`, `use: camera`, `model_layout: fit`, `model_size`, `model: res://assets/items/phone.glb`). This is working-tree content: `phone.glb` is untracked. The path:
- `catalog.gd:168–176` loads the model and records its sha256.
- `_validate` checks the layout and size (`catalog.gd:244–260`).
- The shop and loadout read the catalog. `TeamRules` keeps `camera` as a starter and recovery ID (`team_rules.gd:10,45–47`).
- `route_resources.gd:142–170` creates the body, box collision and grip markers. `route_journey.gd:3108` selects filming by `use == "camera"`.

Adding a comparable recorder needs only a manifest entry and a GLB. Removing the shipped `camera` from `core` would trigger the starter fallback, which writes `owned["camera"] = 1` for an unregistered ID. That is harmless because it is kept as unavailable, but the starter assumption is coupled to the core ID.

A disk-installed mod derivative was not exercised. The foundational test uses in-memory manifests (`tests/content_test.gd`). This part is **UNVERIFIED**.

### B. Edit authored transforms in Blender

**Phone grips.** `art/items/phone.blend` → `tools/blender/export_phone.py` → `assets/items/phone.glb`. The GLB contains `GripLeft` and `GripRight` nodes. At runtime these markers become `grip_markers` (`route_resources.gd:154–160`), and `ExpeditionGrip.contacts` uses their authored position and frame directly (`expedition_grip.gd:193–201`). The `fit` layout scales the whole instance, including its sockets, to `model_size` (`item_models.gd:97–101`), so the sockets stay consistent with the visual. The manifest `model_size` is a second size source alongside the GLB bounds. It is a deliberate fit target, not a conflicting offset.

**Remaining overrides:**
- Weapons use `model_rotation` and `model_length` from the manifest, but their grip distance and `shaft_x` come from `RouteWeapons.MELEE`.
- The jeep's seats, parts and grips are in `route_vehicle.gd:5–50`.

Blender edit → re-export → in-game result was **UNVERIFIED** (no interactive run).

### C. Add an animation

**UAL2 walk.** `export_character_motion.py` writes `assets/characters/motion/ual2.json`. The core `rig` entry binds `walk` → clip `walk` with a mask and offset. `CharacterRig.valid_motion` checks the binding and track sizes, and `PlayerModel` reads `_rig["clips"]["walk"]["clip"]` (`player_model.gd:679`).

Replacing a clip for an existing role is data-only. A new role requires adding it to `CharacterRig.ROLES` and a call site in `PlayerModel` or `RouteJourney`. Rescue and partner poses come from `partner_motion.tres`, which is preloaded outside the rig contract (`player_model.gd:1052`). No per-character branch was found. The in-game result is **UNVERIFIED**.

### D. Add a character

**man5.** `art/characters/man5_hats.blend` → `tools/export_characters.cmd` (globs `*_hats.blend`, stops on failure) → `assets/characters/man5.glb` → core `body` entry with `rig`, `scale`, `yaw`, `capsule_height` and `clavicle` → `CharacterRig.valid_body` → `PlayerModel`/capsule (`route_journey.gd:346`).

A compatible new character needs a source, an export and a manifest entry, with no code change. The test-companion override to `man5` (`route_journey.gd:306`) is debug-only. `CosmeticDB` presets name bodies, which is content in code, but only used for defaults. A mod body that fails the rig contract is now rejected at registration. The new body's import and in-game animation are **UNVERIFIED**.

### E. Add a biome or map module

**Scree slot.** `export_jungle_shortcut.py:329–334` writes `CourseModules/Scree/Layout0..n` with rock markers. `RouteJourney.setup` picks one layout per slot with a run-seeded RNG and dresses it (`route_journey.gd:144–149`).

Adding a slot or variant is authoring-only, because the setup loop is generic. What is still missing:
- **Topology:** the overall topology is a fixed scene, and terrain streaming, currents, checkpoint positions and resource placement still call `RoutePlan` with its hard-coded `THEMES` and `bog`-style entries (`route_plan.gd:11–60`).
- **Constraints:** there are no sockets between modules, no compatibility constraints, and no connectivity, clearance or overlap check after the variant choice. The baseline's fallback-ignores-adjacency path in `route_plan.gd` still exists, but the authored level no longer depends on it for layout.
- **Level selection:** it is not data-driven. One `course_scene` serves every `next_level` value.

Same-seed agreement across peers is plausible, because the seed is distributed and the RNG is local and deterministic. It was not run, so it is **UNVERIFIED**.

### F. Install and remove a mod or content pack

`_discover(MOD_ROOT)` → `rebuild()`:
- Reserved IDs and the shipped `core` cannot be replaced (`catalog.gd:83–87`).
- Schema and API checks, then dependency waiting, exact-version checks and cycle rejection (`97–125`).
- Atomic `_install` with namespaced IDs, `base` inheritance limited to `OVERRIDES`, and embedded-only GLB models (FBX is refused for `user://`, `catalog.gd:203–204`).
- The fingerprint covers accepted versions and the resolved definitions, including model and motion digests. `Net` checks it at join.

Built-ins take the same path. Removal clears all definitions on rebuild, and saves keep unavailable gear.

Gaps:
- **Behaviour by ID:** a derived melee or firearm item (for example `mypack:machete` with `base: knife`) registers, but `RouteWeapons.mode_for` keys on the item ID, so it has no swing or aim mode or damage (Finding 9).
- **Exported builds:** `FileAccess.get_sha256(res://…glb)` depends on shipped source files being present, a limit the docs acknowledge.

Disk install and removal, and fingerprint parity across machines, are **UNVERIFIED**.

## Findings

### 1. MEDIUM (was HIGH): Remaining built-in content bypasses the manifest path

**Principle:** Unified discovery, validation, registration and loading.

**Evidence:**
- The level is a direct `@export var course_scene` (`main.gd:10,176–189`) with no pack entry.
- Partner motion is preloaded (`player_model.gd:1052`) and is outside the fingerprint.
- Tree heights and model lists are in `route_terrain.gd:8–11`.
- Procedural item templates are named by ID in `item_models.gd:107–177`.

Items, bodies, rigs, cosmetics, contracts and props are resolved.

**Impact:** Levels and rescue motion cannot be added, replaced or compatibility-checked through packs.

**Verification:** Search for direct `preload("res://assets` and `@export` content references outside `catalog.gd`.

**Direction:** Add a `level` kind (scene plus metadata) and a motion-library reference on the `rig` entry, reusing the existing validation path.

### 2. RESOLVED: Optional item removal discarded loadout quantities

Current evidence: `team_rules.gd:36–55` moves unregistered selections to `unavailable_loadout` and restores them on reinstall. `docs/architecture/content.md` documents this.

### 3. RESOLVED: Route settlement advanced after a failed save

Current evidence: `game.gd:62–81` returns the commit error without installing state. `main.gd:196–220` keeps `_pending_report`, notifies every peer, allows a retry, and starts navigation only on `OK`. Late joiners receive the error (`main.gd:168–169`).

### 4. HIGH (persists, narrowed): Route topology and level selection are still code-owned

**Principle:** Seeded assembly from Blender-authored geometry, sockets and constraints, with validation and fallback.

**Evidence:**
- Authored markers and variant slots now exist (`route_journey.gd:126–176`, `export_jungle_shortcut.py:329–334`).
- `RoutePlan.THEMES`, `LENGTH` and `SEGMENT` still drive terrain streaming, currents, checkpoints and resource placement (`route_plan.gd:3–60`, `route_rescue.gd:192,301`, `route_resources.gd:210–225,387–406`).
- There are no inter-module sockets or acceptance checks.
- A single scene serves every level.

**Impact:** A second level or biome needs code changes in `RoutePlan` and `Main`. Variant choices are not checked for traversability.

**Verification:** Trace `plan.` calls from `route_journey.gd`, `route_rescue.gd` and `route_resources.gd`.

**Direction:** Move the remaining `RoutePlan` inputs (water and current regions, checkpoint and rest positions) to markers in the level. Register levels in the manifest. Add a post-selection clearance and reachability check that reports which slot and variant failed.

### 5. MEDIUM (persists, narrowed): Model derivatives keep template collision; the vehicle layout is in code

**Principle:** Authored transforms, grips and interaction points belong in data or assets.

**Evidence:**
- For an item with `base` and its own `model`, `item_models.gd:74–87` builds the template, swaps the visuals and returns the template size, which `route_resources.gd:162–165` uses for collision.
- `route_vehicle.gd:5–50` holds the parts, seats and bed.

The phone path is resolved with `fit` and authored sockets.

**Verification:** Read `ItemModels.build` for `template != type` together with `catalog.gd:177–178`.

**Direction:** When a derivative supplies a model, measure its bounds and read its grip sockets as the `fit` path already does. Export jeep seats and part mounts as GLB empties.

### 6. MEDIUM (was HIGH): The rig role set is fixed and partner motion is outside the rig contract

**Principle:** Characters and clips integrate through authoring data and validation.

**Evidence:** Body and rig validation is now in place (`character_rig.gd:11–73`, `catalog.gd:264–274`). `ROLES` is a code constant, and rescue motion comes from a preloaded `partner_motion.tres` (`player_model.gd:1052`).

**Impact:** New motion roles and partner animations need code changes and are not version-checked.

**Direction:** Let a rig entry reference its partner library. Keep `ROLES` as the engine-supported set, but document it as a public contract.

### 7. LOW (was MEDIUM, improved): Setup ignores import failure and downloads unverified binaries

**Principle:** Reproducible exports, diagnostics and regression checks.

**Evidence:** `export_characters.cmd` now exits on each failure. `setup.ps1:19–21` discards `$p.ExitCode` and checks only the class cache. The Godot zip is downloaded without a hash check (`setup.ps1:9–15`). `phone.blend`, `export_phone.py` and four character-finishing scripts are untracked, so the phone asset's provenance is not yet reproducible from Git.

**Direction:** Check the import exit code and a pinned SHA-512 for the Godot archive. Commit the phone source and its exporter together with the GLB.

### 8. MEDIUM (persists): Reconnect and contention are undefined

**Principle:** Define authority, stable identity, late join, reconnect and simultaneous interactions.

**Evidence:** Membership is still keyed by connection ID, with no resume identity (`net.gd`). Late joiners now receive the journey and any settlement error (`main.gd:162–172`). Contention for one item was not tested. The status is **UNVERIFIED** beyond static reading.

### 9. HIGH (new; extended by uncommitted changes): Weapon and tool behaviour is keyed by item ID, not capability

**Principle:** Generic runtime and capability contracts. Adding a pack must require no core changes.

**Evidence:**
- `RouteWeapons.MELEE` and `FIREARMS` hold damage, hands, grip, rounds, reload, sound and zoom per ID (`route_weapons.gd:8–21`).
- `mode_for()` and every damage and fire path look up `item.get_meta("kind")`, which is the item ID (`route_resources.gd:144`, `route_journey.gd:535,609,627,636,662,705,714`).
- `ExpeditionGrip.axial_tool` lists `shovel`, `axe` and `paddle` (`expedition_grip.gd:25`). `BUILDING` lists IDs (`route_weapons.gd:23`).
- The manifest declares `use: "melee"` and `use: "firearm"`, but they do not drive these paths.
- The working tree adds `axe` and `shovel` to the manifest and also to `MELEE`.

**Impact:**
- Every new weapon needs a core code edit.
- A mod derivative of a weapon registers but is inert in the hand.
- Balance numbers sit outside the fingerprint, so mismatched builds with the same protocol and content could disagree on damage.

**Verification:** Register `{"kind":"item","id":"machete","base":"knife"}` in a test pack and confirm that `RouteWeapons.mode_for("pack:machete")` returns `NONE`. This was done by static trace only.

**Direction:** Move the weapon and tool parameters into item `values` (validated per `use`), and dispatch on `use` plus those values. Keep the swing and aim maths in `RouteWeapons`.

### 10. MEDIUM (new regression, uncommitted): Headless walkers log an error every frame

**Principle:** Diagnostics and regression controls.

**Evidence:** `route_journey.gd:3389` calls `body.get_meta("visual", null)`. `git blame` shows the line as not yet committed. In headless mode, `_spawn_walker` sets no `visual` meta (`route_journey.gd:352–354`). Godot treats a `null` default as "no default" and logs an error. The team-session host logged 91 copies and the client logged 4 of `The object does not have any 'meta' values with the key 'visual'`. Both processes still exited 0.

**Impact:** Dedicated or headless sessions flood the logs and hide real errors. The foundational tests do not fail on script errors.

**Direction:** Guard with `has_meta("visual")`. Consider having the shared-state scenario treat engine errors as failures (this would be a test change and needs explicit approval).

### 11. LOW (new): Repository convention drift

**Principle:** Use explicit types in GDScript and include generated `.uid` files with scripts.

**Evidence:** There are 2338 inferred `:=` declarations in `src` (31 added in the current diff). `content_model.gd` uses them throughout. The tracked `src/data/task_db.gd.uid` has no `task_db.gd`.

**Direction:** Delete the orphan UID. Apply explicit types when touching files.

## Regression comparison

- **Resolved:**
  - Finding 2: optional removal and loadout.
  - Finding 3: settlement after a failed save.
- **Improved but persisting:**
  - Finding 1: built-ins bypass manifests (HIGH → MEDIUM). Items, bodies, rigs and props are unified.
  - Finding 4: route content (still HIGH, now authored and seeded variants).
  - Finding 5: template collision (phone resolved, derivatives and vehicle remain).
  - Finding 6: rig contract (HIGH → MEDIUM).
  - Finding 7: export checks (MEDIUM → LOW).
- **Unchanged:** Finding 8, reconnect and contention.
- **New:**
  - Finding 9 (HIGH): weapon behaviour keyed by ID. It existed at `e05755d` in some form, but it was not reported in the baseline and grew with the `axe` and `shovel` additions.
  - Finding 10 (MEDIUM): headless error spam, an uncommitted regression.
  - Finding 11 (LOW): convention drift.
- **Matrix:** six rows IMPROVED and five UNCHANGED. None REGRESSED at principle level. Finding 10 is a regression in diagnostics within an unchanged row.

## Prioritized remediation plan

1. **Necessary, before committing the current diff:** fix the headless `get_meta("visual", null)` error (Finding 10).
2. **Necessary:** move weapon and tool parameters into manifest values and dispatch on `use` (Finding 9). This unblocks modded weapons and puts balance numbers into the fingerprint.
3. **Necessary:** register levels as pack content, and move the remaining `RoutePlan` inputs to authored markers in the level. Add a seeded post-selection clearance and reachability check with slot and variant diagnostics (Finding 4, part of Finding 1).
4. **Necessary:** decide the reconnect identity policy and how contention for one item is resolved (Finding 8).
5. **Recommended:** handle derivative model bounds and sockets the way the `fit` path does, and export jeep seats and mounts from Blender (Finding 5). Give the rig a partner-motion reference (Finding 6).
6. **Optional:** add a checksum and exit-code check to setup, commit the phone source and exporter, remove the orphan UID, and set performance budgets once representative runs exist (Findings 7 and 11).

## Checks executed

All runtime checks ran in a temporary copy at `C:\Users\MIISHA~1\AppData\Local\Temp\claude\s\121490305991\scratchpad\auditproj`. It contains the working tree's `project.godot`, `src`, `tests`, `content` and `assets`, without `assets/free`, and starts with no `.godot` cache. Each process had its own empty `APPDATA`.

| Check | Command and result |
| --- | --- |
| Engine version | `tools/godot/Godot_v4.7.2-stable_win64_console.exe --version` → `4.7.2.stable.official.ed1daf0bf`. |
| Clean import | `… --headless --path . --import` in the temp copy → exit 0, no error lines, and the class cache was present. |
| Content foundation | `… --headless --path <temp> res://tests/content_test.tscn` → exit 0, `Content catalog contract passed`. The only warnings were the expected `bad`, `needs_bad`, `cycle_a` and `cycle_b` rejections. |
| Shared-state foundation | Host: `… res://tests/team_session_test.tscn`. Client: the same with `-- --client`. Both exited 0 and printed `Team session contract passed`, and the host's `team_save.json` exists. The host logged 91 and the client logged 4 `get_meta('visual')` errors from `route_journey.gd:3389` (Finding 10). |
| Static and Git | `git log e05755d..HEAD`, `git diff --stat`, `git diff --check HEAD` (clean), `git blame -L 3389`, `git ls-files`, and scoped `grep` over `src`, excluding `archive/` and `.godot/`. |
| Asset metadata | GLB JSON chunks decoded with Python. `phone.glb` has 13 nodes including `GripLeft` and `GripRight`. `man1.glb` has 1 skin, 0 animations, and eye, brow and thumb bones. Manifest kind counts were taken via `json.load`. |

**Not run:**
- Blender exports, because they write into the checkout.
- `play.cmd`, and interactive or companion testing.
- Disk-based mod install and removal. There is no isolated harness for it, and writing one would mean adding a test.
- Same-seed peer comparison, reconnect, contention, settlement write-failure injection, and performance measurement.

## Limitations and unknowns

The audit covers the working tree, including uncommitted and untracked work. Findings 9 (in part) and 10 depend on that work. The following remain **UNVERIFIED**:
- Interactive visuals and Blender round-trips.
- Exported-build fingerprint behaviour.
- Disk mod loading.
- Route traversability across seeds.
- Multiplayer reconnect and contention.
- Performance.
- Asset licensing beyond the existing attribution files.
