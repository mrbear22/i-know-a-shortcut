# Content and mods

- Definitions own IDs, parameters, tags, asset references, dependencies, and capability composition. Author geometry, transforms, grips, and interaction points in assets or data. Keep physics calculations and computed poses in runtime code.
- Give each pack a unique namespace, pack and schema versions, API compatibility, and explicit dependencies. Document public contracts and migrations. Define deterministic rules for load order, overrides, conflicts, and duplicate IDs.
- Validate packs before use. Handle missing optional content safely. Diagnostics should identify the pack, ID, or file and explain how to fix the issue.
- Implement new behavior as a reusable capability where possible. Isolate unique extensions in their owning pack. Choose formats after inspecting the toolchain.
- When auditing pack removal, trace registration, asset use, and references from existing saves. Core systems must continue to run when an optional pack is absent.
