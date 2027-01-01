# Base design

How to build bases that are good to fight over, cheaply and once. Read before making or changing a base.
Numbers are starting values from the current movement and weapon code; tune them from simulation and play.

## The one rule
**A base is data; meshes are a skin.** Layout, collision, cover and materials are decided in a small text file and proven in greybox. Art comes after and must not change them.

## The first real base
32 v 32, attack and defend, infantry only, with gates and roads wide enough for vehicles later.
About 160 x 160 m, with 2 or 3 capture points. A layout that declares `defender <team>` is held to these rules.

## Pipeline, largest decisions first
1. **Brief** (5 lines): what the place is for, its landmark, what makes this fight different, capture points.
2. **Route graph,** as text: spawns, staging areas, 3 lanes, 2 or 3 cross-links, objectives, high ground.
   Every spawn needs 3 separate ways to every objective on paper before anything is placed.
3. **Massing:** the big full-height shapes that make the lanes and rooms: perimeter, buildings, bunkers,
   L-shaped walls. Space is what they leave. Never start from an empty field and scatter cover.
4. **Levels and entries:** decks, ramps, upper floors, and at least 4 ways into each objective.
5. **Sightlines:** overlap the masses until no long line is left.
6. **Cover,** last: compound shapes along the routes, facing where the threat comes from.
7. **Checker** and its plan image. Fix errors, then look at warnings.
8. **Bot matches,** then play, then art.

Steps 2 to 7 are cheap in tokens because they are text, numbers and one image.

## Massing and zones
- **Layers:** perimeter with gates and breaches, then courtyards with side buildings, then the objective complex.
  Each layer lost moves the fight inward and the defenders fall back.
- **Lanes differ:** the middle is fast and exposed, one flank is enclosed and close, one is high or sheltered.
  Main lanes 6 to 8 m wide, corridors 3 to 4 m, vehicle gates 8 m.
- **Rooms, not one room:** each space has its own engagement range and is entered through doors, gates or breaches.
- **Spawns are buildings:** 3 or more exits 20 m or more apart, and no line in from farther than 16 m.
- **Objectives:** several, far enough apart to split a team, each entered from 4 or more sides.
- **High ground** commands one lane, is blind close below and can be answered from somewhere else.
- **Cover:** L, T and U shapes that guard two sides and can still be flanked. Full height to move and reload
  behind, low beside it to fire over, wood where breaking it should open a way.

## Kit
- Modules: [assets/kit/modules.json](../assets/kit/modules.json), read by `Kit`. Each lists its boxes or ramp, material and cover flags, with named pieces for later breaking.
- Layouts: `assets/layouts/*.layout`, read by `Layout` and built by `Arena._build_layout`. `skirmish.layout` is the example.
- Grid: x and z in 4 m cells, level in 3 m storeys, snapped to a quarter cell (1 m). Walls are 0.4 m thick.
- Have now: low_wall, barrier, wall, doorway, window, pillar, floor, catwalk, plinth, ramp, half_ramp, crates.
- Add a module only when a layout needs it. Make variety from composition and a few hero pieces.

Layout lines (`#` starts a comment):

```
ground <cells wide> <cells deep>
spawn <blue|red> <x> <level> <z>
<module> <x> <level> <z> [quarter turns anticlockwise] [*across or *acrossxdown]
```

A repeat places copies one cell apart toward +X and +Z. `mass` is a solid 4 m block, 3 m tall.
A module's position is the centre of its floor. Walls run along X and ramps rise toward -Z until turned.
Layout files are not Godot resources: an export preset must include `*.layout`.

## Metrics
| Thing | Value | Why |
|---|---|---|
| Low cover | 1.5 m | Hides a crouched soldier (top about 1.42), a standing one fires over |
| Full cover | 2.8 m or more | Blocks standing sight |
| Jumpable step | 0.8 m or less | Jump height is about 1.0 m |
| Doorway | 1.6 × 2.4 m | Two can pass, one can hold it |
| Corridor | 3 m or more | Navigation needs room, and several fighters pass |
| Ramp | 30° or less | Comfortable to run and aim on |
| Gap between cover | 6 to 8 m | About 2 s exposed for a bot, 1 s sprinting |
| Sightline | Interior 25 m, courtyard 45 m, normally under 60 m, with up to 3 deliberate lanes of up to 90 m | Each space has its own range |
| Run to objective | Defenders 8 to 15 s, attackers 20 to 40 s | Defence gets there first, attack can still commit |

## What makes a base entertaining
- **A purpose.** A refinery, relay or depot decides the shapes. One landmark visible from every approach.
- **Every strong position has an answer:** a second way up, a blind side, or cover that shoots through.
- **Loops, not dead ends.** Rooms have two exits.
- **Contrast.** Tight interior, then open yard. Low passage, then tall hall.
- **Asymmetry with balance.** Mirror nothing; compare run times and win rates instead.

## Blueprint
Large bases are written as a blueprint and compiled, never placed wall by wall. One line is a road, a building
with its openings, a wall, a block or a deck; `cover` fills the open ground. Units are 4 m cells. The
statements are listed at the top of `scripts/blueprint.gd`.

- Roads are claimed first. Building on one, or on another building, is a compile error.
- Check one with `check_layout.gd -- res://assets/layouts/drafts/depot.blueprint`; it writes the `.layout`.
- Space blueprints (first line `base:`) place rotated buildings, roads and upper floors in metres. They are
  repaired with `tools/solve_blueprint.gd`. `north_clip` trims dead ground; buildings must stay inside the boundary.
- `boundary_gaps` lists pairs of zero-based boundary edge index and opening width in metres. Each opening is centred on its edge.

## Validator
Run after every layout change (`tools/check.ps1` runs it too, and fails on errors):

```
godot --headless --path . -s res://tools/check_layout.gd -- res://assets/layouts/x.layout
```

A layout names what is fought over with `objective <name> <x> <level> <z>`, and with `defender <blue|red>`
says it is a real base. Without that line it is a test field and only the first list fails it.

- **Errors anywhere:** unreadable line, no objective, no usable cover, a side that cannot reach an objective.
- **Errors in a base** (warnings in a test field):
  - a spawn seen from farther than 16 m, or with fewer than 3 ways out
  - a sightline over 90 m, or more than 3 lanes over 60 m (lines in one 10 m wide strip are one lane)
  - fewer than 2 objectives, fewer than 3 separate routes to one, or fewer than 4 ways into one
  - under 40% of wall length at full height
  - a stretch of a route over 16 m with no cover
- **Warnings:** run times off target for the role, cover gaps over 8 m, overlooks, footprint under 140 m.
- **Also printed:** modules, boxes, triangles, usable cover points.
- **Plan:** each run saves `.screenshots/plan_<layout>.png`: modules, cover points, routes, longest sightline,
  overlooks and the spots that see into a spawn. Read the numbers first; open the plan to see where.

Not measured yet: limits per zone, cross-links between lanes, lane widths and visible object count.
Sightlines are measured between standing spots 3 m apart, so a very narrow long line can slip through.

## How a base is solved
`tools/solve_blueprint.gd` computes repairs from everything the checker found, one method per kind of fault:

| Fault | Method |
|---|---|
| Overlaps, run times | Push footprints apart along the shortest way out until all fit; small halls shrink if they must |
| Empty corners | Redraw the boundary as the hull of what was built, plus 8 m |
| Long lines, exposed spawns | Cover them all with the fewest blocks: take the block that cuts most, then drop redundant ones |
| Cover gaps | Place islands at even steps along the bare stretch |
| Routes | Before a block is placed, bend any route it touches round it, or refuse the block |

Finding three separate routes is hard, but checking them is easy, so the solver writes its routes into the
blueprint (`routes:`) and the checker walks them under the same rules. Blocks are containers, sheds and blast
walls (`containers:`), on the ground or on decks, and never take more than half a road.

The depot passes, and so did 1 of 6 shuffled copies (moved, resized and turned buildings, new outlines). The
other 5 kept too many long lanes, and one of them also left Red's spawn exposed.
That batch ran before blocks were kept out of open objective yards and raised crossings, and has not been repeated.
The skirmish is an open test field and is expected to raise many warnings.

## Art pass (Blender or other)
- One script per module, run headless, exporting glTF. Parameters in, mesh out, so a fix is a rerun.
- The mesh stays inside the module's collision. Gameplay data comes from the kit, never from the mesh.
- A few shared materials and one trim sheet; detail goes to silhouettes, edges and lighting.
- Judge a module once on a test bench, then trust it everywhere.

## Do early, costly to add later
- **Performance:** 64 fighters is eight times what has been run. Measure bots before building for them.
- **Not possible yet:** bots cannot jump or use ladders; trenches need ground built from pieces; cover points
  need walls square to the grid.
- **Height (done):** bots, cover points and shot checks work above ground level. Upper floors join by ramps, never stairs.
- **Parapets:** a standing soldier behind a 1.5 m wall cannot see the ground close below. Give raised positions a gap or an answer there.
- **Boxes:** bullets only pass through box collision, so modules use boxes.
- **Breaking:** give each module named pieces from the start, even before they can break.
- **Scale:** keep the zone graph; the distant war simulation can fight over it without loading the base.

## Campaign settlements
Campaign sites are written by `tools/make_settlements.py` (edit that, not the `.layout` files): about
290 m of open country with a walled facility and keep, an outpost, flanking yards, rock ridges and roads,
and three objectives in order. They are not held to the arena rules above; `tests/test_settlement.gd`
checks that they read and can be walked. Every spoken or shown message goes through `radio.gd`, with its
lines and voices written by `tools/make_radio.py`.

## Air force
`aircraft.gd` lists the types, `air_force.gd` bases and flies each faction's wing (no scene nodes),
`aircraft_model.gd` holds the placeholder airframes and `air_presence.gd` draws those near the player.
Transports are the war's own cargo planes. Over a battle, attack jets, bombers and gunships (two per side at most) strike the other side, and
anti-aircraft fire can bring down anything circling there; a loss is replaced after four hours.
Fighters do not yet fight other aircraft, lift helicopters carry nobody, and the wing is not saved.

## Ground detail
The landscape near the player is built at 1.25 m spacing (5 m farther out) from the continent's own
fields. `ground_detail.gd` adds swales, ledges and roadside ditches, `track_net.gd` the side tracks,
`scatter.gd` boulders, grass and scrub, and `assets/shaders/ground.gdshader` paints it. What is drawn
is what is collided with. Settlement ground stays flat, because the bot core only knows flat floors.
