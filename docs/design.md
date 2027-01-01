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

### Persistent world

The campaign starts in one `CampaignWorld`. The player, truck, three landing zones and 24 bases share a coordinate system and the war clock. The five campaign site types share the depot’s perimeter and cover geometry, with objective names specific to each type. Their geometry streams in near the player. The opening ride starts at Blue’s landing zone with a squad assigned to the depot assault. Sleeping advances the entire ride on the war clock. The truck stages outside the west berm, where passengers dismount after it stops. West and east openings connect the depot to the surrounding terrain. `scenes/test_range.tscn` is a standalone developer scene.

The war assigns soldier IDs at enlistment, including the player’s current soldier. Garrisons and convoys hold references to those records. Nearby unengaged sites show members of their garrisons. Blue, Red and Black launch attacks from supplied bases based on routes, transport availability, doctrine and intelligence. Each operation commits troops and a vehicle for travel, combat and return. Ground, river and coastal routes are available to assaults, and aircraft continue to supply friendly airfields. Local combat uses the same rosters, health and ammunition as the strategic fight. Staged reserves walk in. Leaving returns the battle to aggregate combat. Captures take surviving defenders prisoner and change the supply network.

F2 opens the campaign map. It shows owners, convoys, operations and base supplies, and can plan a new truck route from near a site. After death, F3 deploys a new soldier from Blue’s landing zone. F5 saves and F9 loads the campaign. The save contains the event queue, operations, soldiers, convoy cargo and routes, player and truck. Scene presentation is rebuilt from that world state. The file is `world-v2.save`.

Road traffic visuals follow moving war vehicles. Road patrols are detached from supplied, connected garrisons during war reviews; their soldier records, wounds and ammunition are shared with the road encounter and saved with the war. Patrols stand down when their base or opposing front changes hands, or when the base is cut off or runs out of supplies. Hold B in a passenger seat to scan; nearby threats can prompt the rider to continue, take the wheel, or dismount. Sleep checks for these patrols and moving columns every 15 simulated seconds, and wakes for a lost or damaged assigned transport.

The implementation still has limits: the other road vehicles are visual representations and cannot yet be damaged as physical vehicles. The player's truck and its assigned strategic transport are not yet fully synchronized during an awake, manually driven journey. There is no passenger flight or air-diversion wake, nor a strategic road-jam or fuel-stop event; road closures use the existing route check. These are remaining work, not simulated events.

### Battle scale and simulation

Fights must support 500+ soldiers. The new bot core will be a C++ GDExtension that owns soldier state, neighbour search, decisions and movement without scene nodes. The same seed and inputs must produce the same result. Regression tests must preserve the current behaviour of nerve, squad orders and ballistics as they move into the core.

The simulation will have three detail levels. New gameplay features are frozen until all three levels work.

| Area | Choice |
|---|---|
| Role | Any position, including any vehicle and a top-down command view |
| Progression | Roles and vehicles unlock through rank over the campaign |
| War | Persistent, structured as a campaign of operations |
| Scale | Thousands of fighters across the front |
| Setting | Near-future ballistic weapons with sci-fi factions |
| Factions | Blue, Red and Black, asymmetric. Personalities still to be designed |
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
| Travel | No teleporting. Every trip is made in a vehicle from the landing zone. You can sleep on the way ("wake me when we get there", or after some hours), and the war runs on meanwhile |
| Size | The continent stays 512 km across |
| Red's peninsula | Kept: Red has no road out, so its fleet has more landing craft and planes and fewer trucks |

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

Those flights assume every airfield is open. In the war below, planes use only airfields their side holds.

Growing takes 15 s, so the game loads a saved continent from `assets/continent/`. Run the grow tool again after
changing terrain, hubs or transport.

## Supply
`supply_net.gd` holds every direct trip between nodes. `war.gd` runs the war on it by events: two weeks take
under a second.

- **Vehicles are finite and real.** Each is somewhere, or on its way. Some vehicles hit are recovered and repaired; destroyed ones are stripped for parts or replaced slowly from the landing zone (`war_fleet.gd`).
- **Bays.** Each base handles only so many vehicles at once; the rest queue.
- **Orders.** A base reorders when stock falls below demand x (lead time + 24 h). The cheapest vehicle worth filling
  that arrives in time goes; planes are for emergencies.
- **Fuel** is paid by the base that sends, for distance and for height climbed.
- **Capture.** Enemy forts close their pass. Planes divert to the nearest friendly airfield; the rest turn back.
- **Landing craft** can unload on a bare shore, slowly, and carry a truck convoy across.

`tools/audit_war.gd` compares the factions. On seed 5 after 14 days:

| | Blue | Red | Black |
|---|---:|---:|---:|
| First base | 2:54 | 11:32 | 3:32 |
| Bases taken | 9 | 5 | 10 |
| Could sustain to the middle, t/h | 187 | 155 | 205 |

In that logistics-only run, Red was slower to start but carried 83% of what Blue could. This audit predates attacks on held bases.

## Roads on the ground
`road_shape.gd` turns each 2 km link into a real road when someone comes near. A search over position, heading and
height picks between going round, hairpins, bridges and tunnels; grades stay near 8%. `road_net.gd` cuts the
ground to it at 34 degrees, `rivers.gd` cuts channels and flood plains, and `landscape.gd` builds it all on worker
threads around the truck.

## The truck
`truck.gd`: 10 t, six driven wheels, each a spring and damper with a Pacejka tyre, a diesel torque curve, five gears,
brakes and air drag. A driver follows the road, or you take the wheel. Twelve can ride and shoot from the back.
The truck is part of the campaign world. `scenes/road_trip.tscn` remains available for development.

Riding boats, ships and planes, ambushes and sediment remain open.

## War depth (proposed, not decided)
Strategy should come from conservation, geography, travel time and imperfect information rather than scripted
events. Proposed, in order of what depends on what:
1. **Attacks and battles** on held bases, with starvation weakening a garrison.
2. **Finite sources.** Landing zones and depots produce at a rate. Today a landing zone never runs out.
3. **Doctrine bots** playing hundreds of three-way wars, measuring win rates (none above 55-60%), bases in use
   (70% or more), captures caused by cut supply (25-45%) and lead changes after day 5 (35-50% of runs).
4. **Imperfect information:** noisy sightings of ships, sorties and truck traffic, which allows feints.
5. **Scorched earth and a few map changes:** demolished stores, bridges, dirt strips, beach landings, mined straits.

## Battles
**Decided:** where the player is, battles are settled bullet by bullet. No formula decides a hit or a death there.
**Decided:** realism is the aim.

Proposed to meet it:
- Bullets keep real lethality. Fights are slow because soldiers behave like people: suppression, fear, and
  uneven willingness to fire. Lulls come out of that and are not scripted.
- Each soldier's nerve is part of their record. A few fight hard, most follow, some barely fire.
- Mortars, artillery and drones are part of the first battle model, since fragments did most of the killing in
  modern wars.
- A side gives up through morale (losses, how fast, supply, encirclement, leaders), with chance, not at a fixed
  share of losses.
- Far from the player, Lanchester-style formulas stand in, fitted to bot fights run without graphics.
- The bot fights must land near history: weapons about a tenth as effective as on a firing range, and a few
  percent losses a day in ordinary fighting (more in an assault).
- Nothing is rolled again when a battle moves between the two. Everything that can shoot the player is simulated
  in full.

How it stands in the code:
- Weapons: `weapon.gd` profiles (rifle, machine gun, marksman, SMG, pistol, AT launcher); `loadout.gd` gives
  each section of eight one machine gun, marksman, SMG and launcher.
- Bodies: bots and the player share limb wounds and plate and helmet penetration.
- Fragments: shells, grenades and rockets all go through `blast.gd`. `destruction.gd` wrecks wooden,
  concrete and steel cover; broken cover is saved with
  the campaign (`war.wreckage`).
- Craters: `craters.gd` is the shape, `scars.gd` digs and restores them, `site_ground.gd` breaks a
  settlement's floor into boxes the bot core understands. The campaign keeps the last 600.
- Vehicles: trucks take damage from bursts (`truck.gd`); a knocked-out one is abandoned. The other
  campaign vehicles and aircraft are not hit individually.
- Weather: `atmosphere.gd` rolls rain or blown dust from the country's wetness; `weather_fx.gd` draws it.
- Air: `atmosphere.gd` (wind, thin air, smoke, flares, sight range) is set from the campaign clock by
  `sky_clock.gd`.
- Surrender: `prisoners.gd`.
- Far fights past 55 m use an extrapolated hit chance (no hits were measured there).

Still missing: wet ground, wreckage in the navigation mesh, bot reverb and faction accents, and
weapon models for the marksman rifle, submachine gun and pistol.

Sources, read only as search summaries: D. Rowland, *The Stress of Battle*; Dupuy Institute on casualty rates
and breakpoints.

## Technical direction (proposed)
- **Layered simulation.** Only the area around the player is fully simulated (physics, per-soldier AI). Farther out, squads are simplified. The rest of the front is a strategic simulation with no scene nodes. Fighters move between layers without visible popping.
- **War state in plain classes**, so the campaign runs and is tested without a scene.
- **Same orders for everyone.** The player and AI commanders issue orders through one interface, so command authority is only a matter of rank.
- **Own the ballistics.** Projectiles are simulated in code (drop, travel time, penetration, ricochet), not as rigid bodies.
- **One protection scale.** Armor and cover are measured in millimetres of steel, so any bullet can be checked against any surface.
- **Jolt physics** for bodies and ragdolls.

### Realism pass

- **Body** — Track player wounds by location. Remove fast health regeneration. Add prone movement, vaulting, stamina and carried weight.
- **Bots** — Give walking soldiers physical contact, grenades, suppressive fire and spoken callouts. Add platoon and company leaders above the four-man teams.
- **Sound** — Separate the bullet crack from the weapon report, account for travel delay, and add footsteps.
- **Fire support** — Put mortar crews and their ammunition in the world. Add artillery and drones after mortar crews work.
- **Proof** — Fit distant combat to actual bot fights using the Stage 4 scenarios. Compare casualty rates, time to pin and break, and hit rate on held-out seeds before adopting the fit.

The build order for battles and the three factions is in [battle-plan.md](battle-plan.md).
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
- Where the dead come back without teleporting.
- Name, factions and their asymmetry.
- Art pipeline (Blender, sculpting, art direction).
- Mobility tools: sprint-crouch commits to a short dive to prone; vaulting handles obstacles.
- What death costs, and where you respawn.
- How rank is earned and lost, and whether a sandbox mode unlocks everything.
- How persistent the war is: what ends a campaign, what happens while you are away.
- How far destruction goes.
- Target hardware and frame rate.
