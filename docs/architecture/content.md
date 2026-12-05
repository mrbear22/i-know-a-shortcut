# Content and mods

- Definitions own IDs, parameters, tags, asset references, dependencies, and capability composition. Author geometry, transforms, grips, and interaction points in assets or data. Keep physics calculations and computed poses in runtime code.
- Give each pack a unique namespace, pack and schema versions, API compatibility, and explicit dependencies. Document public contracts and migrations. Define deterministic rules for load order, overrides, conflicts, and duplicate IDs.
- Validate packs before use. Handle missing optional content safely. Diagnostics should identify the pack, ID, or file and explain how to fix the issue.
- Implement new behavior as a reusable capability where possible. Isolate unique extensions in their owning pack. Choose formats after inspecting the toolchain.
- When auditing pack removal, trace registration, asset use, and references from existing saves. Core systems must continue to run when an optional pack is absent.

## Catalog manifests

The catalog reads `manifest.json` from each pack directory under `res://content/packs/` and `user://mods/`. Both origins use the same dependency resolver and atomic registration. `core` owns the existing unqualified IDs used by saves and legacy mod templates. Other packs use `pack_id:entry_id` and cannot replace an existing ID. References to other namespaced packs require an exact version in `requires`. References within a pack must appear after their definitions.

Manifests declare `id`, `schema` (currently 1), `api` (currently 1, implied by legacy manifests), `version`, `requires` and `entries`. An entry declares `kind`, `id` and `values`. An optional `base` inherits a validated definition of the same kind and limits overrides to that kind's public fields. See the [shipped manifest](../../content/packs/core/manifest.json) for standalone definitions. Item, body and prop entries can declare `model`. External models are embedded GLBs beside the manifest. Bundled models can reference imported project GLBs and FBXs. The catalog fingerprint covers resolved definitions, local model digests and motion data. Exported builds need to retain the shipped manifests and model source files if they are to use the same source-byte digests as the editor.

Item behaviour is selected by `use`. Items with `use: "melee"` declare `damage`, `hands` (1 or 2), `grip` in metres from the handle end and optionally `shaft_x`, `axial` and `hit_sound`. Items with `use: "firearm"` declare `damage`, `pellets`, `spread`, `cooldown`, `range`, `zoom`, `sound`, `reload_sound`, `kick`, `rounds`, `reload` and optionally `pistol`, `scope` and `flare`. A derived item may override these numbers and its `model_*` fields. When it supplies its own model, its own layout, bounds and sockets are used.

Author the hand contact as a `GripLeft` or `GripRight` socket in the Blender model. The socket origin lies on the part the hand closes around. Its +X axis points toward the thumb and index finger, and its +Z points toward the back of the hand. An item with only `GripRight` is held in the right hand alone. The fingers and thumb close on the item's mesh shape through `GripField`. For a deliberate carried posture such as filming upright, an item may set `hold_position` (metres) and `hold_rotation` (degrees) to place the whole item relative to the player.

A `moment` entry pays the crew for an incident caught on video: `name`, `money`, `fans` and `limit`, the most times it pays per route. Its ID is the incident kind the expedition reports (`attack`, `shot`, `fall`, `jeep`, `death`); an incident without a matching entry earns nothing.

A melee item can set `swing_pitch` in degrees to adjust its neutral pitch while raised, and a two-handed one `swing_yaw` in degrees to rest its head across the body toward the left shoulder, with the main hand low at the right hip. Mouse gestures still control the direction of the swing. For an asymmetric blade, `cutting_edge` names the `left` or `right` side of the normalized weapon mesh so the edge can turn into the swing.

A two-handed melee item can set `support_grip` in metres from the handle end, farther along the handle than `grip`. The support hand can slide a short distance toward the primary hand.

A `channel` entry is a programme for the house TV: a `name` and a `video`, an Ogg Theora `.ogv` file beside the manifest (built-in packs may reference project files). The TV switches through the channels in ID order and then the crew's level-run recordings. The video's digest is part of the content fingerprint.

A `sound` entry lists one to sixteen recorded variants in `files` and an optional `loop` flag. Bundled packs reference imported project files. Mods place WAV, MP3 or OGG files beside the manifest. Gameplay plays a sound by its ID and falls back to the synthesised bank only for cues without a recording.

A `level` entry declares a `name`, a stage `number` and a `scene`. Levels are scenes and may ship only in built-in packs. A campaign stage uses the levels with that number, otherwise those of the last stage before it. Levels that share a stage form a pool: the run seed picks one, so every peer loads the same map. An optional `music` list names up to sixteen MP3 tracks; the level plays them one after another from a track the run seed picks, and without one the journey theme loops.

When an optional item is absent, its owned count and selected quantity remain in the team save. The active loadout omits it until its ID is registered again.

A `loose_prop` entry defines a scene-spawned rigid body with `size` in metres, `mass` in kilograms and a fallback `color`. Optional `model_id` selects a registered prop model. The player can freely position the body in their hands unless its item definition supplies a dedicated hold mode. A held body always takes the turn and hand point the player asks for. Where that pose would enter the world, another prop or a player, it slides through the hands along one of its own axes to the nearest clear pose. `grip_end` sets how far in metres from its ends the hands can hold it, and `grip_return` sets the speed in metres per second at which it slides back toward the picked point once there is room. Each marker under a course's `Supplies` selects the definition by ID and supplies the shape, dimensions, mass and physics material for that instance.

A vehicle item selects a `vehicle_rig` definition. The rig describes six seat transforms, their boarding order, the chassis and bed centres, and the pivot, collision dimensions, mass and break threshold for each detachable part. It can name the body and wheel models, the detachable hood mesh, the windshield and the cargo collision boxes. A cargo box uses either a position in chassis space or an offset from the bed centre. Older rigs inherit omitted visual and collision properties from the built-in jeep.

Registered test worlds declare the required course nodes. Validation checks the finish box, wet-ground bounds and footing, supply marker physics, equipment slots, and the types and metadata of authored placements. Supply markers and checkpoint equipment reference registered definitions. A malformed scene rejects its pack and reports the node path. The multiplayer fingerprint covers the packed scene and referenced geometry, including import settings. The crew house model is a registered prop.

A `prop` model may specify its fitted height and trunk radius in metres using `fit_height` and `trunk_radius`. For a long rigid body fitted from a model whose longest axis is vertical, `fit_vertical_degrees` sets the turn about the X axis. The default is 90 degrees.

The export plugin records source and import-setting digests inside the Windows pack. The packaged catalog uses these digests for built-in resources, so Godot's binary remaps preserve the same fingerprint as a source checkout. User mods are fingerprinted from their installed files.
