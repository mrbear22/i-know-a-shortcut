# Authoring and generation

- Blender and compatible authoring tools own meshes, pivots, transforms, hierarchy, collision shapes, rigs, clips, markers, sockets, and spatial constraints. Keep the editable source, stable asset identity, and reproducible export settings. The game consumes exported assets and data.
- Define and validate units, scale, axes, origins, names, skeletons, sockets, and metadata. Reuse authoring templates where they simplify editing and import.
- Integrate characters through a rig contract. Author clip assignments, bone mappings, IK targets and constraints, and calibration as data. Compute IK and procedural posing at runtime. Compatible rigs and clips must work without character-specific branches.
- Author map modules, paths, sockets, clearance, biomes, transitions, weights, placement rules, spawn zones, and dressing. The runtime builds topology, selects and places modules by seed, and checks connectivity, reachability, clearance, and overlaps. Keep visual dressing separate from topology.
- Verify reproducibility under the actual networking model. Provide diagnostics and a controlled fallback for unsatisfiable constraints. Support layout inspection and explain module selection or rejection. Define budgets for generation, streaming, and cleanup.
