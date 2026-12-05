# Runtime architecture

- Before changing a system, trace state ownership, lifecycle, public contracts, and dependency direction. Separate editor tooling, content definitions, and runtime instances. Prefer explicit interfaces and composition. Introduce abstractions to solve concrete coupling, duplication, or extension problems.
- Define authority, stable IDs, object lifetime, simultaneous interactions, late joins, reconnects, and content compatibility for shared state. Verify save migrations, protocol compatibility, and performance when their contracts are affected.
- Use schemas and import validators for data constraints. Measure performance in representative scenarios. When reviewing a foundational test, derive its expected behavior from the contract and use normal entry points.
- Decide whether a change belongs in code, data, or Blender. Make the smallest coherent change and update affected public contracts. Document tool or engine constraints with evidence and seek approval for any exception.

The host commits team state before publishing it. When expedition settlement fails, `Main` keeps the pending report and session open, tells the crew, and lets them retry the same report. After a successful commit the crew sees the earnings screen (`payout_screen.gd`); the host's `Main.return_to_camp` starts the navigation cutscene and the camp transition. A failed campaign skips it. The host announces each incident to every peer; a peer recording video reports it if its camera saw it, and the host credits each incident once, only to a player holding a camera. Video segments of one level run share a run ID and play back as one video stitched in recording order. New campaigns start with no money. Campaigns live in slots under `user://saves/`: the host picks one in the menu, or creates a new one, before hosting, and every commit writes to the selected slot. The single save of earlier versions becomes `campaign_1.json`. The debug slot (`debug.json`) is topped up to large money and subscriber counts and owns every shop weapon after each load and commit. Every session opens on the gathering screen (`party_screen.gd`), where the crew checks voice, wardrobe and settings. Late joiners are sent there while the host is still gathering. Only the host's `Main.begin_campaign` leaves it: a new campaign starts with the navigator scene and level 1, and a saved campaign past level 1 resumes in camp. The camp is otherwise reached only after a finished route. Completing a level advances the stored next level. If all registered explorers are dead or lost, the host atomically replaces the team save with the initial state and restarts at level 1. Existing saves without a level counter start at level 1 with their prior inventory and budget.

## Carried and thrown props

The host owns prop placement, impact damage and ragdoll launches. A carried prop can slide against the world while its holder keeps walking. The hold animation takes its contact points from the resulting prop pose. The local client predicts placement with the same collision solver.

Thrown props and rotating loads sweep for impacts on walking explorers and bodies on physics layer 8. A future enemy can join that layer and implement `receive_prop_impact(damage: float, impulse: Vector3, attacker_peer: int) -> void` on its collision body. The host calls it once per registered impact after checking the path for world obstructions.

## Architecture audit

Follow the on-demand [audit procedure](../../AUDIT.md).
