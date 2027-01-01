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
inside rings mark two-way fire onto a lower approach at 8â€“28 m with two ways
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
| Blue to Pumps | 29.5 s | 3 | 14 m |
| Red to Pumps | 24.1 s | 3 | 15 m |
| Blue to Control | 30.7 s | 3 | 6 m |
| Red to Control | 23.2 s | 3 | 8 m |

Both objectives have four ways in. The checker reports zero errors and four
warnings for both Red run times and both Pumps cover gaps. No spawn exposure
was found across 1,974 samples. The longest sampled line rounds to 60 m.
Visibility is sampled and cannot rule out longer lines between samples.

## Architectural score

Depot scores 59.9/100. Safety checks run independently. The clearance term
uses a Gaussian about the three target shares. Wall joins measure length-weighted
endpoint connections, a proxy that cannot prove a room is enclosed. A 2 by 2
floor test separates broad hubs from narrow links inside each connected deck.
The three hubs have 7.1% narrow cells and a 132 m upper transfer.

| Measure | Observed | Preference |
|---|---:|---:|
| Clearance at most 4 m / 4–8 m / over 8 m | 62.0 / 30.8 / 7.2% | 30 / 45 / 25% |
| Active cover share | 19.9% | 15–25% |
| Raised active samples | 11.7% | 15–25% |
| Two-way firing zones | 4 | 4 or more |
| Active samples | 83.2% | 90% |
| Objective signature L1 distance | 0.378 | 0.5 for full credit |

Clearance uses horizontal distance to an oriented full wall at eye height.
Active samples are within 12 m of a selected route or the upper transfer.
Low and timber cover counts within 12 m of a route or objective. Long segments
are sampled at intervals of at most 1 m. The main gaps are small open yards
and limited upper floor area.

The eight-value fingerprint records normalized mean clearance, three-band entropy,
90th percentile visible range, elevated share weighted by tactical overlooks,
cycles per route cell, route-use Gini, nearby visible-count contrast and signed
Red-versus-Blue cover/elevation advantage mapped to 0â€“1. The last three are
proxies derived from selected routes and sampled views. No continental archive
or search runs during a level check.
