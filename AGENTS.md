# I Know a Shortcut!

The game has a custom engine built on Godot. These rules define the target architecture. Verify the current implementation against code and assets.

- Keep runtime logic generic. Store content-specific properties in editable assets and structured definitions.
- Route built-in content and mods through one discovery, validation, registration, and loading path. Use stable IDs and capability contracts. Adding or removing a pack must require no core changes.
- Author geometry, rigs, animation, sockets, and map modules in Blender. Keep editable sources and reproducible exports. Assemble maps at runtime from authored modules and rules using a seed.
- Define state ownership, lifecycle, dependency direction, and multiplayer authority. Separate content definitions from runtime instances.
- Keep the two existing foundational tests for content and shared state. Run only the scenario relevant to a contract you are changing or explicitly auditing. Read its source only to diagnose a failure or audit that test. Add or change tests only at the user's explicit request.

Read only the guides relevant to the task. In chat, `audit` or `$architecture-audit` starts the read-only workflow in [AUDIT.md](AUDIT.md). Exclude `archive/` and `.godot/` from routine inspection.

Use [`$shortcut-development`](.agents/skills/shortcut-development/SKILL.md) before implementing a feature, fix or refactor in the game or its development tools.

| Task | Guide |
| --- | --- |
| Packs, mods, items, and interactions | [Content and mods](docs/architecture/content.md) |
| Blender, import, rigs, animation, and map generation | [Authoring and generation](docs/architecture/authoring.md) |
| System boundaries, multiplayer, saves, and audits | [Runtime architecture](docs/architecture/runtime.md) |

Use tabs and explicit types in GDScript. Include generated `.uid` files with scripts and shaders. See [Development](docs/development.md) for commands. Keep player-facing text in Ukrainian.
