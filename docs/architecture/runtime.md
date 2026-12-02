# Runtime architecture

- Before changing a system, trace state ownership, lifecycle, public contracts, and dependency direction. Separate editor tooling, content definitions, and runtime instances. Prefer explicit interfaces and composition. Introduce abstractions to solve concrete coupling, duplication, or extension problems.
- Define authority, stable IDs, object lifetime, simultaneous interactions, late joins, reconnects, and content compatibility for shared state. Verify save migrations, protocol compatibility, and performance when their contracts are affected.
- Use schemas and import validators for data constraints. Measure performance in representative scenarios. When reviewing a foundational test, derive its expected behavior from the contract and use normal entry points.
- Decide whether a change belongs in code, data, or Blender. Make the smallest coherent change and update affected public contracts. Document tool or engine constraints with evidence and seek approval for any exception.

## Architecture audit

Trace actual loading and execution against the target architecture. Inspect pack discovery and removal, Blender-to-runtime changes, integration of a character with a supported rig, and addition of a map module without generator changes. For each finding, give file references, verification results, impact, and priority. Identify unverified claims explicitly.
