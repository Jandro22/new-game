# Bot core proposal

## Measured baseline

Current GDScript skirmish on Godot 4.8, Vulkan Forward+, at 1152×648 with seed 7. Counts include the player. Measurements cover six seconds after warm-up.

| Soldiers | Bot script mean (ms/tick) | Physics mean of window peaks (ms/tick) | Render CPU mean (ms/frame) | Render GPU mean (ms/frame) | Frames drawn |
|---:|---:|---:|---:|---:|---:|
| 32 | 0.39 | 3.03 | 0.61 | 0.26 | 360 |
| 64 | 0.98 | 6.70 | 0.93 | 0.27 | 360 |
| 128 | 2.40 | 13.74 | 1.52 | 0.30 | 362 |
| 256 | 10.11 | 39.97 | 2.34 | 0.36 | 20 |

Godot's physics monitor reports the longest tick in roughly one-second windows and includes bot script time. Render results cover frames drawn, so the 256-soldier draw timings describe only 20 frames. [Godot 4.8 physics monitor source](https://github.com/godotengine/godot/blob/4.8-stable/main/main.cpp)

From 128 to 256 soldiers, bot script time grew from 2.40 to 10.11 ms and the physics peaks exceeded the 16.67 ms tick budget. Prioritize replacing full-roster scans and bounding world queries. Use instanced drawing and on-demand body physics to keep scene and physics costs bounded as the roster grows. Freeze new gameplay features until the three detail levels work.

## Detail levels and budgets

The first performance gate is **512 simulated soldiers plus the player** at 60 physics ticks per second on the baseline machine. Counts are the workload for the mixed-detail benchmark. Combat and player proximity take precedence when assigning detail in play. Also measure a clustered fight to expose the cost when more soldiers require full detail.

| Detail | Soldiers | Bot budget (ms/tick) | Update policy |
|---|---:|---:|---|
| Full | 64 | 2.0 | Movement, combat and pose every tick. Run perception on its scheduled ticks. |
| Reduced | 160 | 1.3 | Movement, active combat and timers every tick. Stagger routine perception and replanning across six ticks. |
| Distant | 288 | 0.5 | Move squads along their routes at 6 Hz. Derive individual positions from formation slots. Promote before local combat or arrival in the active area. |
| Shared work | | 0.7 | Build indices, synchronize worker results and marshal batches. |
| **Total** | **512** | **4.5** | **Bot gate below 5 ms.** |

These are proposed budgets. Use **p95 bot elapsed time below 5 ms per tick**, including synchronization and the wait for world-query replies when a bot phase depends on them. Target **8 ms p95 for the complete physics tick**, including bot time, with Godot world queries budgeted at **1.5 ms** inside that total. Target **2 ms p95 render CPU** and **3 ms p95 render GPU** per drawn frame. Measure frame cadence as well. Report the original metrics for baseline comparison and collect per-tick samples for p95. Measure the mixed fight and clustered stress case separately.

## State and tick ownership

Store soldier fields in dense arrays indexed by slot. A stable soldier ID maps to the slot and survives detail changes and compaction. Assign a fresh ID to each reinforcement. Keep hot movement, pose, team, health, target, and timer fields together in parallel arrays. Keep paths, cover claims, squad orders and contacts, projectiles, and weapon definitions in separate stores. Give each soldier its own seeded random stream, initialized from the battle seed and soldier ID. Squad-level random decisions use their own squad stream.

Every soldier reads the same immutable previous-tick state. Write proposed changes to separate next-state slots or worker-local event buffers. Merge effects at defined barriers in a stable order, using tick, time of impact where applicable, source ID and sequence. Resolve conflicting cover claims and damage there. Publish next state only after the merge. Fix the tick step, query priorities and merge order so replay results depend on the seed, inputs and world replies rather than worker scheduling.

| Execution | Work |
|---|---|
| Core workers | Build spatial index partitions. Run per-soldier neighbour, perception candidate, nerve, decision and movement work. Run squad route updates per squad and integrate projectile candidates in parallel. Perform native soldier hit tests. |
| Core coordinator at barriers | Merge indices and event buffers, enforce request priorities and budgets, resolve conflicting writes and publish the next snapshot. |
| Godot main thread | Capture player and world inputs, service bounded world collision and navigation batches, and return typed results. Apply published transforms, update instance buffers, and manage scene objects, physics parts, ragdolls, audio and UI. |

Use a small number of batched calls per physics tick between GDScript and the battle-scoped extension. Submit commands and samples, service world requests, and consume pose snapshots and events. Keep engine objects and handles in the adapter. Worker code reads plain simulation data.

## Hit shapes and world queries

The core owns pose-derived soldier hit shapes. Start with a head sphere and torso and limb capsules keyed by soldier ID and hit region. Use a native XZ grid for broad-phase neighbour and projectile candidates, with exact distance, height and shape tests after lookup. Compute spacing, nearby allies, friendly obstructions and suppression with these native queries. For projectiles, combine native soldier intersections with Godot world intersections by first time of impact. Keep downed soldiers' native hit shapes while they can still take damage.

Ask Godot only about the world. Send batched obstacle and ground sweeps, terrain line-of-sight rays, and navigation path requests. Cap the total at **256 world casts plus 8 path requests per physics tick**, across all batches. Initially reserve **128 casts for projectile sweeps, 80 for movement and ground, and 48 for visibility**. Combat may borrow unused cast slots from the other groups within the total cap. Use stable priorities within each group and carry deferred requests to subsequent ticks. Record queue length, oldest request age and cap hits alongside timings.

Keep the last validated route or hold at the last validated position when movement requests wait. Refresh cached visibility for routine perception when its turn comes. If a projectile segment cannot be checked, retain its pending sweep and give it priority ahead of new shots; only publish movement and damage for a validated segment. Keep suppression and impact event ordering stable when resolving the backlog. Review sustained overflow against the behavior tolerances before accepting the budgets.

## Bodies and drawing

Use MultiMesh instances grouped by mesh, material and visual detail for standing, moving and downed soldiers. Feed transforms and pose parameters from the published snapshots and interpolate for drawing. Give nearby soldiers visible pose and aim detail, and use simpler poses at distance. Cull offscreen draw instances while continuing the appropriate simulation level. Use a pooled static pose for settled bodies.

The native hit shapes are available throughout combat. Allocate Godot physics parts only for nearby physical interactions that need them, such as a fresh fall, a ragdoll, or player and vehicle contact with a body. Keep those parts separate from projectile hit resolution. Start with **16 live ragdolls per fight**, each with **at most 8 active rigid parts**. Prioritize nearby visible falls. At the cap, settle an eligible ragdoll to an instanced body or use a static fall pose for the newcomer. Recycle parts on settling and track the peak count and physics cost.

## Squad movement and save/load

A distant squad owns its route, progress, facing and formation. Its soldiers keep their stable IDs, formation slots, health, nerve, ammo, timers and random-stream state. Resolve a soldier's pose from the squad transform and slot when needed. On promotion, seed individual positions and velocities from that formation and validate placement before close interaction. On demotion, carry individual state into the squad record and assign slots in stable order. Test both transitions for overlapping placement, skipped events and resource changes.

Save a versioned, tick-boundary snapshot with stable IDs and an explicit field schema. Serialize the battle seed and tick, roster and next ID, soldier and squad records, routes and formation progress, cover claims, live projectiles, random streams, and queued queries or events that affect later ticks. Include map and gameplay-data identifiers for load validation. Rebuild derived indices, hit shapes, instance buffers and transient physics parts from saved state. Verify save/load mid-route and mid-combat by comparing subsequent state and event hashes with an uninterrupted run given the same inputs and world replies.

## Behaviour validation

Use the existing nerve, squad orders, ballistics and skirmish tests as acceptance cases for their gameplay rules. Evaluate full-detail and mixed-detail fights against the GDScript baseline on paired seeds and representative maps. Start with **30 paired seeds per scenario**, with the same initial forces, loadouts, terrain and exposure. Run scaled performance scenarios independently. There is no tick-for-tick matchup requirement between implementations.

| Measure | Proposed acceptance tolerance |
|---|---|
| Casualty rate | Within **5 percentage points per side** at a fixed scenario time, using the starting roster as denominator |
| Time to pin and time to break | Median within **15% or 0.25 s**, whichever is larger, in controlled exposure and morale scenarios. Compare trigger rates as well, with a **5 percentage point** tolerance by the scenario cutoff. |
| Hit rate | Within **3 percentage points** for shots that hit enemy soldiers, with the same weapon and range bands |

Report per-scenario estimates and paired 95% confidence intervals. Increase the seed count when the interval straddles the tolerance. Include a deterministic replay check across worker counts with recorded world replies. Include handoffs during a reload, retreat and incoming projectile, plus a sustained query-cap workload. These targets and the architecture are for review before implementation.
