#!/usr/bin/env python3
"""Fast Simulated Annealing pre-solver for Space-First YAML blueprints.

Evaluates 2D visibility (L_max <= 58 m), clearance spread (CQB/LANES/OPEN),
void-overlap invariants, RAISED ratio, defender run-time window (8-15 s),
and concave boundary pinching in pure Python stdlib (< 2 s per base).

Usage:
    python tools/solve_blueprint.py assets/layouts/drafts/depot.blueprint [--iters 500] [--seed 42]
"""

from __future__ import annotations

import argparse
import copy
import math
import random
import re
import time
from pathlib import Path
from typing import Any

BOT_RUN_SPEED = 4.0  # matches Bot.RUN_SPEED approximate effective speed (m/s)


def make_boundary(expr: str | list[Any]) -> list[tuple[float, float]]:
    if isinstance(expr, list):
        return [(float(p[0]), float(p[1])) for p in expr]
    inside = expr.split("(", 1)[1].rsplit(")", 1)[0]
    radius, sides, seed_val, pinch, waist = 76.0, 12, 42, 1.0, 1.0
    for item in inside.split(","):
        if "=" not in item:
            continue
        k, v = [x.strip() for x in item.split("=", 1)]
        v = v.rstrip("m")
        if k == "radius":
            radius = float(v)
        elif k == "sides":
            sides = max(6, int(v))
        elif k == "seed":
            seed_val = int(v)
        elif k == "pinch":
            pinch = max(0.55, min(1.0, float(v)))
        elif k == "waist":
            waist = max(0.55, min(1.0, float(v)))
    # Deterministic simple LCG (matches shape character of SpaceGeom.make_organic_boundary)
    rng = random.Random(seed_val)
    poly: list[tuple[float, float]] = []
    for i in range(sides):
        ang = math.tau * i / sides - math.pi * 0.5
        r = radius * rng.uniform(0.94, 1.0)
        diag = abs(math.sin(2.0 * ang))
        r *= 1.0 + (pinch - 1.0) * (diag * diag)
        ew = abs(math.cos(ang))
        r *= 1.0 + (waist - 1.0) * (ew**4)
        poly.append((round(math.cos(ang) * r, 2), round(math.sin(ang) * r, 2)))
    return poly


def pt_in_poly(x: float, y: float, poly: list[tuple[float, float]]) -> bool:
    inside = False
    n = len(poly)
    for i in range(n):
        x1, y1 = poly[i - 1]
        x2, y2 = poly[i]
        if ((y1 > y) != (y2 > y)) and (x < (x2 - x1) * (y - y1) / (y2 - y1 + 1e-9) + x1):
            inside = not inside
    return inside


def pt_seg(px: float, py: float, ax: float, ay: float, bx: float, by: float) -> float:
    dx, dy = bx - ax, by - ay
    l2 = dx * dx + dy * dy
    t = max(0.0, min(1.0, ((px - ax) * dx + (py - ay) * dy) / l2)) if l2 else 0.0
    return math.hypot(px - (ax + t * dx), py - (ay + t * dy))


def seg_inter(
    a: tuple[float, float],
    b: tuple[float, float],
    c: tuple[float, float],
    d: tuple[float, float],
) -> bool:
    def ccw(p1: tuple[float, float], p2: tuple[float, float], p3: tuple[float, float]) -> bool:
        return (p3[1] - p1[1]) * (p2[0] - p1[0]) > (p2[1] - p1[1]) * (p3[0] - p1[0])

    return ccw(a, c, d) != ccw(b, c, d) and ccw(a, b, c) != ccw(a, b, d)


def obb_edges(
    cx: float, cy: float, w: float, h: float, deg: float
) -> list[tuple[tuple[float, float], tuple[float, float]]]:
    a = math.radians(deg)
    c, s = math.cos(a), math.sin(a)
    pts = [
        (cx + dx * c - dy * s, cy + dx * s + dy * c)
        for dx, dy in ((-w * 0.5, -h * 0.5), (w * 0.5, -h * 0.5), (w * 0.5, h * 0.5), (-w * 0.5, h * 0.5))
    ]
    return [(pts[i], pts[(i + 1) % 4]) for i in range(4)]


def pt_in_obb(px: float, py: float, cx: float, cy: float, w: float, h: float, deg: float) -> bool:
    a = math.radians(-deg)
    c, s = math.cos(a), math.sin(a)
    lx = (px - cx) * c - (py - cy) * s
    ly = (px - cx) * s + (py - cy) * c
    return abs(lx) <= w * 0.5 and abs(ly) <= h * 0.5


def parse_simple_yaml(text: str) -> dict[str, Any]:
    """Minimal parser matching SpaceYaml syntax for optimization."""
    lines: list[tuple[int, str]] = []
    for raw in text.splitlines():
        clean = raw.split("#", 1)[0]
        if not clean.strip():
            continue
        indent = len(clean) - len(clean.lstrip(" "))
        lines.append((indent, clean.strip()))

    def split_top(s: str, sep: str) -> list[str]:
        out: list[str] = []
        depth = 0
        start = 0
        for i, ch in enumerate(s):
            if ch in "[{(":
                depth += 1
            elif ch in "]})":
                depth = max(0, depth - 1)
            elif ch == sep and depth == 0:
                out.append(s[start:i])
                start = i + 1
        out.append(s[start:])
        return out

    def scalar(s: str) -> Any:
        s = s.strip()
        if s.startswith("[") and s.endswith("]"):
            inner = s[1:-1].strip()
            return [scalar(p) for p in split_top(inner, ",") if p.strip()]
        if s.startswith("{") and s.endswith("}"):
            inner = s[1:-1].strip()
            d: dict[str, Any] = {}
            for p in split_top(inner, ","):
                if ":" in p:
                    k, v = p.split(":", 1)
                    d[k.strip()] = scalar(v)
            return d
        if s in ("true", "false"):
            return s == "true"
        ns = s[:-1] if s.endswith("m") and re.match(r"^-?\d+(\.\d+)?m$", s) else s
        try:
            return int(ns)
        except ValueError:
            try:
                return float(ns)
            except ValueError:
                return s.strip("\"'")

    def parse_block(idx: list[int], min_ind: int) -> Any:
        if idx[0] >= len(lines):
            return {}
        if lines[idx[0]][1].startswith("- "):
            arr: list[Any] = []
            while idx[0] < len(lines):
                ind, txt = lines[idx[0]]
                if ind < min_ind or not txt.startswith("- "):
                    break
                body = txt[2:].strip()
                idx[0] += 1
                if body.startswith(("{", "[")):
                    arr.append(scalar(body))
                elif ":" in body:
                    k, v = body.split(":", 1)
                    item: dict[str, Any] = {}
                    if v.strip():
                        item[k.strip()] = scalar(v)
                    elif idx[0] < len(lines) and lines[idx[0]][0] > ind:
                        item[k.strip()] = parse_block(lines, lines[idx[0]][0])
                    else:
                        item[k.strip()] = None
                    if idx[0] < len(lines) and lines[idx[0]][0] > ind:
                        more = parse_block(idx, lines[idx[0]][0])
                        if isinstance(more, dict):
                            item.update(more)
                    arr.append(item)
                else:
                    arr.append(scalar(body))
            return arr
        d: dict[str, Any] = {}
        while idx[0] < len(lines):
            ind, txt = lines[idx[0]]
            if ind < min_ind or txt.startswith("- "):
                break
            k, v = txt.split(":", 1)
            idx[0] += 1
            if v.strip():
                d[k.strip()] = scalar(v)
            elif idx[0] < len(lines) and lines[idx[0]][0] > ind:
                d[k.strip()] = parse_block(idx, lines[idx[0]][0])
            else:
                d[k.strip()] = {}
        return d

    return parse_block([0], lines[0][0])


def dump_yaml(data: dict[str, Any]) -> str:
    """Writes a clean Space-First YAML file preserving readability."""
    out: list[str] = [
        f"# Optimized by tools/solve_blueprint.py for {data.get('base', 'base')}.",
        f"base: {data.get('base', 'depot_v5')}",
        f"defender: {data.get('defender', 'red')}",
    ]
    b = data["boundary"]
    if isinstance(b, list):
        verts = ", ".join(f"[{round(p[0], 1)}, {round(p[1], 1)}]" for p in b)
        out.append(f"boundary: [{verts}]")
    else:
        out.append(f"boundary: {b}")

    out.append("\nspawns:")
    for team in ("blue", "red"):
        sp = data["spawns"][team]
        out.append(f"  {team}:")
        out.append(f"    pos: [{round(sp['pos'][0], 1)}, {round(sp['pos'][1], 1)}]")
        out.append(f"    angle: {round(sp.get('angle', 0), 1)}")
        out.append(f"    size: [{sp['size'][0]}, {sp['size'][1]}]")

    if "cover" in data:
        out.append("\ncover:")
        for k, v in data["cover"].items():
            out.append(f"  {k}: {v}")

    out.append("\nvoids:")
    out.append("  roads:")
    for r in data["voids"].get("roads", []):
        pts = ", ".join(f"[{round(p[0], 1)}, {round(p[1], 1)}]" for p in r["pts"])
        out.append(f"    - {{id: {r['id']}, width: {r['width']}, pts: [{pts}]}}")
    out.append("  plazas:")
    for pl in data["voids"].get("plazas", []):
        extras = ""
        if "objective" in pl:
            extras += f", objective: {pl['objective']}"
        if "cover_spacing" in pl:
            extras += f", cover_spacing: {pl['cover_spacing']}"
        out.append(
            f"    - {{id: {pl['id']}, pos: [{pl['pos'][0]}, {pl['pos'][1]}], "
            f"size: [{pl['size'][0]}, {pl['size'][1]}], angle: {pl.get('angle', 0)}{extras}}}"
        )

    out.append("\nbuildings:")
    for bld in data.get("buildings", []):
        out.append(f"  - id: {bld['id']}")
        out.append(f"    pos: [{round(bld['pos'][0], 1)}, {round(bld['pos'][1], 1)}]")
        out.append(f"    size: [{bld['size'][0]}, {bld['size'][1]}]")
        out.append(f"    angle: {round(bld.get('angle', 0), 1)}")
        out.append(f"    floors: {bld.get('floors', 1)}")
        if "objective" in bld:
            out.append(f"    objective: {bld['objective']}")
        if "facade_low" in bld:
            out.append(f"    facade_low: [{', '.join(bld['facade_low'])}]")
        if "upper_bulkheads" in bld:
            out.append(f"    upper_bulkheads: [{', '.join(bld['upper_bulkheads'])}]")
        for key in ("doors", "ramps", "dividers"):
            if bld.get(key):
                out.append(f"    {key}:")
                for item in bld[key]:
                    kvs = ", ".join(f"{k}: {v}" for k, v in item.items())
                    out.append(f"      - {{{kvs}}}")

    if data.get("curtains"):
        out.append("\ncurtains:")
        for c in data["curtains"]:
            out.append(
                f"  - {{from: [{round(c['from'][0], 1)}, {round(c['from'][1], 1)}], "
                f"to: [{round(c['to'][0], 1)}, {round(c['to'][1], 1)}], kind: {c.get('kind', 'wall')}}}"
            )

    if data.get("bridges"):
        out.append("\nbridges:")
        for br in data["bridges"]:
            out.append(
                f"  - {{from: {br['from']}, to: {br['to']}, width: {br.get('width', 6)}, "
                f"railing: {br.get('railing', 'LOW_WALL')}}}"
            )

    return "\n".join(out) + "\n"


def evaluate(state: dict[str, Any]) -> tuple[float, dict[str, float]]:
    """Fast scalar energy E(x) combining hard errors, sightlines, runtime & score proxies."""
    poly = state["boundary_pts"]
    roads = state["voids"].get("roads", [])
    plazas = state["voids"].get("plazas", [])
    blds = state.get("buildings", [])
    spawns = state["spawns"]
    defender = state.get("defender", "red")

    hard_errors = 0.0
    # 1. Check void overlaps + boundary containment
    edges: list[tuple[tuple[float, float], tuple[float, float]]] = []
    upper_area = 0.0
    for bld in blds:
        cx, cy = bld["pos"]
        w, h = bld["size"]
        ang = bld.get("angle", 0.0)
        b_edges = obb_edges(cx, cy, w, h, ang)
        edges.extend(b_edges)
        if bld.get("floors", 1) >= 2:
            if bld.get("objective"):
                wing = max(5.0, min(7.0, (w - 10.0) * 0.5))
                nd = max(5.0, min(8.0, h - 12.0))
                upper_area += 2.0 * wing * h + (w - 2.0 * wing) * nd
            else:
                upper_area += w * h
        for e in b_edges:
            for t in (0.0, 0.25, 0.5, 0.75, 1.0):
                px = e[0][0] * (1 - t) + e[1][0] * t
                py = e[0][1] * (1 - t) + e[1][1] * t
                if not pt_in_poly(px, py, poly):
                    hard_errors += 0.5
                for r in roads:
                    pts = r["pts"]
                    hw = r["width"] * 0.5 - 0.1
                    for i in range(1, len(pts)):
                        if pt_seg(px, py, pts[i - 1][0], pts[i - 1][1], pts[i][0], pts[i][1]) < hw:
                            hard_errors += 1.0
                for pl in plazas:
                    if pt_in_obb(px, py, pl["pos"][0], pl["pos"][1], pl["size"][0] - 0.2, pl["size"][1] - 0.2, pl.get("angle", 0)):
                        hard_errors += 1.0

    for team in ("blue", "red"):
        sp = spawns[team]
        sx, sy = sp["pos"]
        sw, sh = sp["size"]
        if not pt_in_poly(sx, sy, poly):
            hard_errors += 5.0
        edges.extend(obb_edges(sx, sy, sw, sh, sp.get("angle", 0.0)))

    for c in state.get("curtains", []):
        edges.append(((c["from"][0], c["from"][1]), (c["to"][0], c["to"][1])))

    # 2. Sample walkable grid (10m spacing for fast SA visibility & clearance)
    xs = [p[0] for p in poly]
    ys = [p[1] for p in poly]
    step = 10
    pts: list[tuple[float, float]] = []
    for x in range(int(min(xs)) + 4, int(max(xs)) - 3, step):
        for y in range(int(min(ys)) + 4, int(max(ys)) - 3, step):
            if not pt_in_poly(x, y, poly):
                continue
            pts.append((float(x), float(y)))

    if len(pts) < 10:
        return 1e6, {"hard": 999.0, "l_max": 999.0}

    # Precompute segment AABBs for fast rejection
    edge_aabbs = [
        (min(e[0][0], e[1][0]), min(e[0][1], e[1][1]), max(e[0][0], e[1][0]), max(e[0][1], e[1][1]), e)
        for e in edges
    ]

    # 3. Clearance histogram
    cqb = lane = opn = 0
    for px, py in pts:
        d = min(pt_seg(px, py, e[0][0], e[0][1], e[1][0], e[1][1]) for e in edges)
        if d <= 4.0:
            cqb += 1
        elif d <= 8.0:
            lane += 1
        else:
            opn += 1
    n = float(len(pts))
    s_cqb, s_lane, s_open = cqb / n, lane / n, opn / n

    # 4. Longest unblocked sightline (ground-level proxy with AABB reject)
    l_max = 0.0
    over_58 = 0
    np = len(pts)
    for i in range(np):
        ax, ay = pts[i]
        a = pts[i]
        for j in range(i + 1, np):
            bx, by = pts[j]
            dx, dy = bx - ax, by - ay
            d2 = dx * dx + dy * dy
            if d2 <= 3364.0:
                continue
            min_x, max_x = (ax, bx) if ax < bx else (bx, ax)
            min_y, max_y = (ay, by) if ay < by else (by, ay)
            b = pts[j]
            blocked = False
            for ex0, ey0, ex1, ey1, e in edge_aabbs:
                if ex1 < min_x or ex0 > max_x or ey1 < min_y or ey0 > max_y:
                    continue
                if seg_inter(a, b, e[0], e[1]):
                    blocked = True
                    break
            if not blocked:
                over_58 += 1
                d = math.sqrt(d2)
                if d > l_max:
                    l_max = d
    if l_max > 60.0:
        hard_errors += 1.0

    # 5. Defender & attacker run times (Euclidean * 1.18 path detour proxy)
    objs = [pl["pos"] for pl in plazas if pl.get("objective")] + [
        bld["pos"] for bld in blds if bld.get("objective")
    ]
    run_pen = 0.0
    red_t = 0.0
    blue_t = 0.0
    for team in ("blue", "red"):
        sx, sy = spawns[team]["pos"]
        times = [math.hypot(ox - sx, oy - sy) * 1.18 / BOT_RUN_SPEED for ox, oy in objs]
        if team == defender:
            red_t = max(times) if times else 0.0
            for t in times:
                run_pen += max(0.0, 8.0 - t) + max(0.0, t - 15.0)
        else:
            blue_t = max(times) if times else 0.0
            for t in times:
                run_pen += max(0.0, 20.0 - t) + max(0.0, t - 40.0)

    # 6. Raised ratio proxy
    total_area = max(1.0, len(pts) * (step * step))
    raised_share = (upper_area + 200.0) / total_area
    dc = (s_cqb - 0.30) ** 2 + (s_lane - 0.45) ** 2 + (s_open - 0.25) ** 2
    clearance_fit = math.exp(-0.5 * dc / 0.01)
    raised_fit = max(0.0, 1.0 - abs(raised_share - max(0.16, min(0.22, raised_share))) / 0.12)
    arch_score = 45.0 * clearance_fit + 35.0 * raised_fit + 20.0 * max(0.0, 1.0 - over_58 / 40.0)

    energy = (
        1000.0 * hard_errors
        + 20.0 * max(0.0, l_max - 58.0)
        + 15.0 * run_pen
        - arch_score
    )
    return energy, {
        "hard": hard_errors,
        "l_max": l_max,
        "over_58": float(over_58),
        "cqb": s_cqb,
        "lane": s_lane,
        "open": s_open,
        "raised": raised_share,
        "red_t": red_t,
        "blue_t": blue_t,
        "score": arch_score,
    }


def mutate(state: dict[str, Any], rng: random.Random) -> dict[str, Any]:
    cand = copy.deepcopy(state)
    choice = rng.random()
    blds = cand.get("buildings", [])
    if choice < 0.45 and blds:
        # Slide or rotate a building (never move objective atrium wildly)
        b = rng.choice(blds)
        if rng.random() < 0.7:
            b["pos"][0] += rng.choice((-2.0, 0.0, 2.0))
            b["pos"][1] += rng.choice((-2.0, 0.0, 2.0))
        else:
            b["angle"] = max(-35.0, min(35.0, b.get("angle", 0.0) + rng.choice((-5.0, 5.0))))
    elif choice < 0.70 and blds:
        # Scale a 2-floor hub to dial RAISED and clearance spread
        hubs = [b for b in blds if b.get("floors", 1) >= 2]
        if hubs:
            h = rng.choice(hubs)
            idx = rng.choice((0, 1))
            h["size"][idx] = max(16, min(28, int(h["size"][idx] + rng.choice((-2, 2)))))
    elif choice < 0.88:
        # Pinch or shift a concave outer boundary vertex
        pts = cand["boundary_pts"]
        i = rng.randrange(len(pts))
        vx, vy = pts[i]
        d = math.hypot(vx, vy)
        if d > 1.0:
            nd = max(48.0, min(78.0, d + rng.choice((-4.0, -2.0, 2.0))))
            pts[i] = (round(vx * nd / d, 2), round(vy * nd / d, 2))
            cand["boundary"] = [[p[0], p[1]] for p in pts]
    else:
        # Shift defender spawn depth delta-z
        def_team = cand.get("defender", "red")
        sp = cand["spawns"][def_team]
        sp["pos"][1] = max(-52.0, min(-24.0, sp["pos"][1] + rng.choice((-2.0, 2.0))))
    return cand


def main() -> None:
    parser = argparse.ArgumentParser(description="Simulated Annealing Space-First Blueprint Solver")
    parser.add_argument("input", type=Path, help="Input Space-First YAML blueprint")
    parser.add_argument("--output", type=Path, default=None, help="Output path (defaults to input)")
    parser.add_argument("--iters", type=int, default=400, help="SA iterations")
    parser.add_argument("--seed", type=int, default=42, help="Random seed")
    args = parser.parse_args()

    t0 = time.perf_counter()
    rng = random.Random(args.seed)
    data = parse_simple_yaml(args.input.read_text(encoding="utf-8"))
    data["boundary_pts"] = make_boundary(data["boundary"])
    cur = data
    cur_e, cur_m = evaluate(cur)
    best, best_e, best_m = copy.deepcopy(cur), cur_e, dict(cur_m)
    init_e, init_m = cur_e, dict(cur_m)

    t_start, t_end = 40.0, 0.5
    for step in range(args.iters):
        temp = t_start * ((t_end / t_start) ** (step / max(1, args.iters - 1)))
        cand = mutate(cur, rng)
        cand_e, cand_m = evaluate(cand)
        de = cand_e - cur_e
        if de <= 0.0 or rng.random() < math.exp(-de / temp):
            cur, cur_e, cur_m = cand, cand_e, cand_m
            if cur_e < best_e:
                best, best_e, best_m = copy.deepcopy(cur), cur_e, dict(cur_m)

    elapsed = time.perf_counter() - t0
    out_path = args.output or args.input
    best_out = {k: v for k, v in best.items() if k != "boundary_pts"}
    if not isinstance(best_out["boundary"], list):
        best_out["boundary"] = [[p[0], p[1]] for p in best["boundary_pts"]]
    out_path.write_text(dump_yaml(best_out), encoding="utf-8")

    print(f"Solved {args.input.name} in {elapsed:.2f}s ({args.iters} iters)")
    print(
        f"  before: E={init_e:.1f} hard={init_m['hard']:.0f} Lmax={init_m['l_max']:.1f}m "
        f"CQB/L/O={100*init_m['cqb']:.1f}/{100*init_m['lane']:.1f}/{100*init_m['open']:.1f}% "
        f"raised={100*init_m['raised']:.1f}% red={init_m['red_t']:.1f}s score={init_m['score']:.1f}"
    )
    print(
        f"  after : E={best_e:.1f} hard={best_m['hard']:.0f} Lmax={best_m['l_max']:.1f}m "
        f"CQB/L/O={100*best_m['cqb']:.1f}/{100*best_m['lane']:.1f}/{100*best_m['open']:.1f}% "
        f"raised={100*best_m['raised']:.1f}% red={best_m['red_t']:.1f}s score={best_m['score']:.1f}"
    )


if __name__ == "__main__":
    main()
