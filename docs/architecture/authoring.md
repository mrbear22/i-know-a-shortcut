# Authoring and generation

- Blender and compatible authoring tools own meshes, pivots, transforms, hierarchy, collision shapes, rigs, clips, markers, sockets, and spatial constraints. Keep the editable source, stable asset identity, and reproducible export settings. The game consumes exported assets and data.
- Define and validate units, scale, axes, origins, names, skeletons, sockets, and metadata. Reuse authoring templates where they simplify editing and import.
- Integrate characters through a rig contract. Author clip assignments, bone mappings, IK targets and constraints, and calibration as data. Compute IK and procedural posing at runtime. Compatible rigs and clips must work without character-specific branches.
- Author map modules, paths, sockets, clearance, biomes, transitions, weights, placement rules, spawn zones, and dressing. The runtime builds topology, selects and places modules by seed, and checks connectivity, reachability, clearance, and overlaps. Keep visual dressing separate from topology.
- Verify reproducibility under the actual networking model. Provide diagnostics and a controlled fallback for unsatisfiable constraints. Support layout inspection and explain module selection or rejection. Define budgets for generation, streaming, and cleanup.

The current jungle, desert and winter scenes are prototype worlds for testing. Their seeded variant selection exercises local dressing and supplies. Procedural assembly of complete maps is future work.

The prototype `.blend` files are the editable terrain sources. Their Godot scenes host the current gameplay marker and supply definitions. Exporting the terrain or house reads its authored `.blend` and writes the GLB. The bootstrap recipes write reference prototypes to a new directory for inspection. See the [development commands](../development.md).

The [first level](../../src/route/jungle_shortcut.tscn) supplies the solid terrain, checkpoint positions, water bounds, and seeded loose-object arrangements. The host simulates loose objects and water forces. Water markers specify the surface height, breath limit, and mud depth. Floating objects declare their maximum displacement in kilograms. Stones with authored mud bearing settle into the mud. Checkpoint supply markers reference the medkit item definition. The host consumes a kit when the existing rescue sequence completes.

The [desert level](../../src/route/desert_shortcut.tscn) shares the first stage with the jungle; each run picks one of them. It reuses the same contract. Its quicksand basin is a wet-ground marker with a deep bowl under an opaque surface: walkers lose footing and sink until their breath runs out, stones settle at the mud depth, and planks float.

The [winter level](../../src/route/winter_shortcut.tscn) joins the same pool. Its drift of loose powder is another wet-ground marker over a deep hollow: walkers flounder and sink past their heads, stones settle into it, and planks lie on top. Snowfall is a particle emitter in the scene.

Levels carry no text signs. Each level has camps, written by the shared [camp module](../../tools/blender/route_camp.py): a campfire with tents at the start and beside each checkpoint. `Campfires` holds a marker per fire with `radius`, `heal_per_second`, `revive_distance` and `revive_health`. The host restores the health of walkers inside the radius, and interacting there (E) brings lost teammates back beside the fire. `Equipment` holds one node per camp whose Marker3D children are ground slots; an item lies along its slot's -Z axis. The first unit of each loadout item goes to the first camp and surplus units are spread over the later camps. The finish is marked by the `finish_arch` prop.

## Character rigs and clips

A `body` entry references a rig and a model, and supplies `scale`, `yaw` in degrees, `capsule_height` in metres and a `clavicle` flag. Optional `mass` is in kilograms (20–250, default 70). The host combines it with the mass carried in the explorer's hands when applying weight and exchanging impulses at foot contacts. The model must contain one skeleton, a skinned mesh and the core joints listed in [CharacterRig](../../src/content/character_rig.gd). A rig can supply `bones` to map logical joint names to Blender bone names. Existing wardrobe meshes keep their current naming convention.

A `rig` entry supplies a motion JSON and binds each supported animation role (`walk`, `idle`, `hit`, `slap`, `throw`) to a clip key, a logical bone mask and three root-offset weights. The catalog validates those bindings and sample counts before a body can use the rig. Export another clip and point the relevant role at its key to change the assignment. A rig can name a bundled `partner_motion` animation library for the partner throw and pull curves.
