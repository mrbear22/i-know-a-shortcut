# Content and mods

- Definitions own IDs, parameters, tags, asset references, dependencies, and capability composition. Author geometry, transforms, grips, and interaction points in assets or data. Keep physics calculations and computed poses in runtime code.
- Give each pack a unique namespace, pack and schema versions, API compatibility, and explicit dependencies. Document public contracts and migrations. Define deterministic rules for load order, overrides, conflicts, and duplicate IDs.
- Validate packs before use. Handle missing optional content safely. Diagnostics should identify the pack, ID, or file and explain how to fix the issue.
- Implement new behavior as a reusable capability where possible. Isolate unique extensions in their owning pack. Choose formats after inspecting the toolchain.
- When auditing pack removal, trace registration, asset use, and references from existing saves. Core systems must continue to run when an optional pack is absent.

## Catalog manifests

The catalog reads `manifest.json` from each pack directory under `res://content/packs/` and `user://mods/`. Both origins use the same dependency resolver and atomic registration. `core` owns the existing unqualified IDs used by saves and legacy mod templates. Other packs use `pack_id:entry_id` and cannot replace an existing ID. References to other namespaced packs require an exact version in `requires`. References within a pack must appear after their definitions.

Manifests declare `id`, `schema` (currently 1), `api` (currently 1, implied by legacy manifests), `version`, `requires` and `entries`. An entry declares `kind`, `id` and `values`. An optional `base` inherits a validated definition of the same kind and limits overrides to that kind's public fields. See the [shipped manifest](../../content/packs/core/manifest.json) for standalone definitions. Item, body and prop entries can declare `model`. External models are embedded GLBs beside the manifest. Bundled models can reference imported project GLBs and FBXs. The catalog fingerprint covers resolved definitions, local model digests and motion data. Exported builds need to retain the shipped manifests and model source files if they are to use the same source-byte digests as the editor.

Item behaviour is selected by `use`. Items with `use: "melee"` declare `damage`, `hands` (1 or 2), `grip` in metres from the handle end and optionally `shaft_x`, `axial` and `hit_sound`. Items with `use: "firearm"` declare `damage`, `pellets`, `spread`, `cooldown`, `range`, `zoom`, `sound`, `reload_sound`, `kick`, `rounds`, `reload` and optionally `pistol`, `scope` and `flare`. A derived item may override these numbers and its `model_*` fields. When it supplies its own model, its own layout, bounds and `GripLeft`/`GripRight` sockets are used. Any item may set `hold_position` (metres in the player's frame) and optionally `hold_rotation` (degrees) to replace the generic carried pose, as the phone does to film upright in one hand. An item that declares only `GripRight` is held in the right hand alone. A grip socket is a fist frame: its origin lies on the part the hand closes around, +X points along that part toward the thumb and index finger, and +Z points toward the back of the hand. The fingers and thumb then close on the item's real mesh shape (`GripField`), so no finger poses are authored.

A `moment` entry pays the crew for an incident caught on video: `name`, `money`, `fans` and `limit`, the most times it pays per route. Its ID is the incident kind the expedition reports (`attack`, `shot`, `fall`, `jeep`, `death`); an incident without a matching entry earns nothing.

A melee item can set `swing_pitch` in degrees to adjust its neutral pitch while raised, and a two-handed one `swing_yaw` in degrees to rest its head across the body toward the left shoulder, with the main hand low at the right hip. Mouse gestures still control the direction of the swing. For an asymmetric blade, `cutting_edge` names the `left` or `right` side of the normalized weapon mesh so the edge can turn into the swing.

A two-handed melee item can set `support_grip` in metres from the handle end, farther along the handle than `grip`. The support hand can slide a short distance toward the primary hand.

A `channel` entry is a programme for the house TV: a `name` and a `video`, an Ogg Theora `.ogv` file beside the manifest (built-in packs may reference project files). The TV switches through the channels in ID order and then the crew's level-run recordings. The video's digest is part of the content fingerprint.

A `sound` entry lists one to sixteen recorded variants in `files` and an optional `loop` flag. Bundled packs reference imported project files. Mods place WAV, MP3 or OGG files beside the manifest. Gameplay plays a sound by its ID and falls back to the synthesised bank only for cues without a recording.

A `level` entry declares a `name`, a stage `number` and a `scene`. Levels are scenes and may ship only in built-in packs. A campaign stage uses the levels with that number, otherwise those of the last stage before it. Levels that share a stage form a pool: the run seed picks one, so every peer loads the same map. An optional `music` list names up to sixteen MP3 tracks; the level plays them one after another from a track the run seed picks, and without one the journey theme loops.

When an optional item is absent, its owned count and selected quantity remain in the team save. The active loadout omits it until its ID is registered again.
