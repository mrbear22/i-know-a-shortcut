# Authoring and generation

- Blender and compatible authoring tools own meshes, pivots, transforms, hierarchy, collision shapes, rigs, clips, markers, sockets, and spatial constraints. Keep the editable source, stable asset identity, and reproducible export settings. The game consumes exported assets and data.
- Define and validate units, scale, axes, origins, names, skeletons, sockets, and metadata. Reuse authoring templates where they simplify editing and import.
- Integrate characters through a rig contract. Author clip assignments, bone mappings, IK targets and constraints, and calibration as data. Compute IK and procedural posing at runtime. Compatible rigs and clips must work without character-specific branches.
- Author map modules, paths, sockets, clearance, biomes, transitions, weights, placement rules, spawn zones, and dressing. The runtime builds topology, selects and places modules by seed, and checks connectivity, reachability, clearance, and overlaps. Keep visual dressing separate from topology.
- Verify reproducibility under the actual networking model. Provide diagnostics and a controlled fallback for unsatisfiable constraints. Support layout inspection and explain module selection or rejection. Define budgets for generation, streaming, and cleanup.

## Character rigs and clips

A `body` entry references a rig and a model, and supplies `scale`, `yaw` in degrees, `capsule_height` in metres and a `clavicle` flag. The model must contain one skeleton, a skinned mesh and the core joints listed in [CharacterRig](../../src/content/character_rig.gd). A rig can supply `bones` to map logical joint names to Blender bone names. Existing wardrobe meshes keep their current naming convention.

A `rig` entry supplies a motion JSON and binds each supported animation role (`walk`, `idle`, `hit`, `slap`, `throw`) to a clip key, a logical bone mask and three root-offset weights. The catalog validates those bindings and sample counts before a body can use the rig. Export another clip and point the relevant role at its key to change the assignment.

The normal expedition loads the [jungle environment](../../src/route/test_range.tscn). The Blender exporter builds the terrain, outcrops, wood and water, and places the start, parked jeep and finish area. The opening expedition has a parked jeep. Subsequent expeditions take their vehicle from the loadout. Each peer chooses the same authored talus and loose-object placements from the expedition seed. Solid meshes export with collision. Dressing marked `solid` uses its mesh for collision. Dressing marked `trunk` uses the wood and branch surfaces. The host simulates loose objects and completes the expedition when every crew member still in the area is inside the finish volume. Distance in the report measures the farthest horizontal displacement from the start.
