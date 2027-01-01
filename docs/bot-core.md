# Bot core proposal

## Current status

The Windows x64 GDExtension and its DLL are checked in under `native/bot_core`. The campaign checks that it loaded at startup. The build script uses the installed Godot 4.8 API and pinned godot-cpp bindings.

Native boxes and spatial indices handle sight, battlefield geometry and soldier hit scans inside the site. Godot handles remaining world geometry outside the site and live dynamic objects. Soldiers use native hit volumes, two contact shapes when close to the player, instanced meshes, and at most 16 articulated ragdolls with seven active parts each. Weapon timing, damage, nerve, tactics that need mutable cover claims or orders, and ledger ownership still run on the main thread. Native workers calculate sight choices, stance commands and movement proposals from a shared snapshot.

Local soldiers run at full or reduced perception cadence. A nearby distant contact can advance in scene-free formations at 6 Hz, with poses, health, ammunition and random streams stored on the same ledger records. Away from the local area, War uses its strategic attrition step. The current implementation hands the local site between these modes. It still needs a single 512-soldier mixed-detail fight with the approved population split.

### Current measurements

Godot 4.8 Forward+ at 1152×648, seed 7, fixed 60 Hz. Each row uses 180 warm-up ticks and 360 sampled ticks. Bot time includes snapshot preparation. Render columns measure viewport rendering per frame. These p95 physics samples use a different statistic from the original monitor's mean of window peaks.

| Soldiers incl. player | Bot mean (ms) | Bot p95 (ms) | Physics mean (ms) | Physics p95 (ms) | Render CPU mean (ms) | Render GPU mean (ms) |
|---:|---:|---:|---:|---:|---:|---:|
| 32 | 0.92 | 1.11 | 2.18 | 2.52 | 0.36 | 0.26 |
| 64 | 1.41 | 1.70 | 3.34 | 3.79 | 0.34 | 0.26 |
| 128 | 2.19 | 2.56 | 4.74 | 5.48 | 0.33 | 0.27 |
| 256 | 4.40 | 5.15 | 9.05 | 10.64 | 0.34 | 0.28 |
| 512 | 8.40 | 9.52 | 16.55 | 19.26 | 0.34 | 0.32 |

The 256-soldier fight fits the 16.67 ms engine budget and exceeds the 5 ms bot target at p95. The 512-soldier row is a stress run with scene bodies, and deferred 351 path requests during its sample. It exceeds the physics budget at p95. The approved mixed-detail performance gate remains open.

Thirty paired rifle-only skirmishes compared the native site with the script adapter. The native-minus-script casualty rate changed by −4.29 percentage points for Blue and −1.67 for Red. Hit rate changed by −0.12 percentage points. Median first-pin time changed by +0.01 s and median first-break time by −0.71 s. Paired bootstrap intervals crossed the tolerance for Blue casualties (−8.10 to −0.95 percentage points) and break time (−2.47 to 0.00 s). This comparison exercises local combat. The Stage 4 fit for distant combat and the held-out calibration checks remain pending.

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

## First stage and build order

At 256 soldiers, mean physics tick time with the same scripted movement and poses was **7.48 ms with soldier parts in the physics space** and **5.52 ms with the parts detached**. Both conditions drew no frames and disabled combat so missing colliders did not change the workload. Each condition ran twice in counterbalanced order and contributed 360 measured ticks after warm-up. Godot's profiler timed individual ticks at fixed 60 Hz. Detaching the bodies saved 1.97 ms in this controlled test. The live fight baseline put bot script alone at 10.11 ms, so start with neighbour search and sight-candidate ordering.

1. Add the native spatial index and sight-candidate ordering to the playable fight. Keep the current bot decisions, bodies, and projectile pipeline during this stage.
2. Add native world and soldier hit geometry, then move sight and same-tick bullet resolution onto it. Remove standing physics parts once the replacement covers impacts and contact. Add instanced drawing and capped ragdolls.
3. Move remaining soldier state, decisions, movement and combat into parallel tick phases. Add reduced and distant simulation, squad combat and versioned save/load.

Use focused regressions and scale profiles after each change. Run the 30-seed tolerance comparisons at milestones that can change outcomes, including native hit/ballistics cutover, native decision cutover and mixed-detail combat.

### First-stage measurements

Same skirmish, seed, resolution, warm-up and sampling window as the baseline. Bot time includes building the snapshot and native grid.

| Soldiers | Bot mean (ms/tick) | Physics mean of window peaks (ms/tick) | Render CPU mean (ms/frame) | Render GPU mean (ms/frame) | Frames drawn |
|---:|---:|---:|---:|---:|---:|
| 32 | 0.41 | 2.96 | 0.60 | 0.27 | 360 |
| 64 | 0.75 | 7.16 | 0.80 | 0.27 | 361 |
| 128 | 1.22 | 13.81 | 1.55 | 0.30 | 347 |
| 256 | 2.50 | 36.27 | 2.38 | 0.34 | 22 |

At 256 soldiers, mean bot time fell by 75%, while the overall physics tick still exceeded its budget. The stage measures mean time for a 256-soldier full-detail fight. The 512-soldier mixed-detail p95 gate remains pending.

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
| Godot main thread | Capture player and dynamic world inputs, service bounded navigation and movement-validation batches, and return typed results. Apply published transforms, update instance buffers, and manage scene objects, physics parts, ragdolls, audio and UI. |

Use a small number of batched calls per physics tick between GDScript and the battle-scoped extension. Submit commands and samples, service world requests, and consume pose snapshots and events. Keep engine objects and handles in the adapter. Worker code reads plain simulation data.

## Hit shapes and world queries

The core owns pose-derived soldier hit shapes. Start with a head sphere and torso and limb capsules keyed by soldier ID and hit region. Use a native XZ grid for broad-phase neighbour and projectile candidates, with exact distance, height and shape tests after lookup. Compute spacing, nearby allies, friendly obstructions and suppression with these native queries. For projectiles, combine native soldier intersections with Godot world intersections by first time of impact. Keep downed soldiers' native hit shapes while they can still take damage.

Build a static collision snapshot from map ground heights and simple shapes for cover, walls, ramps and structures. Keep geometry IDs, shape transforms and material information for penetration, and index it for segment tests. Use the same core geometry for sight and projectile sweeps. Apply ordered geometry updates on tick boundaries when cover changes. Sample movable obstacles and the player hit geometry on the main thread into the tick snapshot.

Resolve every live bullet's sweeps and resulting impacts in the tick in which they occur, using the core geometry and soldier shapes. Bullets never enter a deferred queue or consume a Godot query slot. Preserve the existing penetration and ricochet rules, and validate worst-case projectile load against the tick budget.

Reserve at most **256 world movement-validation casts and 8 path requests per tick** for batched Godot queries. Use stable priorities and carry excess movement/navigation requests forward. Keep the last validated route or hold at the last validated position while waiting. Record queue length, oldest request age and cap hits alongside timings. Review sustained overflow against the behavior tolerances before accepting the budgets.

## Bodies and drawing

Use MultiMesh instances grouped by mesh, material and visual detail for standing, moving and downed soldiers. Feed transforms and pose parameters from the published snapshots and interpolate for drawing. Give nearby soldiers visible pose and aim detail, and use simpler poses at distance. Cull offscreen draw instances while continuing the appropriate simulation level. Use a pooled static pose for settled bodies.

The native hit shapes are available throughout combat. Allocate Godot physics parts only for nearby physical interactions that need them, such as a fresh fall, a ragdoll, or player and vehicle contact with a body. Keep those parts separate from projectile hit resolution. Start with **16 live ragdolls per fight**, each with **at most 8 active rigid parts**. Prioritize nearby visible falls. At the cap, settle an eligible ragdoll to an instanced body or use a static fall pose for the newcomer. Recycle parts on settling and track the peak count and physics cost.

## Squad movement and save/load

A distant squad owns its route, progress, facing and formation. Its soldiers keep their stable IDs, formation slots, health, nerve, ammo, timers and random-stream state. Resolve a soldier's pose from the squad transform and slot when needed. On promotion, seed individual positions and velocities from that formation and validate placement before close interaction. On demotion, carry individual state into the squad record and assign slots in stable order. Test both transitions for overlapping placement, skipped events and resource changes.

Resolve distant engagements at 6 Hz between enemy squads within effective weapon range and with sight through the core's terrain and cover. A squad may advance, hold, or withdraw under its current order and nerve. At each engagement update, use each eligible soldier's weapon cadence, ammo and random stream to sample fire against exposed opposing soldiers, with odds driven by range, cover and suppression. Debit ammo and apply pinning, wounds and deaths to those soldier IDs. Commit both sides' results from the same input snapshot before updating the squads' orders and movement. Calibrate aggregate fire against the same milestone tolerances. When either squad promotes into local combat, stop the distant engagement at the boundary and carry forward the same soldiers, wounds, deaths, ammunition, timers and next eligible fire times. Promotion itself creates zero casualties or replacements and grants zero ammunition or health. Verify that no update applies distant and local fire for the same soldier and interval.

Save a versioned, tick-boundary snapshot with stable IDs and an explicit field schema. Serialize the battle seed and tick, roster and next ID, soldier and squad records, routes and formation progress, cover claims, live projectiles, random streams, and queued queries or events that affect later ticks. Include map and gameplay-data identifiers for load validation. Rebuild derived indices, hit shapes, instance buffers and transient physics parts from saved state. Verify save/load mid-route and mid-combat by comparing subsequent state and event hashes with an uninterrupted run given the same inputs and world replies.

## Behaviour validation

Use the existing nerve, squad orders, ballistics and skirmish tests as acceptance cases for their gameplay rules. At the milestones above, evaluate full-detail and mixed-detail fights against the GDScript baseline on **30 paired seeds per scenario** with the same initial forces, loadouts, terrain and exposure. Run scaled performance scenarios independently. Compare outcomes within tolerances.

| Measure | Proposed acceptance tolerance |
|---|---|
| Casualty rate | Within **5 percentage points per side** at a fixed scenario time, using the starting roster as denominator |
| Time to pin and time to break | Median within **15% or 0.25 s**, whichever is larger, in controlled exposure and morale scenarios. Compare trigger rates as well, with a **5 percentage point** tolerance by the scenario cutoff. |
| Hit rate | Within **3 percentage points** for shots that hit enemy soldiers, with the same weapon and range bands |

Report per-scenario estimates and paired 95% confidence intervals. Increase the seed count when the interval straddles the tolerance. Include a deterministic replay check across worker counts with recorded world replies. Include handoffs during a reload, retreat and incoming projectile, plus a sustained query-cap workload.

## Realism pass

The requested realism work now runs in the persistent campaign while the bot-core performance and behavior gates remain open. Player wounds, dressings, carried grenades and stamina are saved with the world. The tactical layer uses existing soldier IDs for mortar and artillery crews, and draws their ammunition from battle supply.

The 6 Hz local distant encounter uses rifle hit odds sampled from real 3D skirmishes. To reproduce the capture, run Godot 4.8 with `--headless --path . --fixed-fps 60 -s res://tools/fit_distant_rifle.gd`. The tool runs the skirmish, depot, and open 80 m range layouts at up to 100 seconds with 12 slots per side, no active player, rifles only, and indirect fire and grenades disabled. It counts the first damaging enemy hit per round by intended aim range and reports aimed and suppressive fire separately. Seeds 27 through 29 per layout fit the aimed-fire odds with Jeffreys smoothing; seed 30 per layout is held out.

| Aim range | Fit hits / rounds | Smoothed chance | Holdout hits / rounds |
|---|---:|---:|---:|
| Under 18 m | 21 / 93 | 22.87% | 12 / 29 |
| 18 to under 34 m | 16 / 137 | 11.96% | 27 / 69 |
| 34 to under 55 m | 34 / 404 | 8.52% | 42 / 242 |
| 55 m and up | 25 / 637 | 4.00% | 9 / 213 |

The earlier table mixed suppressive shots and other weapon types with aimed rifle fire, and inactive-player targeting polluted the long-range counts. It has been superseded. The far-band samples predominantly come from an open range, so the cover mix and the inverse-square adjustment past 70 m remain approximations. Holdout rates differ substantially in the first three bands; these small scenario samples do not establish calibration accuracy. The hourly strategic attrition model, indirect-fire outcomes, per-side casualty rates and time to pin or break still need separate paired comparisons.

`Calibration` now uses these range-based rifle odds as input to its fast nerve and casualty proxy, and `Battle` uses the proxy's cached dug-in estimates for macro attrition. This connects the tiers but does not make the proxy a 3D calibration: its exposure, damage, morale and casualty rules are approximations. Paired 3D-versus-macro outcome validation remains open.

The three-way campaign tournament can be run with `godot --headless --path . -s res://tools/tournament.gd -- 3 14` (wars per mode, days). Each match runs the real continental logistics and attacks, with fog enabled in the latter two modes. The mutation mode applies scorched earth when Black loses an occupied base; other mutation types are not yet chosen by doctrine. A winner uniquely holds the most non-landing bases at the time limit. The reported utilization is the fraction of non-landing bases ever captured, starvation is the fraction of contested captures where the defender had essentially no supplies, and lead changes compare unique daily leaders after day five. These are observable proxies, not proof that a supply cutoff caused a capture or that an occupied base was operationally useful.

An isolated headless 512-soldier comparison on the development machine measured mean bot time of 14.10 ms before and 14.20 ms after the spatial changes (p95 21.57 ms and 20.28 ms respectively); mean physics time was 26.16 ms and 26.17 ms. This run did not establish a mean speedup. The grid reduces candidate scans in sparse scenes but dense formations can still produce quadratic work, and the workload needs profiling before claiming a performance gate has been met.
