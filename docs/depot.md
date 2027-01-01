# Depot | 32v32 rail terminal

The world target is one seamless continent with streamed sectors. Author each settlement
in local 4 m cells so the same plan can be inspected independently of its eventual
continental origin. This prototype runs as one local Godot scene. Sector loading,
terrain fitting and cross-sector navigation remain future work.

## Siege layout

Blue leaves the south bunker and can use either 12 m flank gate or the 8 m breach.
Angled gate returns frame the staging yard. Beyond the curtain a
40 by 36 m train shed anchors midfield with parallel column lines, machinery, timber
cargo, window bays and a pair of drive-through openings. The west service road bends
into the pump basin. The eastern boulevard passes below a 4 m wide bridge.

Pumps sits in the low yard between two elevated flanks. Control is 8 m deeper,
inside a partitioned command block. Holding Pumps gives a squad access to the
western ramp approaches to the upper route. The route is physically open to
both teams throughout the match. There is no ownership-triggered gate or capture
script. Red can enter the 3 m high rear gallery from the north and fall back
between the two objectives. The upper path is exposed to return fire.

## Rebuild

Edit [depot.blueprint](../assets/layouts/drafts/depot.blueprint) and run with Godot 4.8.

```sh
godot --headless -s res://tools/check_layout.gd -- res://assets/layouts/drafts/depot.blueprint
```

The compiler writes the sibling layout. The checker writes three PNGs in
`.screenshots`. Open `plan_depot.png` for the composite, `plan_depot_ground.png`
for the drive aisles and `plan_depot_upper.png` for the galleries. The objective
and spawn symbols are orientation references on both slices. Arrows point uphill.
The cyan line follows an elevated path computed on the baked mesh. Magenta dots
inside rings mark two-way fire onto a lower approach at 8–28 m with two ways
out to 10 m. The separate dominance warning still checks the whole field.
Green marks highlight low firing cover and short door returns. Bots search
nearby buckets and prefer positions whose protection faces the threat.

## Blueprint additions

The frame is X east and Z south. Dimensions are cell counts. The upper slab surface
is 3 m above ground, leaving 2.6 m of headroom. The supporting kit is in
[modules.json](../assets/kit/modules.json).

| Command | Meaning |
|---|---|
| `segment kind x1 z1 x2 z2 [level]` | Directed wall in fractional cells. Kinds include wall, screen, low_wall, timber and berm |
| `boundary x1 z1 x2 z2 x3 z3 ...` | Closed retaining edge with a matching sample mask |
| `hall x z w d ...` | Building at least 8 by 6 cells in either orientation |
| `~S1:2` | Two window bays starting at offset 1 on the south facade |
| `machinery`, `wood`, `columns` | Repeat pumps, timber crates or steel posts over x z w d |
| `low_wall`, `gantry` | Straight sill or overhead beam with one dimension zero |
| `terrace x z w d N S` | Solid half-storey podium with full-width aprons on named sides |
| `mezzanine`, `bridge` | Walkable upper rectangle. A mezzanine needs two cells on both axes. A bridge can narrow to one |
| `ramp_bank x z w d S` | Full-storey bank running two cells, last argument points downhill |
| `parapet`, `bulkhead` | Low or full wall on a supported upper edge |

The upper compiler checks connected slab components, distinct access banks,
landings, rails and conflicts between ramps and upper floors. A wide bank counts
as one exit. The checker measures the built scene. Tests exercise vertical separation
through the boulevard and an uninterrupted upper path from Pumps to Control.

## Angled walls

For example, `segment low_wall -13.5 -6.5 -11 -6` makes a sloping line on
the plan. Its height stays constant. The optional level is in 3 m storeys.
The box mesh and collider share one yaw. Cover uses the tangent between the
endpoints and places soldiers 0.7 m outside each face with inset end samples.
The compiler intersects ground segments with cell-to-cell links for room checks.
The navigation bake and physics rays use the rotated geometry. Road reservations
check the segment centreline. Allow clearance for thickness when placing a wall.
Buildings, ramps and upper floors still use the orthogonal construction grid.
The outer berm is a physical retaining wall, not a terrain heightmap.

## Measured results

| Approach | Fastest run | Separate routes | Worst cover gap |
|---|---:|---:|---:|
| Blue to Pumps | 22.6 s | 3 | 2 m |
| Red to Pumps | 16.1 s | 3 | 12 m |
| Blue to Control | 21.4 s | 3 | 9 m |
| Red to Control | 18.2 s | 3 | 7 m |

**It passes with no errors.** Three lanes are longer than 60 m, the longest 75 m. Nothing outside can fire
into a spawn. Four warnings remain: Red's two runs are over 15 s, and two cover gaps are over 8 m.

## Repairing a draft

```sh
godot --headless -s res://tools/solve_blueprint.gd -- res://assets/layouts/drafts/depot.blueprint
```

See "How a base is solved" in [base-design.md](base-design.md). It rewrites the file without its comments
and takes 1 to 3 minutes. Add a number to solve that many shuffled copies instead.

## Wall joins
Facing wall ends up to 8.5 m apart now count as a doorway or gate (it was 5.5 m), so the figure is not
comparable with earlier ones.
