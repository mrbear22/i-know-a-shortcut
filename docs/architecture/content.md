# Content and mods

- Definitions own IDs, parameters, tags, asset references, dependencies, and capability composition. Author geometry, transforms, grips, and interaction points in assets or data. Keep physics calculations and computed poses in runtime code.
- Give each pack a unique namespace, pack and schema versions, API compatibility, and explicit dependencies. Document public contracts and migrations. Define deterministic rules for load order, overrides, conflicts, and duplicate IDs.
- Validate packs before use. Handle missing optional content safely. Diagnostics should identify the pack, ID, or file and explain how to fix the issue.
- Implement new behavior as a reusable capability where possible. Isolate unique extensions in their owning pack. Choose formats after inspecting the toolchain.
- When auditing pack removal, trace registration, asset use, and references from existing saves. Core systems must continue to run when an optional pack is absent.

## Catalog manifests

The catalog reads `manifest.json` from each pack directory under `res://content/packs/` and `user://mods/`. Both origins use the same dependency resolver and atomic registration. `core` owns the existing unqualified IDs used by saves and legacy mod templates. Other packs use `pack_id:entry_id` and cannot replace an existing ID. References to other namespaced packs require an exact version in `requires`. References within a pack must appear after their definitions.

Manifests declare `id`, `schema` (currently 1), `api` (currently 1, implied by legacy manifests), `version`, `requires` and `entries`. An entry declares `kind`, `id` and `values`. An optional `base` inherits a validated definition of the same kind and limits overrides to that kind's public fields. See the [shipped manifest](../../content/packs/core/manifest.json) for standalone definitions. Item, body and prop entries can declare `model`. External models are embedded GLBs beside the manifest. Bundled models can reference imported project GLBs and FBXs. The catalog fingerprint covers resolved definitions, local model digests and motion data. Exported builds need to retain the shipped manifests and model source files if they are to use the same source-byte digests as the editor.

When an optional item is absent, its owned count and selected quantity remain in the team save. The active loadout omits it until its ID is registered again.
