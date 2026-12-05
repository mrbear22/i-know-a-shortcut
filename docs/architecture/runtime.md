# Runtime architecture

This guide is binding. The module map below says where every piece of runtime behavior and state lives. Find the owner of a change in the map before writing code. If the map has no owner, add one to the map in the same change. Do not decide the structure ad hoc inside a task.

## Layers

Dependencies point down this list only. A lower layer never names a class, scene or file of a higher one; it reports upward through signals or callbacks it is given.

| Layer | Folder | Contains |
| --- | --- | --- |
| Composition root | `src/core/main.gd` | Scene switching between menu, house and expedition, session start and settlement. The only core script allowed to know the house and the route world. |
| Services | `src/core/`, `src/voice/` | `Net` (membership, RPC transport), `Game` (host-owned campaign state), `TeamRules` (campaign transactions), `JsonStore`, `Profile`, `Settings`, `Sfx`, `Voice`. No gameplay simulation. |
| Content | `src/content/`, `src/data/` | Catalog, pack loading, validation and definitions. Depends on nothing above it. |
| Entities | `src/entities/`, `src/world/` | Reusable per-object pieces: explorer model, item models, grip geometry, procedural meshes. Know content, never a world. |
| Simulation | `src/route/` | `CrewWorld`, its systems in `src/route/crew/`, and course systems (terrain, water, progress, vehicle body, ragdoll, rescue body, resources, snapshot playback). |
| Scenes | `src/lobby/`, `RouteJourney` | The house and the expedition: each extends `CrewWorld` and adds only what belongs to that place. |
| UI | `src/ui/`, `RouteHUD` | Panels and HUD. They read services and receive world state; they send requests through signals and never change simulation state directly. |

## Crew world

`CrewWorld` (`src/route/crew_world.gd`) is a coordinator. It owns the walker roster (`walkers`), who holds what (`held`), the latest input per peer, the physics clock and the RPC entry points, and it calls each system in a fixed order every physics tick and frame. It contains no gameplay rules of its own. It may only shrink: new state or logic goes into a system, never into `CrewWorld`.

Each system is a `RefCounted` in `src/route/crew/` created once per world. Its file header states its state, lifetime, authority and dependencies; keep the header true.

| System | Owns | Authority |
| --- | --- | --- |
| `crew_health.gd` | health, knockouts and stuns, shot deaths, drowning breath, warmth | host; snapshot |
| `crew_field_rescue.gd` | medkit revive attempts | host; snapshot |
| `crew_ally_assist.gd` | hand holds between teammates, ledge catches and hauls | host; snapshot |
| `crew_slaps.gd` | slap swings, palm path and reactions | host; snapshot |
| `crew_carry.gd` | picking up, holding, placing, dropping props, dragging bodies; the only writer of `held` for carrying | host; snapshot |
| `crew_held_turn.gd` | the local turn and reach of the item in hand | local, sent with input |
| `crew_prop_actions.gd` | lifts, throws, tosses, get-ups and every prop hit | host; snapshot |
| `crew_firearms.gd` | magazines, shot timing, shot traces and effects | host; client view corrected |
| `crew_inventory.gd` | three-slot pockets and active slot | host; snapshot |
| `crew_vehicle.gd` | seats, doors, driving, crashes, loose parts | host; snapshot |
| `crew_camps.gd` | campfire and checkpoint markers of the course | read by all; host heals |
| `crew_moments.gd` | incidents and credited filmed moments | host only |
| `crew_filming.gd` | local video and audio capture, zoom, selfie view | local only |
| `crew_net_sync.gd` | host snapshots, client application, interpolation, prediction and reconciliation | host sends; client applies |
| `crew_view.gd` | camera, per-frame poses of explorers and held items, HUD fill | local, per frame |

Course systems in `src/route/`: `RouteProgress` (finish volume, distance, visited camps), `CourseWater` (wet-ground markers, buoyancy, resistance), `SnapshotPlayback` (client timeline and per-object history), `RouteTerrain`, `RouteVehicle` (vehicle body), `RouteRagdoll` and `RouteRescue` (downed bodies), `RouteResources` (supply and equipment spawning), `ExpeditionMovement` (walker capsule step), `ExpeditionCamera` (recording).

## Explorer model

`PlayerModel` (`src/entities/player_model.gd`) is a facade with a stable public API. Its parts live in `src/entities/player/`: `model_rig` (skeleton, bone roles, measurements, pivots), `locomotion` (base pose and clips), `special_poses` (action poses layered on top), `hand_grip` (contacts and holds), `arm_ik`, `fingers`, `wardrobe` and `toy_body`. Dependencies: facade → special poses → (locomotion, hand grip); hand grip → (arm IK, fingers); every part → rig. All of it is local presentation; nothing here is replicated.

## Where a change goes

1. Authored shape, transform, socket or marker → the Blender source and its export.
2. A number, name, asset or relation of one piece of content → its definition in a pack manifest.
3. Behavior shared by every piece of content of a kind → the system that owns that behavior in the map above.
4. A new kind of behavior with its own state → a new system file with a header, a row in this map and a call from the coordinator. Not a branch inside an existing system that owns something else.
5. Something only the house or only the expedition has → `src/lobby/` or `RouteJourney`, never a scene check inside `CrewWorld` or a system.
6. Anything the player sees in a panel → `src/ui/`, fed by signals or by state the owner publishes.

## New shared state

Before adding state that more than one peer sees, decide and write in the owner's header: who is authoritative, its stable IDs, when it is created and dropped, what a late joiner and a reconnecting peer receive, what happens when two peers act on it at once, and how it travels (snapshot, event or campaign commit). Validate data constraints with schemas and import validators. Check save migration, protocol compatibility and performance when their contracts change.

## Forbidden

- Adding state or rules to a coordinator or facade (`CrewWorld`, `PlayerModel`, `Main`).
- One system writing another system's state. Call the owner's method instead.
- Dependencies upward through the layers or in a cycle between systems.
- Branches on an item ID, model name, level, character or ID prefix (such as `"ally/"` or `"jeep/"`) in runtime code. Dispatch on a capability the definition declares (such as `use`) in one place inside the owning system. Existing branches of this kind are recorded debt; do not add more and remove them when touching that code.
- Content numbers in runtime code: masses, reaches, offsets, timings or damage of a particular item, prop or character.
- Growing a script past 600 lines. A script already over that limit may not grow: split it along the map first, in its own step.

## Documenting a change

This guide records structure and contracts, not history. When a change alters a contract, edit the section of the system that owns it below; do not append a narrative paragraph. When ownership moves, update the map in the same change.

## System contracts

The host commits team state before publishing it. When expedition settlement fails, `Main` keeps the pending report and session open, tells the crew, and lets them retry the same report. After a successful commit the crew sees the earnings screen (`payout_screen.gd`); the host's `Main.return_to_camp` starts the navigation cutscene and the drive home to the crew's house, the lobby (`src/lobby/lobby.gd`). A failed campaign skips it. The host announces each incident to every peer; a peer recording video reports it if its camera saw it, and the host credits each incident once, only to a player holding a camera. Video segments of one level run share a run ID and play back as one video stitched in recording order. New campaigns start with no money. Campaigns live in slots under `user://saves/`: the host picks one in the menu, or creates a new one, before hosting, and every commit writes to the selected slot. The single save of earlier versions becomes `campaign_1.json`. The debug slot (`debug.json`) is topped up to large money and subscriber counts and owns every shop weapon after each load and commit. Every session opens on the gathering screen (`party_screen.gd`), where the crew checks voice, wardrobe and settings. Late joiners are sent there while the host is still gathering. Only the host's `Main.begin_campaign` takes the crew to the house. The wardrobe, shop laptop, task board and workshop open the team panels. The house runs the same route simulation against authored indoor geometry. It uses purchased gear as temporary physical props, spawns the drivable jeep when it is owned, and stocks separate medkits at authored locations. Health, death, damaged props and consumed supplies in the house never reach campaign settlement. A full crew wipe respawns the crew back at the studio entrance. The host starts the next route after all registered living walkers remain on the garage floor overlay together for three uninterrupted seconds. The first departure plays the navigator scene. The host also validates reach and limits the rate of shared toilet flush effects. The house TV is shared state owned by the host (`Main.tv_state`: programme, position and pause). Any peer asks the host to switch the programme or pause it, the host publishes the new state to everyone, sends it to late joiners with the house and restates it periodically; each peer continues playback from the received position. Completing a level advances the stored next level. If all registered explorers are dead or lost, the host atomically replaces the team save with the initial state and restarts at level 1. Existing saves without a level counter start at level 1 with their prior inventory and budget.

The garage HUD displays the host's count of crew members on the departure stripes, the current roster size and the remaining countdown seconds. The host sends changes and gives late joiners the current status with the studio. The stripes are a floor overlay and use the shared status to indicate when the crew is ready.

The studio's authored contract sheets show offers from the shared campaign state and mark the selected contract. The task panel opens from the board and submits contract choices through the same host-owned campaign state.

Campaign loading distinguishes an absent slot from an unreadable, corrupt or unsupported file. An absent slot can start a new campaign. A failed load blocks hosting and writes to that slot. Ordinary campaign changes also check the selected file before replacing it, so a file that became unreadable or corrupt during play is preserved.

The host samples random video frames from the recent expedition recordings available to the studio TV and places them in the authored photo frames around the house. The studio snapshot carries the selected images in frame order, including for late joiners. An expedition recording that finishes uploading after the crew returns refreshes the snapshot. Audio-only and studio recordings do not supply photos.

Each expedition has a host-assigned recording ID. A segment is identified by its author, the recording episode and its sequence within the episode. The host credits a segment once after storing it. Uploads use acknowledged 128 KiB parts with one part in flight per peer. A client reconnecting to the same host session can resume pending uploads. When the route ends, the host gives connected peers up to five seconds to finish sending that run before saving the result.

### Carried and thrown props

The host owns prop placement, impact damage and ragdoll launches. A carried prop can slide against the world while its holder keeps walking. The hold animation takes its contact points from the resulting prop pose. The local client predicts placement with the same collision solver.

Thrown props and rotating loads sweep for impacts on walking explorers and bodies on physics layer 8. A future enemy can join that layer and implement `receive_prop_impact(damage: float, impulse: Vector3, attacker_peer: int) -> void` on its collision body. The host calls it once per registered impact after checking the path for world obstructions.

The host applies a walker's weight and exchanges a normal impulse with a loose rigid body at the foot contact. The walker's mass comes from the body definition and includes the item in their hands or the teammate they have lifted. A ragdoll distributes that same body mass across the physical segments of its rig. The host sends the downed body's stable definition ID, so other peers reconstruct the same mass even if the player's selected appearance has changed. Jolt simulates the prop's contact with its supports. A rising prop can lift a walker through contact.

The host includes lift events in movement snapshots so the local client can apply the authoritative upward velocity alongside position reconciliation. When a peer disconnects, the host releases their held and stowed items and removes their avatar and transient actions. A returning peer joins as a fresh walker in the current world and receives the existing team state. When two peers request the same item, the host handles each request against the current held and stowed state.

### Network movement

Walkers step on the fixed physics tick. The local client predicts using the same movement step and capsule collision as the host. The host acknowledges each movement input with the position after the first tick that used it. The client compares it with the position saved when that input was sent and smooths small corrections through capsule collision. A jump is a sequenced input edge repeated briefly in movement packets. Only the first copy queues a jump on the host, and the host decides whether the walker can take off.

The client adapts its snapshot playback delay to changes in delivery intervals. Prop batches share the host's timeline without steering the playback clock. The camera's clearance test starts at the interpolated position of the walker or vehicle. Held and loose objects still use the transforms supplied by the physics simulation or the host.

Run `play.cmd --net-diagnostics` on a client to log maximum application input acknowledgment time, snapshot arrival gap and frame time every five seconds. Input acknowledgment time includes server simulation and snapshot cadence.

## Architecture audit

Follow the on-demand [audit procedure](../../AUDIT.md).
