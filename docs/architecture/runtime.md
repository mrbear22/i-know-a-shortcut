# Runtime architecture

- Before changing a system, trace state ownership, lifecycle, public contracts, and dependency direction. Separate editor tooling, content definitions, and runtime instances. Prefer explicit interfaces and composition. Introduce abstractions to solve concrete coupling, duplication, or extension problems.
- Define authority, stable IDs, object lifetime, simultaneous interactions, late joins, reconnects, and content compatibility for shared state. Verify save migrations, protocol compatibility, and performance when their contracts are affected.
- Use schemas and import validators for data constraints. Measure performance in representative scenarios. When reviewing a foundational test, derive its expected behavior from the contract and use normal entry points.
- Decide whether a change belongs in code, data, or Blender. Make the smallest coherent change and update affected public contracts. Document tool or engine constraints with evidence and seek approval for any exception.

The host commits team state before publishing it. When expedition settlement fails, `Main` keeps the pending report and session open, tells the crew, and lets them retry the same report. The navigation cutscene and camp transition follow a successful commit. A new campaign starts with the navigator scene and level 1. Completing a level advances the stored next level. If all registered explorers are dead or lost, the host atomically replaces the team save with the initial state and restarts at level 1. Existing saves without a level counter start at level 1 with their prior inventory and budget.

## Architecture audit

Follow the on-demand [audit procedure](../../AUDIT.md).
