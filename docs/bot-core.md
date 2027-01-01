# Bot core proposal

Support fights with 500+ soldiers through a C++ GDExtension. This is a proposal for review. Freeze new gameplay features until all three simulation detail levels work.

## State and neighbour search

Keep one authoritative simulation record per soldier across all detail levels. Assign stable integer soldier IDs in spawn order and map them to dense storage slots. Keep the ID valid through LOD changes and slot compaction, and issue a fresh ID for each reinforcement. Maintain an explicit, stable iteration order independent of physical storage.

| Storage | Contents |
|---|---|
| Soldier arrays, dense and indexed by slot | Position, facing, movement state, faction, squad ID, health and casualty state, posture, detail level and scheduled tick |
| Combat and decision arrays, also indexed by slot | Nerve, target ID and aim point, last contact, state timers, ammunition, reload and burst state, cover reservation and path cursor |
| Separate stores | Path waypoints, cover geometry and claims, squad membership and order/contact timers, live projectiles, and immutable weapon data |

Use a uniform XZ grid for radius and segment candidate queries. Insert fit soldiers by position and filter exact distances and vertical separation after lookup. Use it for crowding, nearby allies and suppression candidates. Update cell membership as soldiers move during the parity port so later soldiers see earlier movement as they do today. Use stable candidate order for reductions and ties. For vision, preserve current nearest-visible-target semantics, including chest/head probes and the player. Use ordered cell traversal with a valid distance bound, or retain a full scan until a bounded search can return the same answer. The collision and navigation queries still decide visibility, walkability and paths.

## Three detail levels

| Level | Decisions and movement | Representation |
|---|---|---|
| Full | Current bot update order and cadence on the 60 Hz physics clock, including current tactical think intervals | Pose snapshots drive full presentation and hit geometry where needed |
| Reduced | Keep the same state and rules. Schedule expensive perception and replanning less often. Advance active movement and combat timers on the physics clock while using cached goals and paths | Interpolated transforms and simpler presentation where compatible with collision |
| Distant | Schedule sparse squad-route and individual movement updates. Preserve soldier IDs, health, nerve, ammunition, orders and contacts for promotion | Keep compact simulation state and instantiate presentation when needed |

Choose detail from recorded player position and interaction state on tick boundaries. Use hysteresis to prevent repeated transitions. Promote soldiers involved in imminent visible or physical interaction before resolving it, including projectile sweeps and near-miss effects. Test that promotion preserves state, produces correct collision geometry, and neither drops nor duplicates events. Keep active projectile integration and hit rules at their existing cadence across all levels. Distances, update rates and promotion lead time are tuning decisions for review and measurement. Bring up the full level first so reduced and distant behavior can be compared against it.

## C++ and GDScript boundary

Expose a single battle-scoped GDExtension `RefCounted` as the bridge to the native simulation. GDScript supplies initial roster, seed, cover/objective/route data, and weapon definitions in batches. Each physics tick, it submits player pose and actions plus any ordered external commands or events. The bridge advances one fixed tick and returns compact transform/pose snapshots and events keyed by stable IDs. Fire, hit, down, death and order changes carry tick and sequence so their consumers can apply them exactly once.

The native simulation owns soldier state, neighbour search, decisions, movement, and, once ported, nerve, squad orders and projectile state. It holds plain values and IDs. GDScript owns scene lifetime, player input, camera, visuals, audio, HUD and campaign handoff. Scene nodes follow the simulation snapshot. During each migration step, the existing implementation or the native implementation is authoritative for that subsystem, with a single writer for each state field.

For the parity port, keep Godot navigation and collision as world services. A thin native adapter on the physics thread services synchronous path, floor, line-of-sight and projectile sweeps against the current world. It maps queried collider handles to stable soldier and part IDs and returns typed values to the core. Keep engine handles in that adapter. A headless replay adapter answers the same requests from fixture data. Preserve when queries see pose changes and when projectile effects enter soldier and squad updates. Batch calls where they are independent, and preserve intra-tick dependencies where a result immediately drives another query or decision. This keeps per-soldier callbacks out of GDScript while retaining ramps, ledges, cover, friendly obstructions and penetration behavior.

## Determinism and migration checks

Use integer ticks and a seeded random stream. Preserve the current random algorithm and draw order for the full-detail port, together with iteration order, event order and tie-breaking. Replaying the same seed, roster, inputs, detail transitions and world query results on the same build must produce the same tick-by-tick state and event hashes. Record or fixture engine query results for native replay tests. Run additional repeated headless game fixtures to check the live adapter. Treat cross-platform bitwise determinism as a separate requirement.

Capture reference traces from the current GDScript before replacing each subsystem. Keep the existing tests as acceptance cases and run the same scenarios against the native port. Compare event identity and timing exactly, with explicit tolerances for continuous positions and velocities.

- **Nerve** — Use `test_nerve.gd` and skirmish fixtures for near misses, saturation and recovery, casualty shock, pinning, breaking, retreat and rallying. Compare state changes and their ticks with a fixed random stream.
- **Squad orders** — Use `test_squad_orders.gd` for lane assignment, spacing, delayed team-only contacts, flanking and casualty shock. Compare memberships, goals and transition ticks by soldier ID.
- **Ballistics** — Use `test_ballistics.gd` for gravity, drag, zeroing and weapon cadence, plus skirmish fixtures for first hit, penetration and suppression, including friendly obstructions. Compare projectile trajectories, hit order, impact energy and casualty events.
- **Movement and detail transitions** — Keep the skirmish path, ramp and ledge tests. Add handoffs in both directions, including a reload, a retreat and an incoming projectile. Include an all-full run as the parity reference and repeat mixed-detail runs from the same inputs.

After parity, profile the original 32/64/128/256-soldier scene and a 500+ mixed-detail fight with the same measurement method. Report the detail population and rendered frame count alongside bot, physics and render timings. Use the 16.67 ms physics budget at 60 Hz as the provisional review target, and verify rendered frame pacing in the mixed-detail fight.
