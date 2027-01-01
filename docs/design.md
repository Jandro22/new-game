# Design

Working title: New Game. Decisions from the design interview on 2026-12-31.

## Pitch
A singleplayer RTS/FPS: a huge war with the feel of an MMOFPS such as PlanetSide 2, where bots play the other players and you can fill any position from rifleman to high commander.

## Pillars
1. **Quality above all.** When scope and polish conflict, cut scope.
2. **Physics first.** Ballistics and armor, destruction, vehicle handling, body and movement.
3. **Bots that carry the war.** They feel like players, and enemy commanders plan real strategy.
4. **Any seat.** Soldier, vehicle crew, leader or commander, earned through rank.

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
- Name, factions and their asymmetry.
- Art pipeline (Blender, sculpting, art direction).
- Mobility tools: sprint slide is in as a trial; jump jets and mantling are undecided.
- What death costs, and where you respawn.
- How rank is earned and lost, and whether a sandbox mode unlocks everything.
- How persistent the war is: what ends a campaign, what happens while you are away.
- How far destruction goes.
- Target hardware and frame rate.
