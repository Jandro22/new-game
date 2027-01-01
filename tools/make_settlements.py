"""Writes the campaign settlements to assets/layouts/campaign/*.layout.

A settlement is a walled main facility with a keep, an outpost on the way in, flanking yards,
and rock ridges and roads that shape the ground between them. Metres, +z is the side attacked.
Run: python tools/make_settlements.py
"""

import math
import os
import random

CELL = 4.0
GROUND = 72  # cells: 288 m
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "layouts", "campaign")

# file: seed, corners of the wall, its radius, objective names (outer to inner)
SITES = {
    "landing": (11, 4, 58, ("breakwater", "warehouses", "quay")),
    "depot": (23, 8, 56, ("sidings", "pumps", "control")),
    "urban": (37, 6, 56, ("crossing", "market", "offices")),
    "fort": (41, 5, 60, ("outerworks", "gatehouse", "keep")),
    "airfield": (53, 4, 62, ("apron", "hangars", "tower")),
}


class Site:
    def __init__(self, seed):
        self.rng = random.Random(seed)
        self.lines = []
        self.taken = []  # x0, z0, x1, z1 kept clear of scatter

    def free(self, x, z, r):
        return all(x + r < a or x - r > c or z + r < b or z - r > d for a, b, c, d in self.taken)

    def keep(self, x, z, w, d):
        self.taken.append((x - w / 2, z - d / 2, x + w / 2, z + d / 2))

    def module(self, name, x, z, turn=0, level=0):
        cx, cz = (round(v / CELL * 4) / 4 for v in (x, z))
        self.lines.append(f"{name} {cx:g} {level:g} {cz:g} {turn}")

    def plate(self, name, x, z, w, d, yaw=0.0):
        self.lines.append(
            f"plate {name} {x / CELL:.3f} 0 {z / CELL:.3f} {w / CELL:.3f} {d / CELL:.3f} {yaw:.1f}"
        )

    def run(self, name, a, b, thick):
        """A wall from a to b."""
        dx, dz = b[0] - a[0], b[1] - a[1]
        self.plate(
            name, (a[0] + b[0]) / 2, (a[1] + b[1]) / 2, math.hypot(dx, dz), thick,
            -math.degrees(math.atan2(dz, dx)),
        )

    def road(self, *points):
        for a, b in zip(points, points[1:]):
            self.lines.append(
                f"road {a[0] / CELL:.2f} {a[1] / CELL:.2f} {b[0] / CELL:.2f} {b[1] / CELL:.2f}"
            )

    def building(self, x, z, across, deep, roof=True, doors="ns", climb=False, tall=False):
        """Walls in 4 m bays round a floor of across x deep bays, centred on (x, z)."""
        x0, z0 = x - across * CELL / 2, z - deep * CELL / 2
        sides = {
            "n": [(x0 + (i + 0.5) * CELL, z0, 0) for i in range(across)],
            "s": [(x0 + (i + 0.5) * CELL, z0 + deep * CELL, 0) for i in range(across)],
            "w": [(x0, z0 + (i + 0.5) * CELL, 1) for i in range(deep)],
            "e": [(x0 + across * CELL, z0 + (i + 0.5) * CELL, 1) for i in range(deep)],
        }
        for side, bays in sides.items():
            door = len(bays) // 2
            for i, (bx, bz, turn) in enumerate(bays):
                if side in doors and i == door:
                    self.module("doorway", bx, bz, turn)
                else:
                    self.module("window" if self.rng.random() < 0.4 else "wall", bx, bz, turn)
        if tall:
            # A second storey of windows: height to be seen by, not climbed to.
            for bays in sides.values():
                for bx, bz, turn in bays:
                    self.module("window", bx, bz, turn, 1)
        if roof:
            for i in range(across):
                for j in range(deep):
                    self.module("roof", x0 + (i + 0.5) * CELL, z0 + (j + 0.5) * CELL, 0, 2 if tall else 1)
        if climb:
            # A ramp up the east face to the roof, and a parapet to fight behind.
            self.module("bank", x0 + across * CELL + 2, z + 2, 0)
            self.module("roof", x0 + across * CELL + 2, z - 4, 0, 1)
            for bx, bz, turn in sides["n"] + sides["s"] + sides["w"]:
                self.module("low_wall", bx, bz, turn, 1)
        self.keep(x, z, across * CELL + (12 if climb else 4), deep * CELL + 4)

    def scatter(self, x0, z0, x1, z1, count, kinds):
        placed = 0
        for _ in range(count * 12):
            if placed == count:
                return
            x, z = self.rng.uniform(x0, x1), self.rng.uniform(z0, z1)
            name = self.rng.choice(kinds)
            reach = 7.0 if name in ("container", "stack") else 3.5
            if not self.free(x, z, reach):
                continue
            if name == "boulder":
                self.plate(name, x, z, self.rng.uniform(2.5, 5), self.rng.uniform(1.6, 3),
                           self.rng.uniform(0, 180))
            else:
                self.module(name, x, z, self.rng.randrange(2))
            self.keep(x, z, reach * 2, reach * 2)
            placed += 1

    def ridge(self, a, b, width, tall="rock"):
        """Overlapping blocks of rock from a to b."""
        length = math.dist(a, b)
        steps = max(1, int(length / (width * 0.55)))
        for i in range(steps + 1):
            t = i / max(steps, 1)
            x = a[0] + (b[0] - a[0]) * t + self.rng.uniform(-2, 2)
            z = a[1] + (b[1] - a[1]) * t + self.rng.uniform(-2, 2)
            w, d = (width * self.rng.uniform(0.7, 1.2) for _ in range(2))
            if not self.free(x, z, 2):
                continue
            self.plate(tall, x, z, w, d * 0.8, self.rng.uniform(0, 180))
            if self.rng.random() < 0.4:
                self.plate("crag", x, z, w * 0.45, d * 0.45, self.rng.uniform(0, 180))


RUNWAY_X, RUNWAY_HALF = -122.0, 125.0  # AirForce flies from the same strip.


def airfield(site):
    """A runway down one side, an apron beside it and places for helicopters opposite."""
    def put(kind, *values):
        site.lines.append(kind + " " + " ".join(f"{v:.2f}" if isinstance(v, float) else v for v in values))

    put("runway", RUNWAY_X / CELL, RUNWAY_HALF / CELL, RUNWAY_X / CELL, -RUNWAY_HALF / CELL)
    for z in (-104.0, -68.0, -32.0, 4.0, 40.0):
        put("stand", "big", -90.0 / CELL, z / CELL, 90.0)
    for z in (68.0, 86.0, 104.0, 122.0):
        for x in (-92.0, -74.0):
            put("stand", "small", x / CELL, z / CELL, 90.0)
    for z in (-48.0, -24.0, 0.0, 24.0, 48.0):
        for x in (88.0, 108.0):
            put("stand", "pad", x / CELL, z / CELL, -90.0)
    site.keep((RUNWAY_X - 66.0) / 2, 0, 76, 270)
    site.keep(98, 0, 44, 116)


def settlement(seed, corners, radius, names, flies=False):
    site = Site(seed)
    rng = site.rng
    side = rng.choice((-1, 1))
    centre = (0.0, -28.0)
    outer = (side * 30.0, 66.0)
    yard = (-side * 10.0, 6.0)
    core = (0.0, -32.0)
    blue, red = (0.0, 118.0), (0.0, -68.0)

    # Ground that must stay open.
    for x, z, w, d in ((*blue, 36, 24), (*red, 34, 14), (*outer, 16, 16), (*yard, 14, 14)):
        site.keep(x, z, w, d)

    if flies:
        airfield(site)

    # Roads: in from the attacker's side, past the outpost, through the gates and out behind.
    site.road((0, 144), (0, 96), (outer[0] * 0.4, 70), (0, 42), (0, 12), (yard[0], -6))
    site.road((0, 78), (-side * 70, 60), (-side * 96, -10), (-radius, centre[1]))
    site.road((radius, centre[1]), (100, -40), (144, -52))
    site.road((-radius, centre[1]), (-100, -46), (-144, -70))
    site.road((0, -radius - 28), (side * 20, -110), (side * 30, -144))
    for x, z in ((0, 120), (0, 96), (0, 60), (0, 42), (0, 20)):
        site.keep(x, z, 9, 20)

    # Side roads: narrow dirt tracks to the huts, the yards and back round the walls.
    def track(*pts):
        for (ax, az), (bx, bz) in zip(pts, pts[1:]):
            site.lines.append(f"track {ax / CELL:.2f} {az / CELL:.2f} {bx / CELL:.2f} {bz / CELL:.2f}")

    ox, oz = outer
    track((outer[0] * 0.4, 70), (ox - side * 4, oz + 2), (ox, oz + 11), (ox + side * 10, oz + 9))
    track((ox, oz + 11), (ox - side * 2, oz + 30), (side * 58, 104), (side * 40, 126))
    track((0, 78), (-side * 22, 86), (-side * 40, 96), (-side * 62, 90), (-side * 78, 68))
    track((-side * 78, 68), (-side * 98, 36), (-side * 96, -10), (-side * 90, -52), (-side * 66, -86), (-side * 30, -96), (0, -radius - 30))
    track((side * 96, -36), (side * 92, 6), (side * 68, 30), (side * 46, 52), (ox + side * 10, oz + 9))

    # The keep: a hall of rooms with a fighting roof.
    site.building(*core, 7, 5, doors="nsew", climb=True)
    for dx in (-6, 6):
        for j in range(5):
            if j != 2:
                site.module("wall", core[0] + dx, core[1] - 8 + j * CELL, 1)
    for dx, dz in ((-10, -4), (10, 4), (0, -6), (-1, 5)):
        site.module("crates", core[0] + dx, core[1] + dz)

    # The command tower rises over one end of the keep's roof.
    site.plate("spire", core[0] - 9, core[1] - 5, 7, 7)

    # The wall round the facility: towers at the corners, gates facing south, east and west.
    turn = math.pi / 2 - math.pi / corners
    points = [
        (centre[0] + radius * math.cos(turn + i * math.tau / corners),
         centre[1] + radius * math.sin(turn + i * math.tau / corners))
        for i in range(corners)
    ]
    edges = [(points[i], points[(i + 1) % corners]) for i in range(corners)]

    def facing(way):
        return max(range(corners), key=lambda i: sum(
            ((edges[i][0][k] + edges[i][1][k]) / 2 - centre[k]) * way[k] for k in range(2)))

    gates = {facing((0, 1)), facing((1, 0)), facing((-1, 0)), facing((side * 0.4, -1))}
    for i, (a, b) in enumerate(edges):
        if i not in gates:
            site.run("rampart", a, b, 1.6)
        else:
            length = math.dist(a, b)
            for start, end in ((0, 0.5 - 6 / length), (0.5 + 6 / length, 1)):
                site.run("rampart", *[
                    (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t) for t in (start, end)
                ], 1.6)
            mid = ((a[0] + b[0]) / 2, (a[1] + b[1]) / 2)
            site.keep(*mid, 14, 14)
    for x, z in points:
        site.plate("watchtower", x, z, 8, 8, 45)
        site.keep(x, z, 11, 11)

    # Barracks and stores inside the wall.
    for x, z in ((-34, -12), (34, -12), (-32, -50), (32, -50)):
        if site.free(x, z, 7):
            site.building(x, z, 3, 2, doors="ns" if z > -30 else "ew", tall=z < -30)

    # The outpost outside: huts round a yard.
    for dx, dz, w, d, doors in (
        (-17, -2, 2, 3, "ew"), (17, 2, 2, 3, "ew"), (-3, -17, 4, 2, "ns"), (5, 16, 2, 2, "ns"),
    ):
        site.building(outer[0] + dx, outer[1] + dz, w, d, doors=doors, tall=w == 4 or d == 3)
    for dx, dz, t in ((-6, 5, 0), (6, -5, 1), (5, 6, 1), (-7, -6, 0)):
        site.module("low_wall", outer[0] + dx, outer[1] + dz, t)

    # Flanking yards of stores, and the two spawn shelters.
    yards = ((-side * 40, 88),) if flies else ((-92, 8), (92, -6), (-side * 62, 82))
    for x, z in yards:
        site.building(x, z, 3, 3, doors="nsew", tall=True)
        site.scatter(x - 22, z - 22, x + 22, z + 22, 7, ("container", "container", "stack", "crates"))
    for x, z, door in ((blue[0], blue[1] - 15, 1), (red[0], red[1] + 9, -1)):
        for i in (-3, -1, 1, 3):
            site.module("wall", x + i * 5, z)
        site.keep(x, z, 40, 3)
    for i in range(-2, 3):
        site.module("rampart_block", i * 10, -104)

    # A mast over the keep is the landmark seen on the way in.
    site.plate("mast", core[0] - 9, core[1] - 5, 1.2, 1.2)

    # Ridges: a broken one before the gates, and walls of rock down both sides.
    for x0, x1 in ((-104, -54), (-40, -13), (13, 40), (54, 104)):
        site.ridge((x0, 38 + rng.uniform(-6, 6)), (x1, 40 + rng.uniform(-6, 6)), 9)
    for x in (124,) if flies else (-124, 124):
        site.ridge((x, -130), (x + rng.uniform(-8, 8), -70), 16)
        site.ridge((x, -20 if x > 0 else 40), (x - math.copysign(6, x), 130), 16)
    site.ridge((-110, -124), (-48, -110), 12)
    site.ridge((48, -112), (110, -122), 12)

    # Cover over the open ground.
    stuff = ("boulder", "boulder", "low_wall", "barrier", "crates")
    site.scatter(-70, 82, 70, 106, 16, stuff)
    site.scatter(-90, 46, 90, 80, 24, stuff + ("container",))
    site.scatter(-60, 18, 60, 36, 12, stuff)
    site.scatter(-48, -24, 48, 22, 22, ("low_wall", "barrier", "crates", "machine", "container"))
    site.scatter(-40, -74, 40, -48, 8, ("low_wall", "crates", "machine"))
    site.scatter(-112, -60, -68, 30, 12, stuff)
    site.scatter(68, -70, 112, 30, 12, stuff)

    head = [
        f"ground {GROUND} {GROUND}",
        "defender red",
        f"spawn blue {blue[0] / CELL:g} 0 {blue[1] / CELL:g}",
        f"spawn red {red[0] / CELL:g} 0 {red[1] / CELL:g}",
    ]
    for name, (x, z) in zip(names, (outer, yard, (core[0], core[1] + 2))):
        head.append(f"objective {name} {x / CELL:g} 0 {z / CELL:g}")
    return "\n".join(head + site.lines) + "\n"


for file, values in SITES.items():
    text = settlement(*values, flies=file in ("airfield", "landing"))
    with open(os.path.join(OUT, file + ".layout"), "w", encoding="utf-8", newline="\n") as out:
        out.write("# Written by tools/make_settlements.py; edit that.\n" + text)
    print(file, text.count("\n"), "lines")
