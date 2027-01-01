# Base design

How to build bases that are good to fight over, cheaply and once. Read before making or changing a base.
Numbers are starting values from the current movement and weapon code; tune them from simulation and play.

## The one rule
**A base is data; meshes are a skin.** Layout, collision, cover and materials are decided in a small text file and proven in greybox. Art comes after and must not change them.

## Pipeline
1. **Brief** (5 lines): what the place is for, its landmark, what makes this fight different, footprint, capture points.
2. **Zone graph:** zones and the routes between them, as text. Fix flow here, where a change costs a line.
3. **Layout file:** kit modules placed on a grid, by name, position and quarter turn. No hand-written boxes.
4. **Generator:** builds collision, cover points, navigation and bullet materials from the layout file.
5. **Validator:** prints the numbers below and fails on broken rules. Fix these before looking.
6. **One top-down plan image,** with routes, sightlines and cover drawn on it.
7. **Bot matches:** many fast headless fights; read win rate, death positions and unused areas.
8. **Play it.** Only then replace module visuals with art.

Steps 2 to 7 are cheap in tokens because they are text, numbers and one image.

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
<module> <x> <level> <z> [quarter turns anticlockwise]
```

A module's position is the centre of its floor. Walls run along X and ramps rise toward -Z until turned.
Layout files are not Godot resources: an export preset must include `*.layout`.

## Metrics
| Thing | Value | Why |
|---|---|---|
| Low cover | 1.5 m | Hides a crouched soldier (top about 1.42), a standing one fires over |
| Full cover | 2.8 m or more | Blocks standing sight |
| Jumpable step | 0.8 m or less | Jump height is about 1.0 m |
| Doorway | 1.6 × 2.4 m | Two can pass, one can hold it |
| Corridor | 2.4 m or more | Navigation needs room to pass |
| Ramp | 30° or less | Comfortable to run and aim on |
| Gap between cover | 6 to 8 m | About 2 s exposed for a bot, 1 s sprinting |
| Sightline | Interior 25 m, courtyard 50 m, approach 100 m or more | Each space has its own range |
| Run to objective | Defenders 8 to 12 s, attackers 15 to 25 s | Defence gets there first, attack can still commit |

## What makes a base entertaining
- **A purpose.** A refinery, relay or depot decides the shapes. One landmark visible from every approach.
- **Three routes** to each objective that differ in kind: fast and open, slow and covered, high or hidden.
- **Every strong position has an answer:** a second way up, a blind side, or cover that shoots through.
- **Loops, not dead ends.** Rooms have two exits.
- **Contrast.** Tight interior, then open yard. Low passage, then tall hall.
- **Height with a price.** Seeing more means being seen more.
- **Stages.** Approach, breach, interior, objective; each one taken moves the fight and the defenders fall back.
- **Fair spawns.** Defender spawn has two or more exits and cannot be fired into. Attackers get a sheltered staging spot.
- **Asymmetry with balance.** Mirror nothing; compare run times and win rates instead.

## Validator
Run after every layout change (`tools/check.ps1` runs it too, and fails on errors):

```
godot --headless --path . -s res://tools/check_layout.gd -- res://assets/layouts/x.layout
```

A layout names what is fought over with `objective <name> <x> <level> <z>`.

- **Errors** (broken): unreadable line, no objective, no usable cover, a side that cannot reach an objective.
- **Warnings** (off target): run outside 8 to 25 s, fewer than 3 routes that share no ground, cover gap over 8 m,
  sightline over 100 m, a spawn that can be fired into, a spot that sees far more than can see it.
- **Also printed:** modules, boxes, triangles, usable cover points.
- **Plan:** each run saves `.screenshots/plan_<layout>.png`: modules, cover points, routes, longest sightline,
  overlooks and the spots that see into a spawn. Read the numbers first; open the plan to see where.

Not measured yet: limits per zone, attacker and defender run times (a layout has no such roles), and visible object count.
Warnings are prompts to look, not rules: the skirmish is open ground and is expected to raise several.

## Art pass (Blender or other)
- One script per module, run headless, exporting glTF. Parameters in, mesh out, so a fix is a rerun.
- The mesh stays inside the module's collision. Gameplay data comes from the kit, never from the mesh.
- A few shared materials and one trim sheet; detail goes to silhouettes, edges and lighting.
- Judge a module once on a test bench, then trust it everywhere.

## Do early, costly to add later
- **Height (done):** bots, cover points and shot checks work above ground level. Upper floors join by ramps, never stairs.
- **Parapets:** a standing soldier behind a 1.5 m wall cannot see the ground close below. Give raised positions a gap or an answer there.
- **Boxes:** bullets only pass through box collision, so modules use boxes.
- **Breaking:** give each module named pieces from the start, even before they can break.
- **Scale:** keep the zone graph; the distant war simulation can fight over it without loading the base.
