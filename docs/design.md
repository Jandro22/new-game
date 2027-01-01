# Design

Working title: New Game. Decisions from the design interview on 2026-12-31.

## Pitch
A singleplayer RTS/FPS: a huge war with the feel of an MMOFPS such as PlanetSide 2, where bots play the other players and you can fill any position from rifleman to high commander.

## Pillars
1. **Quality above all.** When scope and polish conflict, cut scope.
2. **Physics first.** Ballistics and armor, destruction, vehicle handling, body and movement.
3. **You ride in like everyone else.** You deploy from your faction's landing zone and make the real trip by land, sea or air, as a grunt or any other seat. Nobody teleports, ever.
4. **Bots that carry the war.** They feel like players, and enemy commanders plan real strategy.
5. **Any seat.** Soldier, vehicle crew, leader or commander, earned through rank.

## Decided
| Area | Choice |
|---|---|
| Role | Any position, including any vehicle and a top-down command view |
| Progression | Roles and vehicles unlock through rank over the campaign |
| War | Persistent, structured as a campaign of operations |
| Scale | Thousands of fighters across the front |
| Setting | Near-future ballistic weapons with sci-fi factions |
| Factions | Three, asymmetric |
| Combat | Between tactical and arena: punchy, forgiving enough to push, with good mobility |
| Forces (full game) | Ground vehicles, aircraft, artillery and drones, base building and logistics |
| Visuals | Grounded semi-realism, tasteful and achievable |
| First playable | Infantry firefight: movement, ballistics and a squad of good bots over one small base |
| Sightlines | 60 m is normal; a base may keep up to 3 lanes of up to 90 m; spawns are never exposed |
| Capture | Objectives fall in order, outer before inner |
| Attacks | Any base can be attacked at any time; supply decides what can be sustained |
| Supply | Real convoys on roads carrying ammunition, fuel, troops and building materials, using established equations |
| Soldiers | Each has a compact record that follows them from training to the continent, a depot and combat |
| Transport | A physical, grounded troop truck comes first, with a placeholder model until Blender |
| Base types | Rail depot and industry, urban block, hill fort or outpost, airfield or open plant |
| First continent | 24 bases spread over all 512 km, and a landing zone for each of three factions |
| Travel | No fast travel. Every trip is made in a vehicle, at its real speed, from the landing zone |

## Continent
Grown from a seed, in order. `tools/grow_continent.gd -- <seed>` saves a map to `.screenshots/`.

1. **Land** (`terrain.gd`): 512 km across, points 2 km apart. Uplift, river erosion and soil creep, with rain from
   a west wind. `height()` adds finer detail where it is asked for.
2. **Hubs** (`hub.gd`): ports, river towns, passes, mines and farm towns, chosen from flow, slope, rain and rock.
3. **Transport** (`transport.gd`): roads, rivers and sea lanes in one graph. Trade is routed largest first and each
   route makes its ground cheaper for the next, so trunk roads form. Modern settings: 7% grade, reuse 0.35.

4. **Bases and landings** (`theatre.gd`): three ports far apart for the factions, then bases spread as evenly as
   hubs allow. The hub decides the type: passes get forts, flat ground gets airfields.
5. **Journeys** (`journey.gd`): the quickest real trip by land, sea or air, in legs with boarding times.

Trips from the first landing zone on seed 5, one way, in hours and minutes:

| By | Shortest | Middle | Longest |
|---|---:|---:|---:|
| Land | 0:54 | 5:14 | 13:18 |
| Sea | 0:54 | 9:25 | 29:19 |
| Air | 0:30 | 2:12 | 4:52 |

Flights assume a faction may use every airfield. Once bases change hands, it can only use those it holds.

Not built yet: switchbacks and road shapes on fine tiles, stamping roads into the ground, sediment, convoys,
bases on the map, and streaming. Godot's positions lose precision far from the origin, so streamed ground needs
its own local origin.

## Technical direction (proposed)
- **Layered simulation.** Only the area around the player is fully simulated (physics, per-soldier AI). Farther out, squads are simplified. The rest of the front is a strategic simulation with no scene nodes. Fighters move between layers without visible popping.
- **War state in plain classes**, so the campaign runs and is tested without a scene.
- **Same orders for everyone.** The player and AI commanders issue orders through one interface, so command authority is only a matter of rank.
- **Own the ballistics.** Projectiles are simulated in code (drop, travel time, penetration, ricochet), not as rigid bodies.
- **One protection scale.** Armor and cover are measured in millimetres of steel, so any bullet can be checked against any surface.
- **Jolt physics** for bodies and ragdolls.

Base construction rules are in [base-design.md](base-design.md). The first real base is 32 v 32, attack and
defend, infantry only, with room for vehicles later.

## Risks
- Thousands of fighters plus destruction is the hardest combination here. Battle size near the player and destruction detail are the likely limits; measure both early.
- Three asymmetric factions multiply content. The first slice uses only what it needs to show two sides fighting.
- Semi-realism needs a lot of art. The pipeline has to be settled before producing assets in volume.

## First slice: done when
- Moving and shooting feel good, with momentum, drop and travel time.
- One squad of friendly bots and one of enemies use cover, suppress and flank.
- Bots differ in skill and personality and call out what they are doing.
- One small base can be attacked, captured and held.

## Open
- How hours of travel fit a play session, and where the dead come back without teleporting.
- Name, factions and their asymmetry.
- Art pipeline (Blender, sculpting, art direction).
- Mobility tools: sprint slide is in as a trial; jump jets and mantling are undecided.
- What death costs, and where you respawn.
- How rank is earned and lost, and whether a sandbox mode unlocks everything.
- How persistent the war is: what ends a campaign, what happens while you are away.
- How far destruction goes.
- Target hardware and frame rate.
