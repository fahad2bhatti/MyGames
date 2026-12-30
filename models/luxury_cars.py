# Nine original road cars built from code: SARDAR V8, FAULAD 4X4, NAWAB S, BADSHAH V12, SHAHANSHAH GT, TOOFAN, NAFEES GT, BAAZ R
# and the rear-engined SHIKRA F6. No real maker's shape, name or badge.
#   blender -b --factory-startup -P models/luxury_cars.py [-- sardar|... ] [preview <folder>]
# Writes assets/<name>.glb. Front = -Y, ground z = 0. Node and material names as in hypercars.py, whose tools it uses.
# Glass, lamps and grilles are drawn as seen: (x, z) from the front or the back, (y, z) from the side.
import math
import os
import sys
import bmesh
import bpy
from mathutils import Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import hypercars as H  # noqa: E402
from hypercars import BACK, FRONT, PI, TOP, Skin, bar, box, cut, frame, lathe, lettering, loft, obj, plate, pocket, resample, shell, soften, spline  # noqa: E402

NAMES = dict(paint="Body_Details", carbon="Carbon", trim="Trim", chrome="Chrome", lens="Headlight", drl="Headlight_DRL", tail="Taillight", amber="Indicator", metal="EngineMetal", titan="Exhaust",
             second="SecondTone", wing="Body_Wing", wingc="RW_Carbon", window="Window", inside="Interior", stitch="Interior_Seams", screen="Interior_Screen", plate="Plate", green="Plate_Band", red="Badge", letters="Lettering")


def F(pts):  # points seen from the front
    return [(x, -3, z) for x, z in pts]


def B(pts):  # from the back
    return [(x, 3, z) for x, z in pts]


def X(s, pts):  # from the side s
    return [(s * 2, y, z) for y, z in pts]


def U(pts):  # from above
    return [(x, y, 3) for x, y in pts]


def side(pts, s):  # the same outline on the other half
    return [(s * x, z) for x, z in pts]


def resample2(pts, n):
    return [(p.x, p.y) for p in resample([Vector(p) for p in pts], n)]


def span(outline, at, k=1):
    """Where a closed (x, z) outline is crossed by the line z = at (k = 0: x = at): the two ends of the other coordinate."""
    hits = [a[1 - k] + (b[1 - k] - a[1 - k]) * (at - a[k]) / (b[k] - a[k]) for a, b in zip(outline, outline[1:] + outline[:1]) if (a[k] - at) * (b[k] - at) <= 0 and a[k] != b[k]]
    return min(hits), max(hits)


def creased(pts, floor, shoulder, depth=.024):
    """A half section (bottom to top) with two hard ridges in its flank: one under the shoulder, one over the sill.
    Every section comes out with the same number of points, so the ridges run the length of the car."""
    hi = max(shoulder - .075, floor + .12)
    lo = min(floor + .15, hi - .07)

    def at(z):  # where the outer side passes height z: index of the segment, x
        for i, (a, b) in enumerate(zip(pts, pts[1:])):
            if a[1] < z <= b[1] and b[0] > .35:
                return i, a[0] + (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1])
        raise AssertionError("no flank at %.3f" % z)
    (a, xa), (b, xb), (c, xc), (d, xd) = at(lo - .028), at(lo + .012), at(hi - .028), at(hi + .012)
    run = lambda line, n: [tuple(p) for p in resample([Vector(p) for p in line], n)]
    return (run(pts[:a + 1] + [(xa, lo - .028)], 7) + [(at(lo)[1] + depth, lo)]
            + run([(xb, lo + .012)] + pts[b + 1:c + 1] + [(xc, hi - .028)], 6) + [(at(hi)[1] + depth, hi)]
            + run([(xd, hi + .012)] + pts[d + 1:], 12))


def open_edges(o):
    bm = bmesh.new()
    bm.from_mesh(o.data)
    n = sum(len(e.link_faces) != 2 for e in bm.edges)
    bm.free()
    return n


def careful(o, what, do):
    """A boolean cut now and then leaves a slit, leaves the cutter behind or takes the whole shell with it.
    Check, and if so put the mesh back and cut a hair differently: do(0), do(1), ..."""
    def size():
        return [f(v.co[i] for v in o.data.vertices) for i in range(3) for f in (min, max)]
    faces, box_ = len(o.data.polygons), size()
    for k in range(8):
        keep = o.data.copy()
        H.SOLVER = ("EXACT", "MANIFOLD")[k % 2]
        do(k)
        H.SOLVER = "EXACT"
        if len(o.data.polygons) > faces * .8 and not open_edges(o) and all(abs(a - b) < .12 for a, b in zip(box_, size())):
            return
        o.data = keep
    raise AssertionError("%s cannot be cut" % what)


class Car:
    def __init__(self, name, C):
        self.name, self.C = name, C
        bpy.ops.wm.read_factory_settings(use_empty=True)
        M = self.M = H.materials(name, C["paint"], C["rim_color"], C["caliper"])
        M["second"] = H.mat("Mat_TwoTone", C["second"], .25, .5)
        det = self.det = {k: bmesh.new() for k in NAMES}

        T = C["body"]
        col = [spline([r[0] for r in T], [r[k] for r in T]) for k in range(1, 12)]
        y0, y1 = self.ends = T[0][0], T[-1][0]
        fine = C.get("fine", 52)
        ys = sorted({round(y0 + (y1 - y0) * k / fine, 4) for k in range(fine + 1)} | {round(e + d * k, 4) for e, d in ((y0, 1), (y1, -1)) for k in (.012, .03, .07, .12, .2)})
        R, ax, az = C.get("round", (.40, .09, .07))
        haunch, waist = C.get("haunch", (.038, .03))
        fy, ry = C["wheels"][0], C["wheels"][3]
        half = []
        for y in ys:
            v = [f(y) for f in col]
            pts = soften([(0, v[1]), (v[0] * .6, v[1])] + [(v[k], v[k + 1]) for k in (0, 2, 4, 6, 8)] + [(0, v[10])], *C["chaikin"])
            floor, shoulder, top, wide = v[1], v[7], v[10], max(p[0] for p in pts)
            over = math.exp(-((y - fy) / .40) ** 2) + math.exp(-((y - ry) / .46) ** 2)  # the muscle over each wheel
            between = max(0, min(1, (y - fy - .30) / .35)) * max(0, min(1, (ry - .30 - y) / .35))  # the hollow of the doors
            out = []
            for x, z in pts:
                t = (z - floor) / max(shoulder - floor, .05)
                flank = (x / wide) ** 6
                x += flank * (haunch * over * math.sin(PI * max(0, min(1, t * .8 + .1))) - waist * between * math.exp(-((t - .45) / .24) ** 2))
                out.append((x, z))
            q = max(0, 1 - min(y - y0, y1 - y) / R) ** 2.2  # nose and tail round off
            mid = (floor + top) / 2
            half.append([(x * (1 - ax * q), mid + (z - mid) * (1 - az * q) + .0004 * i) for i, (x, z) in enumerate(creased(out, floor, shoulder))])  # the tiny rise: flat rows in the end caps would leave slits
        self.body = obj("Body", shell(half, ys, C["sweep"]), M["paint"], M["dark"], M["second"])
        T = C["cabin"]
        col = [spline([r[0] for r in T], [r[k] for r in T]) for k in range(1, 8)]
        ys = [T[0][0] + (T[-1][0] - T[0][0]) * k / 40 for k in range(41)]
        half = []
        for y in ys:
            v = [f(y) for f in col]
            half.append(soften([(0, v[1] - .012)] + [(v[k], v[k + 1]) for k in (0, 2, 4)] + [(0, v[6])], *C.get("roof_edge", (1, .13))))
        self.cabin = obj("Body_Cabin", shell(half, ys, (.14, 2.0, 0.0)), M["second" if C.get("two_tone") else "paint"], M["dark"])
        self.whole = Skin([self.body, self.cabin])  # before the cuts: glass and lips follow it

        # hollow cabin and the space under it
        front, back, floor, belt = C["room"]
        lo, hi = (min(range(41), key=lambda k: abs(ys[k] - y)) for y in (front - .15, back + .05))
        bm = bmesh.new()
        def bend(k, x):  # the same pull-back of the front corners as shell() gives the skin, or the hollow comes out through them
            return ys[k] + .02 + max(0, 1 - (ys[k] - ys[0]) / .95) ** 2 * .14 * (abs(x) / max(p[0] for p in half[k])) ** 2

        loft(bm, [[(x * .93, bend(k, x), z - (.035 if i > 1 else .20)) for i, (x, z) in enumerate(half[k])]
                   + [(-x * .93, bend(k, x), z - (.035 if i > 1 else .20)) for i, (x, z) in reversed(list(enumerate(half[k]))[1:-1])] for k in range(lo, hi + 1, 2)])
        cut(self.cabin, bm, M["dark"])
        bm = bmesh.new()
        loft(bm, [[(x, y, z) for x, z in ((-w, floor), (w, floor), (w, belt), (-w, belt))] for y, w in ((front, .58), (front + .25, .68), (back - .25, .70), (back, .60))])
        cut(self.body, bm, M["dark"])
        self.glass()
        self.seats()

        # wheel wells and the lip round each
        fy, fr, fw, ry, rr, rw, track = C["wheels"]
        self.WH = {"Wheel_FL": (-1, fy, fr, fw), "Wheel_FR": (1, fy, fr, fw), "Wheel_RL": (-1, ry, rr, rw), "Wheel_RR": (1, ry, rr, rw)}
        for s, y, r, w in self.WH.values():
            R = r + C.get("gap", .03)
            track = self.track(y)
            for k in range(5):  # the well must not come out through the top of the fender
                x = track - w - .08 + k * (w - .04) / 4
                top = self.on((s * x, y, 3), TOP).z
                assert top > r + .012 + R + .01, "%s: wheel well breaks the fender at x %.2f y %.2f (%.3f)" % (name, x, y, top)
            bm = bmesh.new()
            loft(bm, [[(s * x, y + R * math.cos(2 * PI * k / 40), r + .012 + R * math.sin(2 * PI * k / 40)) for k in range(40)] for x in (track - w - .10, 1.4)])
            cut(self.body, bm, M["dark"])
            rings, flare = [], C.get("flare", 0.0)
            for k in range(29):
                a = PI * (-.04 + 1.08 * k / 28)
                pt = lambda q: self.whole.on((s * 2, y + q * math.cos(a), max(r + .012 + q * math.sin(a), C["body"][1][2] + .05)), (-s, 0, 0))
                o_, i_ = pt(R + .032 + flare), pt(R + .003)
                if o_ is None or i_ is None:
                    continue
                out, up = Vector((s, 0, 0)), Vector((0, math.cos(a), math.sin(a)))
                rings.append([o_ - out * .012, o_ + out * (.004 + flare), i_ + out * (.018 + flare), i_ + out * .012 - up * .008, i_ - out * .05 - up * .008])  # it ends before the wall of the well, not in it
            loft(det["trim" if flare else "paint"], rings)

    def track(self, y):  # how far out the wheels stand; hips: those at the back further
        return self.C["wheels"][6] + (self.C.get("hips", 0.0) if y > 0 else 0.0)

    def on(self, p, d, off=0.0):
        hit = self.whole.on(p, d, off)
        assert hit is not None, "%s: nothing at %s" % (self.name, p)
        return hit

    def opening(self, low, high, d, sides=0):
        """A window: cut it, lay the glass in it and a seal round it. sides: -1/1 for a side window."""
        out = [self.on(p, d) for p in low + high[::-1]]
        c = sum(out, Vector()) / len(out)

        def do(k):
            small = [c + (p - c) * (.955 - .007 * k) for p in out]
            bm = bmesh.new()
            if sides:
                loft(bm, [[(sides * x, p.y, p.z) for p in small] for x in (1.35 + .03 * k, .40 - .02 * k)])
            else:
                far = max(p.y * d[1] for p in small) * d[1] + d[1] * (.07 + .017 * k)
                loft(bm, [[(p.x, y, p.z) for p in small] for y in (-d[1] * (4 + .1 * k), far)])
            cut(self.cabin, bm, self.M["dark"])
        careful(self.cabin, "%s: the window at %s" % (self.name, low), do)
        self.whole.panel(self.det["window"], low, high, d, .006, 12, 5)
        self.whole.line(self.det[self.C.get("seal", "trim")], low + high[::-1] + low[:1], d, .018, .008, 44, thick=.003)

    def glass(self):
        for s in (-1, 1):
            for low, high in self.C["windows"]:
                self.opening(X(s, low), X(s, high), (-s, 0, 0), s)
        low, high = self.C["screen"]
        self.opening(F(low), F(high), FRONT)
        if "rear" in self.C:
            low, high = self.C["rear"]
            self.opening(B(low), B(high), BACK)
        a, b = self.C["screen"][0], self.C["screen"][1]
        z = a[0][1] + .03
        for x0, x1 in ((.50, .02), (-.08, -.56)):  # wipers
            p, q = (self.on((x, -3, z_), FRONT, .022) for x, z_ in ((x0, z), (x1, z + (b[0][1] - a[0][1]) * .2)))
            bar(self.det["trim"], p, q, .02, .012)
            bar(self.det["trim"], p, p.lerp(q, .45) + Vector((0, -.012, .012)), .010, .010)

    def seats(self):
        det, lift = self.det, self.C.get("lift", 0.0)
        marks = {k: len(bm.verts) for k, bm in det.items()}
        H.interior(det)
        for s in (-1, 1) if self.C.get("back_seat") else ():  # second row
            x = s * .34
            box(det["inside"], (x, self.C["back_seat"], .56), (.52, .40, .16), 0, .95)
            box(det["inside"], (x, self.C["back_seat"] + .22, .80), (.50, .14, .46), 0, .85)
        for k, bm in det.items():
            bm.verts.ensure_lookup_table()
            for v in bm.verts[marks[k]:]:
                v.co.z += lift

    # ---- details, after the openings in the body ----
    def mouth(self, outline, depth, bars="h", n=4, frame_mat="chrome", bar_mat="chrome", thick=.012, rim=.013):
        """An opening in the nose with a grille of flat bars ('h', 'v' or 'mesh') and a frame."""
        careful(self.body, "%s: the mouth at %s" % (self.name, outline),
                lambda k: pocket(self.body, self.M["dark"], [(x, z + .003 * k) for x, z in outline], FRONT, -3.2 - .06 * k, depth + .004 * k, .93 - .006 * k))
        y = lambda x, z: self.on((x, -3, z), FRONT).y + .025  # the surface as it was before the cut
        xs, zs = [p[0] for p in outline], [p[1] for p in outline]
        for k in range(1, n + 1) if bars in ("h", "mesh") else ():
            z = min(zs) + (max(zs) - min(zs)) * k / (n + 1)
            a, b = span(outline, z)
            pts = [(x, y(x, z), z) for x in (a + .01 + (b - a - .02) * i / 8 for i in range(9))]
            for p, q in zip(pts, pts[1:]):
                bar(self.det[bar_mat], p, q, thick, thick)
        for k in range(1, n * 2 + 2) if bars in ("v", "mesh") else ():
            x = min(xs) + (max(xs) - min(xs)) * k / (n * 2 + 2)
            a, b = span(outline, x, 0)
            bar(self.det[bar_mat], (x, y(x, a + .01), a + .01), (x, y(x, b - .01), b - .01), thick, thick)
        if frame_mat:
            pts = [(p.x, p.y) for p in resample([(x, z, 0) for x, z in outline + outline[:1]], 40)[:-1]]
            frame(self.det[frame_mat], [self.on((x, -3, z), FRONT, .006) for x, z in pts], rim)

    def skin(self):
        self.sk = Skin([self.body, self.cabin])  # as the body is now, with its openings

    def lamp(self, low, high, drl=(), eyes=(), deep=.065):
        """A headlamp on each corner, drawn from the front: eyes are (x, z, radius) projectors at the back of it."""
        det = self.det
        for s in (-1, 1):
            lo, hi = side(low, s), side(high, s)
            outline = lo + hi[::-1]
            back = max(self.on((x, -3, z), FRONT).y for x, z in outline) + deep
            careful(self.body, "%s: the lamp at %s" % (self.name, outline),
                    lambda k: pocket(self.body, self.M["dark"], [(x, z + .003 * k) for x, z in outline], FRONT, -3.2 - .06 * k, back + .004 * k, .97 - .006 * k))
            for x, z, r in eyes:
                at = (s * x, back - .02, z)
                lathe(det["chrome"], at, (0, -1, 0), [(-.02, r * .9), (.012, r * 1.12), (.02, r * 1.0), (.02, r * .82)], 0, 20)
                lathe(det["lens"], at, (0, -1, 0), [(.012, r * .82), (.032, r * .55), (.038, 0)], 0, 20)
                lathe(det["drl"], at, (0, -1, 0), [(.034, r * .42), (.040, r * .36), (.040, r * .24)], 0, 16)
            for line in drl:
                self.whole.line(det["drl"], F(side(line, s)), FRONT, .020, -.006, 16, thick=.005)
            self.whole.line(det[self.C.get("bezel", "trim")], F(outline + outline[:1]), FRONT, .020, .004, 32, thick=.005)
            self.whole.panel(det["window"], F(lo), F(hi), FRONT, .002, 12, 3)
        self.skin()

    def round_lamp(self, x, z, r, deep=.10):
        """A round lamp that looks out of the end of each fender: a painted collar, a bright ring, a glowing ring, a large projector between two small ones, a glass dome."""
        det = self.det
        for s in (-1, 1):
            c = self.on((s * x, -3, z), FRONT)
            ring = [(s * x + r * .8 * math.cos(a), z + r * .8 * math.sin(a)) for a in (2 * PI * k / 12 for k in range(12))]
            n = sum(((self.on((u, -3, v), FRONT, .02) - self.on((u, -3, v), FRONT)).normalized() for u, v in ring), Vector()).normalized()
            n = (n + Vector((0, -.12, 0))).normalized()  # a little more to the front than the fender itself
            u = Vector((1, 0, 0)).cross(n).normalized()
            w = n.cross(u).normalized()
            rim = [c + (u * math.cos(a) + w * math.sin(a)) * r * 1.05 for a in (2 * PI * k / 24 for k in range(24))]
            hits = [self.on(p, -n) for p in rim]
            c = c + n * (max((h - p).dot(n) for h, p in zip(hits, rim)) + .004)
            low = min((h - c).dot(n) for h in hits) - .02

            def do(k):
                bm = bmesh.new()
                loft(bm, [[c + n * d + (u * math.cos(a) + w * math.sin(a)) * q for a in (2 * PI * (j + .1 * k) / 32 for j in range(32))] for d, q in ((.4 + .02 * k, r * (.98 - .004 * k)), (-deep - .003 * k, r * (.95 - .004 * k)))])
                cut(self.body, bm, self.M["dark"])
            careful(self.body, "%s: the round lamp" % self.name, do)
            lathe(det["paint"], c, n, [(low, r * 1.17), (-.012, r * 1.125), (-.001, r * 1.08), (.001, r * 1.04), (-.004, r * 1.0), (-.03, r * .985)], 0, 40)
            lathe(det["chrome"], c, n, [(-.03, r * .985), (-.004, r * .985), (-.002, r * .955), (-.012, r * .93), (-.05, r * .90)], 0, 40)
            lathe(det["trim"], c, n, [(-.05, r * .90), (-.075, r * .60), (-.08, 0)], 0, 32)
            lathe(det["drl"], c, n, [(-.045, r * .89), (-.028, r * .87), (-.026, r * .80), (-.045, r * .76)], 0, 40)
            for dx, q, up in ((0, .36, 0), (-.56, .15, 0), (.56, .15, 0)):
                at = c - n * .062 + w * dx * r + u * up
                lathe(det["chrome"], at, n, [(-.01, r * q * .95), (.018, r * q * 1.16), (.024, r * q * 1.06), (.022, r * q * .92)], 0, 24)
                lathe(det["lens"], at, n, [(.014, r * q * .92), (.030, r * q * .66), (.036, r * q * .3), (.037, 0)], 0, 24)
            lathe(det["window"], c, n, [(-.004, r * .96), (r * .10, r * .86), (r * .17, r * .64), (r * .21, r * .36), (r * .225, 0)], 0, 32)
        self.skin()

    def tail_lamp(self, low, high, mirror=True):
        """Dark backing, red lens with slats and a bright rim."""
        det = self.det
        for s in (-1, 1) if mirror else (1,):
            lo, hi = side(low, s), side(high, s)
            outline = lo + hi[::-1]
            cx, cz = (sum(p[k] for p in outline) / len(outline) for k in (0, 1))
            small = lambda pts, k: [(cx + (x - cx) * k, cz + (z - cz) * (k - .06)) for x, z in pts]
            self.sk.panel(det["trim"], B(lo), B(hi), BACK, .006, 16, 3)
            a, b = small(lo, .93), small(hi, .93)
            self.sk.panel(det["tail"], B(a), B(b), BACK, .014, 16, 3)
            for t in (.33, .66):  # slats across the lens
                line = [(p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t) for p, q in zip(resample2(a, 4), resample2(b, 4))]
                self.sk.line(det["trim"], B(line), BACK, .007, .018, 10, thick=.002)
            self.sk.line(det["chrome"], B(outline + outline[:1]), BACK, .012, .012, 30, thick=.004)

    def lip(self, w, y=.10):
        """A low black spoiler along the edge of the boot, y before its end. It makes way for a spoiler from the garage."""
        y = self.ends[1] - y
        loft(self.det["wingc"], [[(x, y - .10 * (x / w) ** 2 + dy, self.on((x, y - .08, 3), TOP).z + dz) for dy, dz in ((-.10, -.006), (.04, .052), (.06, .040), (.02, -.02))] for x in (-w, -w * .54, 0, w * .54, w)])

    def diffuser(self, low, high, w, *fins):
        """The black end of the floor between the pipes, with upright fins."""
        self.sk.panel(self.det["trim"], B([(-w, low), (0, low), (w, low)]), B([(-w * .94, high), (0, high), (w * .94, high)]), BACK, .006, 20, 4)
        for x in [s * x for x in fins for s in (-1, 1)]:
            y = self.sk.on((x, 3, (low + high) / 2), BACK).y
            plate(self.det["carbon"], [(x, y - .22, low - .06), (x, y + .05, low - .01), (x, y + .045, high - .03), (x, y - .02, high)], (1, 0, 0), .013)

    def plates(self, front_z, rear_z, text):
        for d, z in ((FRONT, front_z), (BACK, rear_z)):
            f = -d[1]  # -1 on the nose, +1 on the tail
            hits = (self.sk.on((x, f * 3, z + h), d) for x in (-.17, 0, .17) for h in (-.05, 0, .05))
            y = max(f * p.y for p in hits if p) * f  # the plate sits on the furthest point behind it
            H.number(self.det, text, y, z, f)

    def badge(self, z, word, word_z, size=.06):
        det = self.det
        p, q = (self.sk.on((0, -3, z), FRONT, o) for o in (0, .02))
        n = (q - p).normalized()
        lathe(det["chrome"], p, n, [(-.01, .042), (.008, .042), (.012, .036), (.008, .034)], 0, 20)
        lathe(det["red"], p, n, [(.0075, .034), (.0085, 0)], 0, 20)
        u = Vector((1, 0, 0))
        v = n.cross(u).normalized()
        Z = [p + n * .012 + u * a + v * b for a, b in ((-.017, .017), (.017, .017), (-.017, -.017), (.017, -.017))]
        for a, b in ((0, 1), (1, 2), (2, 3)):
            bar(det["chrome"], Z[a], Z[b], .007, .004)
        lettering(det["letters"], word, size, lambda x, y: self.on((-x * 1.2, 3, word_z + y), BACK, .012))

    def handles(self, at, key="paint"):
        for s in (-1, 1):
            for y, z in at:
                d = (-s, 0, 0)
                self.sk.panel(self.det["trim"], X(s, [(y, z - .018), (y + .17, z - .012)]), X(s, [(y + .01, z + .018), (y + .16, z + .022)]), d, .004, 6, 2)
                self.sk.line(self.det[key], X(s, [(y + .015, z + .004), (y + .13, z + .008)]), d, .016, .012, 6, thick=.004)

    def lines(self, key, pts, d, width=.008, off=.005, thick=0.0, steps=34):
        self.sk.line(self.det[key], pts, d, width, off, steps, thick=thick)

    def doors(self, *outlines):
        for s in (-1, 1):
            for line in outlines:
                self.lines("trim", X(s, line), (-s, 0, 0), steps=46)

    def mirrors(self, y, z, key="paint"):
        det, dark = self.det, bmesh.new()  # a part of its own: from inside the car the other dark trim is hidden, not the mirrors
        for s in (-1, 1):
            root = self.on((s * 2, y, z), (-s, 0, 0))
            tip = min(abs(root.x) + .28, 1.09)  # 2.2 m is all the width a car may have
            cz = z + .095
            shape = ((-.095, -.004), (-.062, .052), (.048, .070), (.064, -.046), (-.050, -.052))  # a pointed front, a flat back
            loft(dark if key == "trim" else det[key], [[(s * x, y + dy * k, cz + dz * k) for dy, dz in shape] for x, k in ((tip - .215, .55), (tip - .17, .95), (tip - .05, 1.0), (tip, .70))])
            box(det["chrome"], (s * (tip - .10), y + .064, cz + .006), (.15, .004, .078))
            bar(det["amber"], (s * (tip - .17), y - .086, cz), (s * (tip - .03), y - .080, cz), .008, .014)
            bar(dark, root - Vector((s * .04, 0, .005)), (s * (tip - .18), y, cz - .035), .085, .032)
        obj("Mirror_Body", dark, self.M["trim"])

    def exhaust(self, x, z, r, sides=20, out=0.0):
        """A tip each side in an eight-cornered bright surround. out: past the body, for a bumper in front of it."""
        det = self.det
        for s in (-1, 1):
            y = self.sk.on((s * x, 3, z), BACK).y + out
            ring = [(s * x + a * r, y + .014, z + b * r) for a, b in ((-1.34, -.7), (-.9, -1.3), (.9, -1.3), (1.34, -.7), (1.34, .7), (.9, 1.3), (-.9, 1.3), (-1.34, .7))]
            box(det["trim"], (s * x, y - .008, z), (r * 2.5, .026, r * 2.4))
            for p, q in zip(ring, ring[1:] + ring[:1]):
                bar(det["chrome"], p, q, .016, .016)
            lathe(det["titan"], (s * x, y - .09, z), (0, 1, 0), [(0, r * .7), (.10, r), (.135, r * 1.06), (.135, r * .84), (.03, r * .72)], 0, sides)
            lathe(det["trim"], (s * x, y + .015, z), (0, 1, 0), [(0, r * .73), (.001, 0)], 0, sides)  # the dark inside, ahead of the paint

    def splitter(self, key, z, pts):
        """A blade under the nose or tail; pts: the right half of the outline (x, y) from the middle out."""
        ring = [(-x, y, z) for x, y in pts[::-1]] + [(x, y, z) for x, y in pts if x]
        plate(self.det[key], ring, (0, 0, 1), .02)

    def bumper(self, f, z, h, key="trim", w=1.9, deep=.12):
        """A beam across the nose (f = -1) or the tail (f = 1), corners turned in."""
        y = self.ends[0] if f < 0 else self.ends[1]
        half = w / 2
        loft(self.det[key], [[(x, y - f * back + f * dy, z + dz) for dy, dz in ((-deep, -h / 2), (.03, -h / 2 + .02), (.05, 0), (.03, h / 2 - .02), (-deep, h / 2))]
                             for x, back in ((-half, .16), (-half * .78, .02), (0, 0), (half * .78, .02), (half, .16))])

    def fittings(self):
        det, C = self.det, self.C
        fy, fr, _, ry, rr, _, track = C["wheels"]
        floor = C["body"][3][2]
        hit = lambda p, d, off=0.0: self.sk.on(p, d, off)
        low, _ = C["screen"]
        yb = self.on((0, -3, low[0][1] + .02), FRONT).y  # the cowl: a dark tray at the foot of the windscreen
        if C.get("cowl"):  # right along the edge of the glass
            foot = [(x / 10 * C["cowl"], self.on((x / 10 * C["cowl"], -3, low[0][1] - .004), FRONT).y - .034) for x in range(-10, 11)]
            self.sk.line(det["trim"], U(foot), TOP, .075, .004, 40)
        else:
            self.sk.line(det["trim"], U([(-.66, yb - .01), (-.3, yb - .075), (0, yb - .09), (.3, yb - .075), (.66, yb - .01)]), TOP, .085, .004, 40)
        if C.get("skirt", True):  # diffuser: a dark panel that rises to the tail, fins under it
            y1 = self.ends[1]
            rise = ((y1 - .55, floor + .01), (y1 - .28, floor + .06), (y1 - .07, floor + .15))
            loft(det["carbon"], [[(x, y, z + h) for x, h in ((-.62, -.012), (.62, -.012), (.62, .012), (-.62, .012))] for y, z in rise])
            for x in (-.46, -.16, .16, .46):
                loft(det["carbon"], [[(x + dx, y, z + h) for dx, h in ((-.008, -drop), (.008, -drop), (.008, 0), (-.008, 0))] for (y, z), drop in zip(rise, (.008, .045, .075))])
        for s in (-1, 1):
            if C.get("skirt", True):  # a blade along the sill
                a, b = fy + fr + .12, ry - rr - .12
                pts = [hit((s * 2, a + (b - a) * k / 8, floor + .05), (-s, 0, 0)) for k in range(9)]
                loft(det["carbon"], [[p + Vector((-s * .03, 0, -.045)), p + Vector((s * w, 0, -.040)), p + Vector((s * (w + .012), 0, -.012)), p + Vector((-s * .03, 0, .012))]
                                     for p, w in zip(pts, (.01, .035, .045, .045, .045, .045, .045, .035, .01))])
            for d, z, xs in ((FRONT, C.get("sensors", (floor + .17,))[0], (.30, C.get("sensors", (0, .66))[1])), (BACK, floor + .20, (.34, .68))):  # parking sensors
                for x in xs:
                    p = hit((s * x, d[1] * -3, z), d, .001)
                    if p:
                        lathe(det["trim"], p, -Vector(d), [(-.01, .022), (.004, .020), (.006, 0)], 0, 10)
            if C.get("marker", True):
                p = hit((s * 2, fy + fr + .20, floor + .36), (-s, 0, 0), .004)  # side marker
                bar(det["amber"], p, p + Vector((0, .10, .006)), .012, .022)
            p = C.get("reflector", True) and hit((s * .58, 3, floor + .13), BACK, .008)
            if p:
                bar(det["red"], p - Vector((.075, 0, 0)), p + Vector((.075, 0, 0)), .012, .024)
        at = C.get("cap", (ry + .10, C["body"][-4][8] - .17))
        p, q = (hit((2, *at), (-1, 0, 0), o) for o in (.0, .02))  # fuel cap, closed and flush
        n = (q - p).normalized()
        lathe(det["trim"], p, n, [(-.02, .080), (.003, .078), (.0035, .068), (.002, .0)], 0, 20)
        lathe(det["paint"], p, n, [(-.02, .066), (.006, .062), (.008, .0)], 0, 20)
        if C.get("fin"):  # aerial
            y = C["fin"]
            z = hit((0, y, 3), TOP).z
            plate(det["paint"], [(0, y - .16, z - .02), (0, y + .08, z + .095), (0, y + .13, z + .095), (0, y + .11, z - .02)], (1, 0, 0), .022)

    def done(self, **limits):
        det, C = self.det, self.C
        self.fittings()
        for o in (self.body, self.cabin):  # no slit and no hole left in the shell
            assert open_edges(o) == 0, "%s: %s has %d open edges" % (self.name, o.name, open_edges(o))
        roof = max(r[7] for r in C["cabin"])
        assert max(v.co.z for v in self.cabin.data.vertices) > roof - .08 and len(self.cabin.data.polygons) > 300, "%s: the cabin is gone" % self.name
        cal = bmesh.new()
        fy, fr, fw, ry, rr, rw, track = C["wheels"]
        for key, (s, y, r, w) in self.WH.items():
            hub, disc = H.wheel(key, s, y, r, w, self.track(y), C["rim"], self.M)
            back = 0 if y < 0 else PI
            rings = []
            for k in range(9):
                a = back + (k / 8 * 2 - 1) * .50
                r0, r1 = r * (.40 if 0 < k < 8 else .46), r * .60
                rings.append([(hub.x + s * (disc + x), y + q * math.cos(a), r + q * math.sin(a)) for q, x in ((r0, -.05), (r1, -.05), (r1, .016), (r1 * .96, .026), (r0, .026))])
            loft(cal, rings)
        obj("Caliper", cal, self.M["caliper"])
        mats = dict(wing="paint", wingc="carbon")
        for k, bm in det.items():
            if bm.faces:
                obj(NAMES[k], bm, self.M[mats.get(k, k)])
            else:
                bm.free()
        H.finish(self.name, **limits)


# ---------------- the cars, slowest first ----------------
# body: y, then (x, z) of floor edge, lower side, widest line, shoulder, inner fender, z of the centre.  cabin: y, base, middle, roof edge (x, z), z of the centre.
# wheels: front y, radius, width, rear y, radius, width, outer face.  room: front, back, floor, top of the cockpit.
SARDAR = dict(paint=(.74, .74, .71), second=(.015, .016, .018), rim_color=(.018, .019, .022), caliper=(.05, .05, .055), rim="six", flare=.035, gap=.055, haunch=(.012, .018), round=(.30, .06, .05), skirt=False, fin=1.5,
              body=[(-2.35, .74, .42, .86, .48, .88, .86, .84, 1.00, .50, 1.04, 1.05), (-2.20, .86, .36, .96, .45, .98, .90, .92, 1.08, .58, 1.10, 1.12),
                    (-1.80, .90, .34, 1.00, .44, 1.02, .95, .95, 1.14, .62, 1.15, 1.18), (-1.00, .90, .34, .99, .44, 1.00, .98, .94, 1.19, .62, 1.19, 1.22),
                    (0.0, .90, .34, .98, .44, 1.00, .98, .95, 1.20, .64, 1.20, 1.21), (1.40, .90, .34, 1.01, .45, 1.03, .98, .95, 1.20, .64, 1.20, 1.21),
                    (2.15, .88, .38, .98, .48, 1.00, .98, .94, 1.20, .62, 1.20, 1.21), (2.35, .82, .45, .92, .52, .94, .96, .90, 1.16, .55, 1.18, 1.19)],
              cabin=[(-1.05, .80, 1.10, .78, 1.14, .66, 1.17, 1.19), (-.75, .90, 1.14, .85, 1.40, .74, 1.62, 1.65), (-.35, .92, 1.14, .87, 1.55, .76, 1.85, 1.89),
                     (.60, .92, 1.14, .87, 1.56, .77, 1.89, 1.93), (1.80, .92, 1.14, .86, 1.55, .75, 1.86, 1.90), (2.18, .91, 1.14, .85, 1.50, .74, 1.81, 1.85), (2.30, .88, 1.14, .82, 1.44, .70, 1.70, 1.74)],
              chaikin=(1, .20), sweep=(.20, 3.0, .08), wheels=(-1.45, .42, .30, 1.40, .42, .30, 1.04), room=(-.75, 2.0, .55, 1.40), lift=.32, back_seat=.85,
              windows=[([(-.70, 1.31), (.04, 1.31)], [(-.36, 1.72), (.04, 1.73)]), ([(.17, 1.31), (1.02, 1.31)], [(.17, 1.73), (1.02, 1.73)]), ([(1.15, 1.31), (1.90, 1.34)], [(1.15, 1.73), (1.84, 1.68)])],
              screen=([(-.72, 1.29), (0, 1.29), (.72, 1.29)], [(-.63, 1.73), (0, 1.77), (.63, 1.73)]), rear=([(-.70, 1.33), (.70, 1.33)], [(-.62, 1.70), (.62, 1.70)]))


def sardar(c):
    # one wide black honeycomb, a bright bar across it with the name, black louvres under slim lamps
    mouth = [(-.48, .60), (.48, .60), (.58, .76), (.55, 1.03), (-.55, 1.03), (-.58, .76)]
    c.mouth(mouth, -2.16, "mesh", 6, "trim", "trim", .014, .034)
    c.mouth([(-.62, .47), (.62, .47), (.54, .56), (-.54, .56)], -2.18, "v", 4, "trim", "trim")
    nose = lambda x, z: c.on((x, -3, z), FRONT).y
    across = [-.56 + .14 * k for k in range(9)]
    c.skin()
    c.lamp([(.62, .91), (.86, .92)], [(.59, 1.02), (.87, 1.01)], [[(.61, .935), (.84, .945)], [(.84, .945), (.85, .99)]], [(x, .985, .019) for x in (.66, .72, .78)])
    for a_, b_ in zip(across, across[1:]):
        bar(c.det["chrome"], (a_, nose(a_, .90) - .012, .90), (b_, nose(b_, .90) - .012, .90), .02, .062)
    y = nose(0, .90) - .03
    box(c.det["trim"], (0, y, .90), (.46, .022, .092))
    lettering(c.det["chrome"], "SARDAR", .068, lambda a, b: (a, y - .0125, .90 + b), fine=3, fat=.03)
    for s in (-1, 1):
        for k in range(5):  # louvres beside the grille
            z = .56 + k * .062
            bar(c.det["trim"], (s * .64, nose(s * .64, z) - .006, z), (s * .86, nose(s * .86, z) - .006, z + .012), .026, .030)
    c.tail_lamp([(.48, .99), (.90, .99)], [(.45, 1.12), (.91, 1.13)])
    c.bumper(-1, .50, .18, "trim", 1.92, .18)
    c.bumper(1, .52, .18, "trim", 1.92, .18)
    c.splitter("metal", .40, [(0, -2.40), (.50, -2.37), (.62, -2.18)])
    c.plates(.45, .74, "LEC 205")
    c.badge(1.075, "SARDAR", .91, .085)
    lettering(c.det["trim"], "SARDAR", .085, lambda a, b: c.on((-a * 1.2, 3, .91 + b), BACK, .017))  # in black: the body is white
    c.doors([(-.90, 1.12), (-.93, .70), (-.82, .46), (.08, .46), (.10, 1.18)], [(.10, .46), (.85, .46), (1.00, .85), (1.08, 1.18)])
    c.handles([(-.20, 1.05), (.72, 1.05)], "trim")
    c.lines("chrome", B([(-.43, 1.065), (.43, 1.065)]), BACK, .03, .004, .006)
    for s in (-1, 1):
        c.lines("trim", U([(s * .66, -1.02), (s * .62, -1.7), (s * .50, -2.16)]), TOP)
        c.lines("paint", U([(s * .30, -1.0), (s * .28, -1.6), (s * .30, -2.12)]), TOP, .07, .0, .018)  # hood ribs
        loft(c.det["trim"], [[(s * x, y, z) for x, z in ((.90, .36), (1.08, .34), (1.09, .39), (.90, .43))] for y in (-.94, .90)])  # side step
        bar(c.det["trim"], (s * .66, -.30, 2.00), (s * .66, 1.90, 2.00), .06, .042)  # roof rails
        for y in (-.25, .80, 1.85):
            bar(c.det["trim"], (s * .66, y, 1.86), (s * .66, y, 2.00), .06, .08)
    for y in (.25, 1.40):  # cross bars
        bar(c.det["trim"], (-.66, y, 2.005), (.66, y, 2.005), .07, .03)
    y = c.on((0, 3, 1.80), BACK).y
    plate(c.det["trim"], [(-.62, y - .16, 1.83), (.62, y - .16, 1.83), (.55, y + .10, 1.79), (-.55, y + .10, 1.79)], (0, 0, 1), .03)  # spoiler over the back window
    c.mirrors(-.82, 1.30, "trim")
    c.exhaust(.55, .43, .045, out=.05)


FAULAD = dict(paint=(.028, .031, .036), second=(.012, .012, .013), rim_color=(.014, .015, .017), caliper=(.62, .012, .01), rim="pairs6", flare=.055, gap=.055, haunch=(.006, .008), round=(.22, .04, .04), skirt=False, roof_edge=(1, .10),
              body=[(-2.22, .78, .44, .90, .48, .92, .90, .90, 1.08, .55, 1.09, 1.09), (-2.12, .88, .38, .94, .46, .96, .95, .94, 1.14, .60, 1.15, 1.15),
                    (-1.00, .88, .36, .94, .44, .96, .98, .94, 1.20, .60, 1.20, 1.21), (2.00, .88, .36, .94, .44, .96, .98, .94, 1.20, .60, 1.20, 1.21),
                    (2.14, .84, .42, .92, .48, .94, .96, .92, 1.18, .58, 1.19, 1.19)],
              cabin=[(-.98, .86, 1.14, .86, 1.18, .83, 1.22, 1.23), (-.74, .90, 1.14, .88, 1.55, .83, 1.90, 1.93), (.60, .90, 1.14, .88, 1.55, .83, 1.90, 1.94),
                     (1.98, .90, 1.14, .88, 1.55, .83, 1.90, 1.93), (2.10, .89, 1.14, .86, 1.53, .80, 1.85, 1.88)],
              chaikin=(1, .08), sweep=(.08, 4.0, .04), wheels=(-1.42, .42, .31, 1.36, .42, .31, 1.03), room=(-.72, 1.90, .55, 1.40), lift=.32, back_seat=.80,
              windows=[([(-.66, 1.32), (.04, 1.32)], [(-.58, 1.76), (.04, 1.76)]), ([(.17, 1.32), (1.00, 1.32)], [(.17, 1.76), (1.00, 1.76)]), ([(1.14, 1.32), (1.84, 1.32)], [(1.14, 1.76), (1.84, 1.76)])],
              screen=([(-.74, 1.33), (0, 1.33), (.74, 1.33)], [(-.72, 1.77), (0, 1.79), (.72, 1.77)]), rear=([(-.66, 1.36), (.66, 1.36)], [(-.64, 1.72), (.64, 1.72)]))


def faulad(c):
    # a narrow grille of upright bright slats between two round lamps with a ring of light
    c.mouth([(-.50, .74), (.50, .74), (.54, .80), (.54, 1.04), (.50, 1.08), (-.50, 1.08), (-.54, 1.04), (-.54, .80)], -2.03, "v", 11, "chrome", "metal", .010, .020)
    c.skin()
    ring = [(.75 + .12 * math.cos(2 * PI * k / 12), .93 + .12 * math.sin(2 * PI * k / 12)) for k in range(12)]
    c.lamp(ring[6:] + ring[:1], ring[6::-1], [], [(.75, .93, .062)])
    for s in (-1, 1):
        y = c.on((s * .75, -3, .93), FRONT).y - .02
        frame(c.det["drl"], [Vector((s * .75 + .112 * math.cos(2 * PI * k / 24), y, .93 + .112 * math.sin(2 * PI * k / 24))) for k in range(24)], .016)
        frame(c.det["chrome"], [Vector((s * .75 + .14 * math.cos(2 * PI * k / 24), y + .01, .93 + .14 * math.sin(2 * PI * k / 24))) for k in range(24)], .010)
        z = c.on((s * .78, -1.90, 3), TOP).z  # indicator pods on the fenders
        loft(c.det["trim"], [[(s * .78 + x, y_, z + h) for x, h in ((-.06, -.02), (.06, -.02), (.04, k), (-.04, k))] for y_, k in ((-2.00, .02), (-1.94, .07), (-1.80, .075))])
        bar(c.det["amber"], (s * .75, -1.992, z + .025), (s * .81, -1.992, z + .025), .012, .022)
        for y_ in (-.80, .14):
            for h in (.68, 1.08):
                p = c.sk.on((s * 2, y_, h), (-s, 0, 0), .014)
                box(c.det["trim"], p, (.03, .12, .045))
    c.tail_lamp([(.66, .66), (.86, .66)], [(.66, .76), (.86, .76)])
    c.bumper(-1, .55, .22, "trim", 1.90, .18)
    c.bumper(1, .55, .20, "trim", 1.90, .18)
    c.splitter("metal", .43, [(0, -2.30), (.46, -2.28), (.60, -2.05)])
    c.plates(.56, .50, "LEC 225")
    c.badge(1.135, "FAULAD", .93, .065)
    c.doors([(-.84, 1.14), (-.84, .46), (.10, .46), (.10, 1.18)], [(.10, .46), (.90, .46), (1.06, .95), (1.06, 1.18)])
    c.handles([(-.18, 1.04), (.68, 1.04)], "trim")
    nose = c.sk.on((0, -3, .55), FRONT).y - .07
    for z in (.44, .66):  # the guard in front of the bumper: two rails and four posts
        bar(c.det["trim"], (-.82, nose, z), (.82, nose, z), .05, .05)
    for s in (-1, 1):
        for x in (.36, .82):
            bar(c.det["trim"], (s * x, nose, .42), (s * x, nose, .69), .055, .055)
        bar(c.det["trim"], (s * .82, nose, .66), (s * .92, nose + .30, .66), .05, .05)
        c.lines("trim", U([(s * .70, -1.02), (s * .70, -2.10)]), TOP)
        c.lines("trim", X(s, [(-.90, .92), (.0, .92), (.84, .92)]), (-s, 0, 0), .055, .004, .014)  # rubbing strip
        c.lines("trim", X(s, [(1.18, .92), (1.90, .92)]), (-s, 0, 0), .055, .004, .014)
        bar(c.det["trim"], (s * .97, -.95, .40), (s * .97, .90, .40), .17, .045)  # running board with a bright tube along it
        bar(c.det["chrome"], (s * 1.055, -.96, .41), (s * 1.055, .91, .41), .045, .045)
        box(c.det["trim"], (s * .88, .565, .355), (.10, .24, .09))  # what the pipes hang from
        for y_ in (.50, .63):  # the pipes come out of the side, ahead of the rear wheel
            lathe(c.det["titan"], (s * .86, y_, .30), (s, 0, 0), [(0, .05), (.19, .055), (.215, .060), (.215, .048), (.10, .042)], 0, 16)
            lathe(c.det["trim"], (s * 1.02, y_, .30), (s, 0, 0), [(0, .047), (.001, 0)], 0, 16)
    for x in (-.55, -.33, -.11, .11, .33, .55):  # ribs along the roof
        c.lines("trim", U([(x, -.45), (x, 1.85)]), TOP, .03, .002, .010, 24)
    bar(c.det["red"], (-.22, 2.07, 1.86), (.22, 2.07, 1.86), .02, .025)  # third brake light
    c.mirrors(-.80, 1.30, "trim")
    # the spare on the tail door, under a hard cover with a bright rim
    y = c.sk.on((0, 3, 1.02), BACK).y
    bm = bmesh.new()
    lathe(bm, (0, y, 1.02), (0, 1, 0), [(.02, .34), (.02, .405), (.22, .405), (.25, .385)], 1, 40)
    lathe(bm, (0, y, 1.02), (0, 1, 0), [(.25, .385), (.262, .30), (.268, .10), (.268, 0)], 0, 40)
    obj("Spare", bm, c.M["trim"], c.M["chrome"])
    lathe(c.det["chrome"], (0, y + .268, 1.02), (0, 1, 0), [(0, .075), (.012, .07), (.012, .058), (0, .055)], 0, 28)
    lettering(c.det["chrome"], "FAULAD", .055, lambda a, b: (-a, y + .272, .87 + b), fine=3)


NAWAB = dict(paint=(.012, .013, .02), second=(.36, .26, .13), rim_color=(.66, .67, .70), caliper=(.03, .03, .035), rim="slots", seal="chrome", bezel="chrome", fin=1.62,
             body=[(-2.46, .72, .20, .84, .28, .85, .66, .80, .80, .50, .84, .85), (-2.28, .86, .16, .94, .27, .95, .68, .89, .87, .58, .90, .91),
                   (-1.90, .90, .15, .98, .28, .99, .70, .92, .93, .62, .94, .96), (-1.00, .90, .15, .97, .28, .99, .74, .91, .99, .64, 1.00, 1.02),
                   (0.0, .90, .15, .96, .28, .98, .76, .90, 1.02, .66, 1.03, 1.04), (1.55, .90, .16, 1.00, .32, 1.02, .78, .92, 1.04, .66, 1.05, 1.06),
                   (2.20, .86, .22, .96, .38, .97, .78, .89, 1.02, .62, 1.04, 1.05), (2.46, .76, .32, .86, .46, .87, .74, .81, .94, .52, .97, .98)],
             cabin=[(-1.00, .74, .90, .72, .94, .62, .98, 1.00), (-.65, .82, .96, .78, 1.10, .64, 1.22, 1.24), (-.15, .84, .98, .79, 1.22, .65, 1.44, 1.47),
                    (.50, .85, .98, .79, 1.26, .65, 1.49, 1.52), (1.20, .84, .98, .78, 1.24, .63, 1.45, 1.48), (1.65, .82, .98, .75, 1.16, .60, 1.32, 1.35), (2.10, .76, 1.00, .68, 1.04, .54, 1.08, 1.09)],
             chaikin=(2, .26), sweep=(.26, 2.6, .12), wheels=(-1.56, .385, .29, 1.55, .385, .29, 1.01), room=(-.72, 1.55, .36, 1.07), back_seat=.92,
             windows=[([(-.64, 1.09), (.12, 1.11)], [(-.28, 1.32), (.12, 1.39)]), ([(.26, 1.11), (1.02, 1.12)], [(.26, 1.40), (1.02, 1.39)]), ([(1.15, 1.12), (1.50, 1.14)], [(1.15, 1.36), (1.34, 1.30)])],
             screen=([(-.66, 1.07), (0, 1.07), (.66, 1.07)], [(-.53, 1.38), (0, 1.42), (.53, 1.38)]), rear=([(-.58, 1.13), (.58, 1.13)], [(-.49, 1.38), (.49, 1.38)]))


def nawab(c):
    c.mouth([(-.30, .40), (.30, .40), (.40, .56), (.37, .76), (.28, .80), (-.28, .80), (-.37, .76), (-.40, .56)], -2.24, "v", 5, "chrome", "chrome", .016, .026)
    c.mouth([(-.62, .22), (.62, .22), (.52, .33), (-.52, .33)], -2.24, "h", 2, "chrome", "trim")
    c.skin()
    c.lamp([(.45, .65), (.80, .675)], [(.44, .775), (.81, .785)], [[(.47, .76), (.64, .765), (.79, .772)]], [(.53, .71, .034), (.63, .712, .034), (.73, .718, .034)])
    c.tail_lamp([(.44, .80), (.80, .78)], [(.44, .87), (.79, .86)])
    c.sk.line(c.det["chrome"], B([(-.44, .835), (.44, .835)]), BACK, .03, .006, 20, thick=.004)
    c.lip(.70)
    c.sk.line(c.det["chrome"], F([(-.86, .34), (-.66, .345), (-.56, .36)]), FRONT, .02, .006, 12, thick=.004)
    c.sk.line(c.det["chrome"], F([(.56, .36), (.66, .345), (.86, .34)]), FRONT, .02, .006, 12, thick=.004)
    c.plates(.365, .58, "LEC 250")
    c.badge(.84, "NAWAB", .70, .07)
    c.doors([(-.84, 1.02), (-.92, .60), (-.82, .26), (.19, .26), (.19, 1.05)], [(.19, .26), (1.10, .26), (1.16, .58), (1.38, .82), (1.38, 1.07)])
    c.handles([(-.08, .90), (.82, .91)], "chrome")
    for s in (-1, 1):
        d = (-s, 0, 0)
        c.lines("chrome", X(s, [(-2.20, .72), (-1.0, .80), (.4, .83), (1.6, .85), (2.30, .80)]), d, .016, .006, .004, 90)  # waist line
        c.lines("chrome", X(s, [(-1.10, .235), (0, .235), (1.08, .24)]), d, .06, .004, .006)
        c.lines("trim", U([(s * .66, -1.0), (s * .58, -1.8), (s * .42, -2.34)]), TOP)
        c.lines("chrome", U([(s * .40, -1.0), (s * .34, -1.7), (s * .26, -2.36)]), TOP, .012, .004, .004)
    c.sk.panel(c.det["second"], U([(-.34, -1.02), (0, -1.02), (.34, -1.02)]), U([(-.23, -2.36), (0, -2.38), (.23, -2.36)]), TOP, .004, 14, 20)  # two-tone hood
    c.sk.panel(c.det["second"], U([(-.52, .02), (0, -.02), (.52, .02)]), U([(-.50, 1.06), (.50, 1.06)]), TOP, .006, 14, 12)  # and roof
    c.sk.line(c.det["chrome"], U([(0, -1.0), (0, -1.8), (0, -2.40)]), TOP, .02, .008, 40, thick=.004)
    c.mirrors(-.70, .98, key="second")
    c.exhaust(.52, .40, .07, 24)
    c.diffuser(.35, .47, .40, .12, .28)


BADSHAH = dict(paint=(.008, .024, .125), second=(.50, .505, .53), rim_color=(.70, .71, .74), caliper=(.03, .03, .035), rim="slots", fin=1.55, seal="chrome", bezel="chrome", two_tone=True, round=(.34, .07, .06),
               body=[(-2.50, .78, .24, .90, .32, .91, .74, .86, .94, .56, .98, .99), (-2.34, .88, .19, .95, .31, .97, .76, .91, .99, .62, 1.03, 1.04),
                     (-1.90, .90, .17, .98, .31, .99, .78, .93, 1.02, .64, 1.05, 1.07), (-1.00, .90, .17, .97, .31, .99, .80, .92, 1.07, .66, 1.09, 1.11),
                     (0.0, .90, .17, .96, .31, .98, .81, .91, 1.09, .68, 1.11, 1.12), (1.55, .90, .18, .99, .34, 1.01, .81, .92, 1.09, .68, 1.11, 1.12),
                     (2.20, .86, .24, .96, .40, .97, .78, .89, 1.04, .62, 1.06, 1.07), (2.50, .76, .34, .86, .48, .87, .72, .80, .93, .50, .96, .97)],
               cabin=[(-.95, .76, .98, .74, 1.02, .66, 1.07, 1.09), (-.62, .84, 1.04, .81, 1.20, .70, 1.36, 1.38), (-.20, .86, 1.06, .82, 1.34, .72, 1.58, 1.61),
                      (.50, .87, 1.06, .82, 1.36, .72, 1.63, 1.66), (1.30, .86, 1.06, .81, 1.34, .70, 1.60, 1.63), (1.80, .84, 1.06, .79, 1.28, .67, 1.48, 1.51), (2.12, .80, 1.04, .72, 1.12, .58, 1.17, 1.18)],
               chaikin=(1, .20), sweep=(.14, 3.0, .08), wheels=(-1.60, .40, .29, 1.58, .40, .29, 1.02), room=(-.70, 1.60, .36, 1.14), back_seat=.95, lift=.08,
               windows=[([(-.60, 1.18), (.08, 1.19)], [(-.28, 1.45), (.08, 1.51)]), ([(.22, 1.19), (1.04, 1.20)], [(.22, 1.52), (1.02, 1.51)]), ([(1.15, 1.20), (1.52, 1.21)], [(1.14, 1.50), (1.30, 1.45)])],
               screen=([(-.68, 1.15), (0, 1.15), (.68, 1.15)], [(-.58, 1.50), (0, 1.54), (.58, 1.50)]), rear=([(-.54, 1.21), (.54, 1.21)], [(-.46, 1.43), (.46, 1.43)]))


def badshah(c):
    # a temple front: upright bars in a bright frame, a plate under it, slim lamps ringed with light
    c.mouth([(-.35, .44), (.35, .44), (.35, .87), (0, .90), (-.35, .87)], -2.28, "v", 9, "chrome", "chrome", .011, .036)
    c.mouth([(-.80, .235), (.80, .235), (.80, .32), (-.80, .32)], -2.34, "mesh", 2, "trim", "trim", .007, .010)
    c.skin()
    c.lamp([(.47, .66), (.84, .67)], [(.47, .80), (.84, .80)], [[(.485, .675), (.825, .685), (.825, .787), (.485, .787), (.485, .675)]], [(.58, .73, .038), (.72, .733, .030)])
    c.tail_lamp([(.64, .58), (.79, .58)], [(.65, .84), (.78, .83)])
    c.lines("chrome", F([(-.82, .335), (-.40, .34)]), FRONT, .012, .006, .004, 12)
    c.lines("chrome", F([(.40, .34), (.82, .335)]), FRONT, .012, .006, .004, 12)
    c.lines("chrome", F([(-.84, .215), (0, .215), (.84, .215)]), FRONT, .012, .006, .004, 40)
    c.sk.panel(c.det["second"], B([(-.60, .50), (.60, .50)]), B([(-.60, .90), (.60, .90)]), BACK, .004, 18, 8)  # silver boot lid
    c.sk.panel(c.det["second"], U([(-.60, 2.08), (.60, 2.08)]), U([(-.60, 2.46), (.60, 2.46)]), TOP, .004, 18, 8)
    c.lines("chrome", B([(-.60, .495), (.60, .495)]), BACK, .018, .006, .004)
    y = c.sk.on((0, 3, .835), BACK).y
    bar(c.det["chrome"], (-.34, y + .012, .835), (.34, y + .012, .835), .035, .026)  # the handle over the plate
    c.plates(.345, .70, "LEC 260")
    c.badge(.955, "BADSHAH", .575, .055)
    c.lip(.60)
    c.diffuser(.37, .47, .42, .12, .29)
    lettering(c.det["trim"], "BADSHAH", .055, lambda a, b: c.on((-a * 1.2, 3, .575 + b), BACK, .017))
    c.doors([(-.86, 1.07), (-.94, .62), (-.84, .28), (.15, .28), (.15, 1.12)], [(.15, .28), (1.20, .28), (1.28, .62), (1.46, .86), (1.46, 1.11)])
    c.handles([(-.05, .95), (.18, .95)], "chrome")  # side by side: the back doors open the other way
    for s in (-1, 1):
        d = (-s, 0, 0)
        c.lines("chrome", X(s, [(-1.15, .265), (0, .265), (1.14, .27)]), d, .022, .004, .006)
        c.lines("second", X(s, [(-2.20, .90), (-1.0, .985), (.4, 1.01), (1.6, 1.0), (2.30, .92)]), d, .007, .004, 0, 90)  # a coach line drawn by hand
        c.lines("chrome", X(s, [(-1.02, .62), (-1.02, .76)]), d, .030, .008, .005, 4)
        c.lines("chrome", X(s, [(-2.16, .72), (-2.06, .725)]), d, .034, .006, .004, 4)  # side marker
        c.lines("trim", U([(s * .665, -.98), (s * .512, -1.7), (s * .36, -2.42)]), TOP, .006, .004)
        y = c.sk.on((s * .60, 3, .36), BACK).y  # wide flat pipes in the bumper
        edge = [(s * x, y + .012, z) for x, z in ((.49, .325), (.70, .325), (.72, .36), (.70, .395), (.52, .395), (.49, .37))]
        plate(c.det["trim"], [(x, y + .004, z) for x, _, z in edge], (0, 1, 0), .02)
        for p, q in zip(edge, edge[1:] + edge[:1]):
            bar(c.det["chrome"], p, q, .014, .014)
    c.sk.panel(c.det["second"], U([(-.66, -.98), (0, -.98), (.66, -.98)]), U([(-.355, -2.42), (0, -2.45), (.355, -2.42)]), TOP, .004, 16, 22)  # silver bonnet
    c.lines("chrome", U([(0, -1.0), (0, -2.40)]), TOP, .008, .006, .004, 40)
    top = c.sk.on((0, -2.36, 3), TOP)  # a falcon with open wings on the bonnet's edge
    lathe(c.det["chrome"], top, (0, 0, 1), [(-.01, .022), (.012, .018), (.020, .008), (.050, .009), (.066, .010), (.080, .005), (.084, 0)], 0, 14)
    for s in (-1, 1):
        plate(c.det["chrome"], [top + Vector(q) for q in ((0, -.010, .040), (s * .020, .012, .066), (s * .040, .050, .094), (s * .030, .046, .066), (s * .010, .020, .040))], (s * .3, -1, .3), .005)
    c.sk.panel(c.det["trim"], U([(-.42, .14), (.42, .14)]), U([(-.42, .95), (.42, .95)]), TOP, .005, 14, 14)  # glass in the roof
    c.lines("trim", U([(-.42, .14), (.42, .14), (.42, .95), (-.42, .95), (-.42, .14)]), TOP, .018, .008, .003, 60)
    c.lines("trim", U([(0, .14), (0, .95)]), TOP, .010, .008, .003, 20)
    c.mirrors(-.64, 1.08)


SHAHANSHAH = dict(paint=(.30, .31, .33), second=(.012, .012, .014), rim_color=(.03, .031, .035), caliper=(.55, .02, .015), rim="mesh", haunch=(.028, .03),
                  body=[(-2.40, .68, .15, .78, .24, .79, .50, .72, .62, .46, .66, .67), (-2.15, .86, .13, .94, .25, .95, .55, .87, .74, .56, .76, .78),
                        (-1.52, .90, .13, 1.00, .27, 1.02, .62, .93, .88, .62, .86, .89), (-.60, .90, .13, .96, .28, .97, .66, .89, .91, .64, .93, .95),
                        (.40, .90, .13, .95, .28, .96, .68, .88, .93, .64, .95, .96), (1.30, .90, .15, 1.02, .32, 1.05, .74, .93, 1.00, .62, .98, .98),
                        (1.95, .85, .20, .97, .40, .99, .72, .90, .95, .58, .95, .96), (2.30, .74, .32, .86, .46, .87, .68, .80, .84, .50, .86, .87)],
                  cabin=[(-.55, .70, .84, .68, .88, .58, .92, .94), (-.15, .80, .90, .74, 1.02, .60, 1.14, 1.16), (.35, .82, .90, .75, 1.12, .58, 1.30, 1.33),
                         (.90, .80, .92, .72, 1.12, .55, 1.29, 1.32), (1.40, .74, .94, .65, 1.06, .48, 1.16, 1.18), (1.95, .62, .90, .52, .94, .38, .96, .97)],
                  chaikin=(2, .24), sweep=(.34, 2.0, .16), wheels=(-1.50, .37, .29, 1.30, .38, .33, 1.03), room=(-.45, 1.30, .36, 1.00),
                  windows=[([(-.18, 1.02), (.60, 1.03), (1.20, 1.06)], [(.10, 1.14), (.55, 1.22), (1.04, 1.16)])],
                  screen=([(-.62, .99), (0, .99), (.62, .99)], [(-.50, 1.22), (0, 1.26), (.50, 1.22)]), rear=([(-.48, 1.06), (.48, 1.06)], [(-.40, 1.19), (.40, 1.19)]))


def shahanshah(c):
    c.mouth([(-.34, .26), (.34, .26), (.50, .40), (.42, .55), (.24, .59), (-.24, .59), (-.42, .55), (-.50, .40)], -2.18, "mesh", 4, "chrome", "chrome", .008, .020)
    for s in (-1, 1):
        c.mouth(side([(.56, .24), (.70, .25), (.72, .40), (.58, .38)], s), -2.0, "h", 2, "trim", "trim")
    c.skin()
    c.lamp([(.44, .545), (.66, .535), (.77, .59)], [(.42, .625), (.62, .675), (.78, .68)], [[(.45, .615), (.62, .662), (.765, .668)]], [(.54, .592, .030), (.65, .598, .034)])
    c.tail_lamp([(.30, .72), (.76, .70)], [(.30, .77), (.78, .76)])
    c.sk.line(c.det["tail"], B([(-.30, .745), (.30, .745)]), BACK, .016, .010, 20, thick=.004)
    c.lip(.62)
    c.diffuser(.34, .47, .34, .10, .24)
    c.splitter("carbon", .13, [(0, -2.44), (.52, -2.34), (.80, -2.02), (.84, -1.90)])
    c.splitter("carbon", .26, [(0, 2.30), (.62, 2.26), (.72, 1.86)])
    c.plates(.20, .56, "LEC 285")
    c.badge(.63, "SHAHANSHAH", .64, .055)
    c.doors([(-.62, .90), (-.70, .55), (-.60, .22), (.60, .22), (.78, .55), (.82, .96)])
    c.handles([(.38, .80)])
    for s in (-1, 1):
        d = (-s, 0, 0)
        c.lines("paint", U([(s * .22, -2.30), (s * .30, -1.4), (s * .46, -.62)]), TOP, .04, .0, .012)  # power domes
        c.lines("trim", U([(s * .62, -.58), (s * .60, -1.5), (s * .44, -2.20)]), TOP)
        for k in range(3):  # gills behind the front wheel
            c.lines("chrome", X(s, [(-1.02 + k * .08, .52), (-.95 + k * .08, .72)]), d, .022, .008, .006, 10)
        c.lines("carbon", X(s, [(-1.0, .18), (0, .18), (.82, .20)]), d, .09, .004, .004)
    c.mirrors(-.34, .96, key="second")
    for x in (.46, .62):
        c.exhaust(x, .40, .058, 24)


TOOFAN = dict(paint=(.30, .335, .39), second=(.012, .012, .014), rim_color=(.016, .016, .019), caliper=(.58, .012, .01), rim="blades", fin=1.20,
              body=[(-2.40, .70, .17, .80, .25, .80, .52, .74, .66, .45, .70, .71), (-2.20, .86, .15, .93, .26, .93, .55, .85, .74, .55, .77, .78),
                    (-1.80, .90, .15, .97, .28, .98, .58, .90, .84, .60, .84, .87), (-1.45, .90, .15, .99, .30, 1.00, .62, .91, .88, .62, .87, .91),
                    (-1.00, .90, .15, .97, .30, .98, .66, .90, .92, .62, .93, .96), (0.0, .90, .15, .95, .30, .97, .70, .89, .95, .65, .97, .98),
                    (1.45, .90, .16, 1.00, .34, 1.01, .74, .91, .99, .65, 1.00, 1.01), (2.05, .86, .21, .96, .39, .97, .75, .88, .99, .62, 1.00, 1.01),
                    (2.40, .76, .32, .86, .46, .87, .70, .80, .89, .55, .92, .93)],
              cabin=[(-1.00, .72, .84, .70, .88, .60, .93, .95), (-.65, .80, .90, .76, 1.02, .62, 1.14, 1.16), (-.15, .82, .92, .76, 1.16, .62, 1.36, 1.39),
                     (.35, .83, .92, .76, 1.20, .62, 1.41, 1.44), (.90, .82, .92, .75, 1.18, .60, 1.37, 1.40), (1.35, .80, .92, .72, 1.10, .56, 1.24, 1.27), (1.85, .72, .94, .64, .99, .50, 1.03, 1.04)],
              chaikin=(1, .20), sweep=(.30, 2.2, .12), wheels=(-1.45, .368, .28, 1.42, .368, .30, 1.02), room=(-.70, 1.42, .36, 1.00), back_seat=.86,
              windows=[([(-.60, 1.03), (.42, 1.055)], [(-.24, 1.26), (.42, 1.34)]), ([(.53, 1.06), (1.42, 1.10)], [(.53, 1.34), (1.20, 1.25)])],
              screen=([(-.64, 1.02), (0, 1.02), (.64, 1.02)], [(-.52, 1.31), (0, 1.35), (.52, 1.31)]), rear=([(-.56, 1.09), (.56, 1.09)], [(-.47, 1.30), (.47, 1.30)]))


def toofan(c):
    # two tall openings side by side edged in red, slanted lamps with yellow light, two dark panels in the bonnet, a tail that turns up, four pipes
    det = c.det
    for s in (-1, 1):
        k = side([(.035, .27), (.20, .235), (.33, .34), (.345, .55), (.27, .665), (.06, .665)], s)
        c.mouth(k, -2.20, "h", 4, "red", "trim", .018, .010)
        c.mouth(side([(.44, .22), (.74, .24), (.80, .40), (.70, .43)], s), -2.02, "v", 2, "trim", "trim")
    c.skin()
    c.lamp([(.47, .585), (.60, .555), (.79, .60)], [(.42, .665), (.62, .69), (.81, .70)], [], [(.565, .622, .028), (.70, .638, .028)])
    for s in (-1, 1):
        for x in (.545, .680):  # two hooks of yellow light a side
            c.whole.line(det["amber"], F(side([(x - .055, .652), (x - .030, .596), (x + .035, .596), (x + .055, .618)], s)), FRONT, .016, .012, 14, thick=.004)
    c.tail_lamp([(.40, .76), (.64, .735), (.81, .72)], [(.36, .815), (.62, .84), (.81, .865)])
    c.splitter("carbon", .15, [(0, -2.46), (.50, -2.39), (.82, -2.08), (.86, -1.92)])
    c.splitter("carbon", .26, [(0, 2.42), (.62, 2.36), (.74, 1.95)])
    c.plates(.185, .60, "LEC 300")
    c.badge(.705, "TOOFAN", .885, .045)
    c.doors([(-.82, .94), (-.90, .56), (-.78, .24), (.42, .24), (.56, .56), (.48, .99)])
    c.handles([(.28, .86)])
    c.sk.panel(det["second"], U([(-.52, -.14), (0, -.18), (.52, -.14)]), U([(-.50, .92), (0, .96), (.50, .92)]), TOP, .004, 18, 18)  # a dark roof with two red lines
    for s in (-1, 1):
        d = (-s, 0, 0)
        c.lines("red", U([(s * .20, -.15), (s * .19, .93)]), TOP, .012, .008, 0, 24)
        lo, hi = U([(s * .20, -1.05), (s * .23, -1.70)]), U([(s * .47, -1.05), (s * .38, -1.62)])
        c.sk.panel(det["carbon"], lo, hi, TOP, .004, 16, 10)
        c.lines("red", [lo[0], lo[1], hi[1], hi[0]], TOP, .013, .008, 0, 40)
        c.lines("paint", U([(s * .10, -2.28), (s * .16, -1.6), (s * .17, -1.0)]), TOP, .035, .0, .010)
        c.lines("trim", U([(s * .62, -1.0), (s * .58, -1.8), (s * .46, -2.24)]), TOP)
        c.lines("trim", X(s, [(-.99, .60), (-.93, .74), (-.80, .80)]), d, .055, .006, .004, 12)  # air outlet
        c.lines("chrome", X(s, [(-.97, .66), (-.84, .78)]), d, .010, .014, .003, 8)
        c.lines("paint", X(s, [(-.85, .42), (0, .42), (.95, .48)]), d, .03, .002, .012)
        c.lines("paint", X(s, [(-1.6, .80), (0, .88), (1.6, .90)]), d, .022, .0, .008)
        c.lines("carbon", X(s, [(-.98, .19), (0, .19), (.96, .20)]), d, .08, .004, .010)
        c.lines("red", X(s, [(-.98, .24), (0, .24), (.96, .25)]), d, .010, .008, .002)
        c.lines("trim", B(side([(.80, .36), (.815, .46), (.80, .56)], s)), BACK, .034, .006, .004, 10)
        c.lines("red", B(side([(.78, .36), (.795, .46), (.78, .56)], s)), BACK, .008, .009, .003, 10)
        plate(det["carbon"], [(s * .84, -2.12, .16), (s * .955, -1.88, .16), (s * .955, -1.88, .33), (s * .85, -2.08, .27)], (1, -.4, 0), .012)
        for x in (.10, .24):
            plate(det["carbon"], [(s * x, 2.10, .22), (s * x, 2.44, .28), (s * x, 2.42, .42), (s * x, 2.10, .34)], (1, 0, 0), .012)
    loft(det["paint"], [[(x, 2.30 - .10 * (x / .74) ** 2 + dy, c.on((x, 2.22, 3), TOP).z + dz) for dy, dz in ((-.16, -.006), (.05, .060), (.075, .045), (.02, -.02))] for x in (-.74, -.4, 0, .4, .74)])  # the tail turns up
    c.mirrors(-.72, .99, key="carbon")
    for x in (.36, .51):
        c.exhaust(x, .36, .056, 24)


NAFEES = dict(paint=(.035, .135, .36), second=(.006, .17, .06), rim_color=(.42, .25, .09), caliper=(.85, .55, .01), rim="star7", haunch=(.024, .04),
              body=[(-2.30, .66, .16, .76, .25, .77, .48, .70, .60, .44, .63, .64), (-2.05, .85, .13, .93, .25, .95, .52, .87, .70, .52, .73, .75),
                    (-1.40, .90, .12, 1.00, .28, 1.02, .60, .93, .86, .60, .83, .85), (-.50, .89, .12, .93, .28, .94, .62, .86, .86, .64, .89, .92),
                    (.40, .89, .12, .93, .28, .94, .64, .86, .89, .66, .92, .93), (1.33, .90, .15, 1.03, .34, 1.06, .70, .94, .98, .60, .93, .94),
                    (1.95, .84, .21, .96, .40, .98, .68, .88, .90, .56, .91, .92), (2.28, .72, .32, .84, .46, .85, .66, .78, .82, .46, .85, .86)],
              cabin=[(-.80, .68, .78, .66, .82, .56, .87, .89), (-.35, .78, .84, .73, .96, .60, 1.08, 1.10), (.20, .82, .86, .75, 1.08, .58, 1.25, 1.28),
                     (.75, .79, .88, .71, 1.08, .54, 1.23, 1.26), (1.30, .70, .90, .60, 1.02, .44, 1.11, 1.13), (1.88, .56, .86, .46, .89, .32, .91, .92)],
              chaikin=(2, .27), sweep=(.40, 2.0, .18), wheels=(-1.40, .365, .28, 1.33, .375, .32, 1.03), room=(-.55, 1.30, .34, .95),
              windows=[([(-.40, .97), (.40, .99), (1.04, 1.02)], [(-.08, 1.09), (.35, 1.17), (.88, 1.12)])],
              screen=([(-.60, .94), (0, .94), (.60, .94)], [(-.48, 1.17), (0, 1.21), (.48, 1.17)]), rear=([(-.44, 1.01), (.44, 1.01)], [(-.34, 1.13), (.34, 1.13)]))


def nafees(c):
    # a beak between two low mouths, twin oval lamps, a dark V over bonnet, roof and tail with a green and white line along it, four pipes in the middle
    det = c.det
    for s in (-1, 1):
        c.mouth(side([(.07, .235), (.60, .225), (.70, .33), (.52, .40), (.10, .43)], s), -2.02, "mesh", 4, "trim", "trim", .006, .012)
    c.skin()
    for s in (-1, 1):  # two dark ovals a side, two lamps one over the other in each
        for x, z in ((.530, .560), (.685, .560)):
            oval = lambda k, a, b: [(s * x + .062 * k * math.cos(t) + s * .014 * math.sin(t), -3, z + .088 * k * math.sin(t)) for t in (a + (b - a) * i / 10 for i in range(11))]
            c.sk.panel(det["trim"], oval(1.12, -PI, 0), oval(1.12, PI, 0), FRONT, .004, 14, 8)
            c.sk.panel(det["lens"], oval(1, -PI, 0), oval(1, PI, 0), FRONT, .009, 14, 8)
            c.lines("chrome", oval(1.02, 0, 2 * PI), FRONT, .007, .011, .003, 28)
            for h in (-.040, .040):
                q = c.sk.on((s * (x + h * .16), -3, z + h), FRONT)
                lathe(det["chrome"], q, (0, -1, 0), [(-.03, .034), (.016, .034), (.020, .030), (.014, .026)], 0, 18)
                lathe(det["drl"], q, (0, -1, 0), [(.012, .026), (.018, .016), (.020, 0)], 0, 14)
    # the tail: a dark panel with mesh, three round lamps a side, the pipes
    c.sk.panel(det["carbon"], B([(-.80, .44), (0, .40), (.80, .44)]), B([(-.74, .74), (0, .80), (.74, .74)]), BACK, .006, 20, 5)
    for s in (-1, 1):
        for k in range(5):
            c.lines("trim", B(side([(.16, .52 + k * .045), (.52, .53 + k * .043)], s)), BACK, .014, .012, .004, 10)
        c.lines("chrome", B(side([(.14, .495), (.54, .505), (.52, .735), (.15, .745), (.14, .495)], s)), BACK, .007, .012, .004, 30)
        for x, z in ((.62, .70), (.735, .665), (.655, .585)):
            p = c.sk.on((s * x, 3, z), BACK)
            lathe(det["trim"], p, (0, 1, 0), [(-.03, .058), (.020, .058), (.024, .052), (.016, .050)], 0, 16)
            lathe(det["tail"], p, (0, 1, 0), [(.016, .050), (.022, .046), (.022, .030), (.016, .028)], 0, 16)
            lathe(det["lens"], p, (0, 1, 0), [(.016, .028), (.026, .016), (.028, 0)], 0, 12)
    y = c.sk.on((0, 3, .64), BACK).y
    lathe(det["trim"], (0, y, .64), (0, 1, 0), [(-.05, .125), (.022, .125), (.028, .118), (.012, .112), (.012, 0)], 0, 30)
    for x, z in ((-.050, .59), (.050, .59), (-.050, .69), (.050, .69)):
        lathe(det["titan"], (x, y, z), (0, 1, 0), [(0, .040), (.075, .045), (.090, .047), (.090, .039), (.02, .034)], 0, 16)
        lathe(det["trim"], (x, y + .025, z), (0, 1, 0), [(0, .036), (.001, 0)], 0, 12)
    c.splitter("carbon", .125, [(0, -2.42), (.44, -2.36), (.80, -2.12), (.90, -1.84)])
    c.splitter("carbon", .20, [(0, 2.36), (.66, 2.32), (.80, 1.84)])
    for x in (-.60, -.40, -.20, .20, .40, .60):
        plate(det["carbon"], [(x, 1.86, .13), (x, 2.42, .21), (x, 2.40, .40), (x, 1.90, .22)], (1, 0, 0), .014)
    c.plates(.19, .345, "LEC 320")
    c.badge(.565, "NAFEES", .455, .050)
    c.doors([(-.66, .86), (-.74, .52), (-.64, .21), (.52, .21), (.72, .52), (.78, .92)])
    c.handles([(.40, .80)], "trim")
    # the V, wide at the windscreen, and the line along it
    c.sk.panel(det["carbon"], U([(-.46, -.86), (0, -.86), (.46, -.86)]), U([(-.05, -2.18), (0, -2.22), (.05, -2.18)]), TOP, .004, 10, 20)
    c.sk.panel(det["carbon"], U([(-.50, .12), (0, .12), (.50, .12)]), U([(-.50, .80), (0, .80), (.50, .80)]), TOP, .004, 12, 14)
    c.sk.panel(det["carbon"], U([(-.40, 1.36), (0, 1.36), (.40, 1.36)]), U([(-.10, 2.16), (0, 2.18), (.10, 2.16)]), TOP, .004, 10, 12)
    for y0, y1 in ((-.90, -2.16), (.12, .79), (1.38, 2.14)):
        c.lines("letters", U([(0, y0), (0, y1)]), TOP, .085, .007, 0, 40)
        for s in (-1, 1):
            c.lines("second", U([(s * .030, y0), (s * .030, y1)]), TOP, .026, .009, 0, 40)
    for s in (-1, 1):
        d = (-s, 0, 0)
        c.lines("paint", U([(s * .20, -2.16), (s * .36, -1.5), (s * .54, -.88)]), TOP, .05, .0, .014)
        c.lines("trim", U([(s * .66, -.80), (s * .64, -1.5), (s * .46, -2.08)]), TOP)
        c.lines("trim", X(s, [(-1.00, .42), (-.97, .60), (-.86, .70)]), d, .075, .006, .004, 16)  # behind the front wheel
        c.lines("carbon", X(s, [(-1.0, .55), (-.86, .57)]), d, .020, .020, .008, 6)
        c.lines("trim", X(s, [(.96, .80), (1.04, .91), (1.18, .955)]), d, .050, .006, .004, 16)  # air for the engine
        c.lines("carbon", X(s, [(-.98, .17), (0, .17), (.92, .19)]), d, .11, .006, .010)
        plate(det["carbon"], [(s * .93, .55, .12), (s * .98, .95, .12), (s * .98, .98, .34), (s * .93, .70, .22)], (1, 0, 0), .014)  # a fin before the rear wheel
        plate(det["carbon"], [(s * .86, -2.06, .15), (s * .965, -1.80, .15), (s * .965, -1.80, .32), (s * .87, -2.02, .26)], (1, -.4, 0), .012)
        for k in range(5):  # louvres over the front wheels
            c.lines("trim", U([(s * .70, -1.56 + k * .075), (s * .87, -1.54 + k * .075)]), TOP, .032, .005, 0, 6)
        plate(det["wingc"], [(s * .70, 1.90, .84), (s * .70, 2.12, .84), (s * .74, 2.30, 1.10), (s * .74, 2.12, 1.12)], (1, 0, 0), .022)
        plate(det["wingc"], [(s * .915, 2.02, 1.05), (s * .915, 2.44, 1.09), (s * .915, 2.43, 1.24), (s * .915, 2.12, 1.17)], (1, 0, 0), .016)
    sec = [(-.5, 0), (-.42, .055), (-.15, .085), (.2, .06), (.5, .012), (.5, -.012), (.1, -.04), (-.3, -.045), (-.46, -.03)]
    loft(det["wingc"], [[(f * .91, 2.24 - .05 * f * f + a * .32, 1.15 + .30 * (b + a * .16)) for a, b in sec] for f in [k / 10 - 1 for k in range(21)]])
    c.mirrors(-.42, .92, key="carbon")


BAAZ = dict(paint=(.56, .010, .008), second=(.01, .01, .011), rim_color=(.018, .018, .021), caliper=(.85, .55, .01), rim="twin5", haunch=(0, .035), skirt=False,
            body=[(-2.35, .60, .12, .70, .17, .70, .22, .64, .28, .36, .31, .32), (-2.05, .86, .10, .94, .20, .96, .34, .88, .47, .46, .40, .40),
                  (-1.42, .91, .10, 1.02, .26, 1.05, .55, .94, .82, .68, .80, .58), (-.85, .90, .10, .97, .27, .99, .52, .88, .75, .60, .68, .70),
                  (-.20, .90, .10, .90, .25, .91, .50, .84, .70, .66, .76, .79), (.60, .92, .10, .99, .27, 1.02, .62, .92, .83, .70, .82, .84),
                  (1.36, .90, .12, 1.04, .32, 1.08, .70, .95, .94, .60, .88, .89), (2.00, .82, .20, .98, .40, 1.00, .68, .90, .89, .56, .86, .87),
                  (2.33, .70, .34, .88, .48, .90, .66, .83, .80, .46, .80, .81)],
            cabin=[(-1.05, .56, .50, .52, .54, .42, .58, .60), (-.55, .68, .60, .62, .76, .46, .88, .91), (.05, .72, .66, .66, .90, .48, 1.08, 1.11),
                   (.55, .70, .70, .63, .92, .46, 1.07, 1.10), (1.15, .58, .76, .50, .88, .34, .97, .99), (1.78, .38, .78, .30, .83, .20, .86, .87)],
            chaikin=(1, .24), sweep=(.40, 1.6, .12), wheels=(-1.42, .352, .28, 1.36, .372, .35, 1.06), room=(-.70, .80, .30, .80),
            windows=[([(-.48, .81), (.10, .84), (.68, .90)], [(-.22, .92), (.08, 1.00), (.52, .97)])],
            screen=([(-.50, .76), (0, .76), (.50, .76)], [(-.41, 1.00), (0, 1.05), (.41, 1.00)]))


def baaz(c):
    # a wide low nose over two mouths and a blade, slim lamps with a hook of light, a black roof, one line of light across the tail, two high round pipes
    det = c.det
    for s in (-1, 1):
        c.mouth(side([(.17, .175), (.72, .165), (.80, .30), (.62, .325), (.22, .30)], s), -1.95, "mesh", 3, "trim", "trim", .006, .012)
        pocket(c.body, c.M["dark"], [(.20, .28), (.90, .34), (.96, .60), (.76, .68), (.36, .48)], (1, 0, 0), s * 1.35, s * .74, .85)  # side intake
    pocket(c.body, c.M["dark"], [(-.74, .40), (.74, .40), (.80, .56), (.66, .68), (-.66, .68), (-.80, .56)], BACK, 2.7, 2.10, .93)
    pocket(c.body, c.M["dark"], [(-.28, .95), (.28, .95), (.34, 1.90), (-.34, 1.90)], (0, 0, 1), 1.5, .68, .97)  # engine bay
    c.skin()
    c.sk.panel(det["second"], U([(-.42, -.16), (0, -.20), (.42, -.16)]), U([(-.44, .66), (0, .70), (.44, .66)]), TOP, .004, 18, 18)  # black roof
    c.sk.panel(det["trim"], F([(-.13, .165), (.13, .165)]), F([(-.10, .30), (.10, .30)]), FRONT, .006, 8, 6)  # between the mouths
    for s in (-1, 1):
        plate(det["paint"], [(s * .155, -2.06, .15), (s * .175, -2.36, .17), (s * .175, -2.32, .31), (s * .145, -2.06, .31)], (1, 0, 0), .020)
        # the lamps: a dark blade along the fender, light on its outer end that turns down
        c.sk.panel(det["lens"], U([(s * .52, -2.01), (s * .72, -1.94)]), U([(s * .66, -1.76), (s * .82, -1.70)]), TOP, .006, 8, 8)
        for k in (0, 1):
            c.lines("drl", U([(s * (.615 + k * .05), -1.94 + k * .02), (s * (.725 + k * .04), -1.78 + k * .015)]), TOP, .020, .011, .003, 12)
        c.lines("trim", F(side([(.80, .46), (.83, .36), (.80, .27)], s)), FRONT, .045, .007, .004, 12)
        c.lines("paint", U([(s * .12, -2.26), (s * .26, -1.7), (s * .46, -1.0)]), TOP, .05, .0, .014)
        c.lines("trim", U([(s * .52, -1.00), (s * .47, -1.45), (s * .40, -1.74)]), TOP, .012)
        c.sk.panel(det["trim"], U([(s * .06, -1.38), (s * .06, -1.12)]), U([(s * .27, -1.35), (s * .30, -1.10)]), TOP, .004, 8, 6)  # two vents in the bonnet
        c.lines("paint", U([(s * .07, -1.25), (s * .285, -1.225)]), TOP, .022, .012, .004, 10)
        d = (-s, 0, 0)
        c.lines("carbon", X(s, [(-.98, .16), (0, .16), (.94, .17)]), d, .10, .006, .010)
        c.lines("paint", X(s, [(-.90, .50), (-.45, .42), (.10, .48), (.50, .66)]), d, .034, .002, .016)
        c.lines("trim", X(s, [(.60, .70), (.84, .79), (1.02, .83)]), d, .045, .006, .004, 14)  # air for the engine
        for y0 in (-1.62, 1.62):  # three cuts over every wheel
            for k in range(3):
                c.lines("trim", U([(s * .74, y0 + k * .085), (s * .90, y0 + .05 + k * .085)]), TOP, .032, .006, 0, 8)
        for k in range(4):  # the slats behind the rear wheels
            c.lines("trim", B(side([(.80, .33 + k * .055), (.88, .35 + k * .055)], s)), BACK, .018, .012, .004, 6)
        for x in (.30, .60):
            plate(det["carbon"], [(s * x, 1.80, .11), (s * x, 2.38, .20), (s * x, 2.36, .40), (s * x, 1.80, .16)], (1, 0, 0), .016)
        # the pipes
        y = 2.27  # they stand out of the dark hollow
        lathe(det["trim"], (s * .27, y, .60), (0, 1, 0), [(-.17, .092), (.030, .092), (.038, .084), (.016, .078)], 0, 28)
        lathe(det["titan"], (s * .27, y, .60), (0, 1, 0), [(0, .070), (.060, .074), (.072, .074), (.072, .064), (.010, .056)], 0, 28)
        lathe(det["trim"], (s * .27, y + .022, .60), (0, 1, 0), [(0, .058), (.001, 0)], 0, 20)
    c.lines("tail", B([(-.84, .752), (-.42, .762), (0, .767), (.42, .762), (.84, .752)]), BACK, .034, .018, .010, 60)
    c.lines("trim", B([(-.86, .742), (-.42, .752), (0, .757), (.42, .752), (.86, .742)]), BACK, .080, .008, .004, 60)
    c.doors([(-.74, .70), (-.82, .45), (-.66, .19), (.24, .19), (.38, .48), (.42, .76)])
    c.splitter("carbon", .105, [(0, -2.46), (.46, -2.38), (.78, -2.10), (.88, -1.80)])
    c.splitter("carbon", .13, [(0, 2.24), (.70, 2.30), (.78, 1.78)])
    c.plates(.225, .32, "LEC 345")
    c.badge(.29, "BAAZ R", .49, .05)
    box(det["metal"], (0, 1.40, .80), (.54, .78, .14), 0, .9)
    for k in range(6):
        y = 1.10 + k * .125
        bar(det["carbon"], (-.30, y, .93 - (y - 1.0) * .07), (.30, y, .93 - (y - 1.0) * .07), .05, .014)
    plate(det["trim"], [(0, .30, 1.08), (0, .46, 1.17), (0, .60, 1.17), (0, .62, 1.06)], (1, 0, 0), .020)  # a small fin on the roof
    sec = [(-.5, 0), (-.42, .055), (-.15, .085), (.2, .06), (.5, .012), (.5, -.012), (.1, -.04), (-.3, -.045), (-.46, -.03)]
    loft(det["wingc"], [[(f * .92, 2.20 - .05 * f * f + a * .32, 1.10 + .30 * (b + a * .16)) for a, b in sec] for f in [k / 10 - 1 for k in range(21)]])
    for s in (-1, 1):
        plate(det["wingc"], [(s * .925, 2.00, 1.00), (s * .925, 2.40, 1.04), (s * .925, 2.40, 1.17), (s * .925, 2.10, 1.12)], (1, 0, 0), .016)
        plate(det["wingc"], [(s * .50, 1.95, .80), (s * .50, 2.12, .82), (s * .50, 2.30, 1.06), (s * .50, 2.16, 1.08)], (1, 0, 0), .018)
    c.mirrors(-.56, .76, key="carbon")


# Rear-engined sports car: round eyes on fenders that stand higher than the bonnet, one line from the roof to the tail, wide hips.
SHIKRA = dict(paint=(.085, .52, .018), second=(.012, .012, .013), rim_color=(.014, .015, .017), caliper=(.90, .60, .004), rim="forged", haunch=(.034, .024), round=(.42, .10, .09), fine=78, hips=.065, gap=.024,
              marker=False, sensors=(.45, .80), reflector=False, cap=(-.79, .745), cowl=.61, most=66000,
              body=[(-2.25, .58, .17, .70, .24, .72, .40, .66, .50, .45, .52, .525), (-2.05, .79, .14, .86, .24, .88, .48, .82, .665, .54, .585, .565),
                    (-1.80, .86, .13, .92, .25, .935, .56, .875, .80, .60, .67, .635), (-1.28, .88, .13, .94, .27, .955, .62, .89, .875, .62, .775, .735),
                    (-.80, .88, .13, .92, .27, .925, .64, .87, .875, .65, .845, .83), (-.30, .87, .13, .90, .27, .90, .64, .855, .872, .67, .885, .90),
                    (.40, .87, .13, .91, .28, .92, .66, .87, .885, .68, .91, .93), (1.17, .88, .14, 1.00, .32, 1.025, .68, .945, .925, .69, .95, .965),
                    (1.70, .86, .19, .985, .36, 1.005, .68, .93, .88, .67, .91, .925), (2.06, .79, .28, .93, .44, .95, .65, .885, .81, .62, .835, .85), (2.24, .70, .35, .85, .48, .865, .64, .81, .745, .54, .775, .785)],
              cabin=[(-1.00, .62, .74, .58, .79, .48, .83, .845), (-.55, .74, .84, .68, .98, .55, 1.09, 1.115), (-.10, .775, .86, .70, 1.06, .56, 1.235, 1.268),
                     (.22, .78, .87, .70, 1.07, .55, 1.258, 1.292), (.75, .765, .88, .67, 1.05, .52, 1.212, 1.244), (1.25, .71, .88, .60, 1.00, .45, 1.108, 1.132),
                     (1.72, .61, .85, .50, .925, .36, .975, .99), (2.10, .47, .78, .37, .81, .25, .835, .842)],
              chaikin=(2, .25), roof_edge=(2, .22), sweep=(.36, 2.0, .20), wheels=(-1.28, .345, .26, 1.17, .365, .32, .945), room=(-.66, 1.02, .34, .97),
              windows=[([(-.57, .942), (.05, .955), (.46, .965)], [(-.25, 1.082), (.06, 1.158), (.46, 1.17)]), ([(.56, .97), (1.02, .99)], [(.56, 1.158), (.86, 1.10)])],
              screen=([(-.635, .895), (0, .895), (.635, .895)], [(-.505, 1.165), (0, 1.205), (.505, 1.165)]), rear=([(-.43, 1.0), (.43, 1.0)], [(-.39, 1.17), (.39, 1.17)]))


def shikra(c):
    det = c.det
    c.mouth([(-.36, .195), (.36, .195), (.42, .28), (.36, .345), (-.36, .345), (-.42, .28)], -2.04, "mesh", 3, "trim", "trim", .006, .011)
    for s in (-1, 1):
        c.mouth(side([(.49, .195), (.71, .205), (.75, .30), (.71, .40), (.55, .37)], s), -1.76, "h", 4, "trim", "trim", .009, .011)
        pocket(c.body, c.M["dark"], [(.60, .50), (.76, .46), (.80, .60), (.74, .74), (.64, .72)], (1, 0, 0), s * 1.35, s * .78, .82)  # intake in the hip
        for k in range(4):  # outlets behind the rear wheels
            pocket(c.body, c.M["dark"], side([(.70, .41 + k * .042), (.83, .43 + k * .042), (.83, .452 + k * .042), (.70, .432 + k * .042)], s), BACK, 2.6, 1.98, .97)
    c.round_lamp(.695, .69, .106)
    c.tail_lamp([(-.80, .690), (-.40, .700), (0, .703), (.40, .700), (.80, .690)], [(-.80, .742), (-.40, .730), (0, .726), (.40, .730), (.80, .742)], False)
    c.sk.line(det["tail"], B([(-.80, .716), (.80, .716)]), BACK, .010, .022, 60, thick=.005)  # the thin bright line in it
    c.splitter("carbon", .135, [(0, -2.295), (.22, -2.285), (.42, -2.235), (.58, -2.145), (.70, -2.02), (.78, -1.87), (.80, -1.78)])
    c.plates(.42, .585, "LEC 330")
    c.badge(.545, "SHIKRA", .765, .045)
    c.doors([(-.60, .885), (-.68, .56), (-.60, .22), (.44, .22), (.60, .50), (.58, .90)])
    c.handles([(.28, .785)])
    for s in (-1, 1):
        d = (-s, 0, 0)
        c.lines("trim", U([(s * .60, -.88), (s * .595, -1.35), (s * .50, -1.82), (s * .28, -1.99), (0, -2.02)]), TOP, .006, .002, steps=70)  # bonnet
        c.lines("trim", U([(s * .50, 1.62), (s * .52, 1.90)]), TOP, .006, .002, steps=20)  # engine lid
        c.lines("paint", U([(s * .18, -1.96), (s * .24, -1.5), (s * .36, -.98)]), TOP, .035, .0, .007, 40)
        c.lines("trim", X(s, [(.585, .49), (.625, .735), (.75, .755), (.815, .60), (.77, .445), (.585, .49)]), d, .016, .006, .006, 40)  # lip of the intake
        for k in range(3):
            c.lines("paint", X(s, [(.62, .545 + k * .055), (.79, .535 + k * .055)]), d, .010, .010, .004, 6)
        c.lines("carbon", X(s, [(-.86, .185), (0, .185), (.72, .20)]), d, .075, .004, .004)
        c.lines("drl", F(side([(.53, .425), (.72, .445)], s)), FRONT, .012, .008, .004, 12)  # day light over the intakes
        c.lines("red", B(side([(.64, .365), (.76, .378)], s)), BACK, .018, .006, .003, 8)  # reflector
        c.lines("amber", F(side([(.53, .447), (.72, .467)], s)), FRONT, .008, .006, .003, 12)
        for k in range(9):  # slats over the engine, along the car
            x = s * (.045 + k * .048)
            c.lines("trim", U([(x, 1.70), (x * 1.03, 1.93)]), TOP, .026, .003, 0, 8)
            c.lines("paint", U([(x + s * .024, 1.70), (x * 1.03 + s * .024, 1.93)]), TOP, .010, .006, .004, 8)
        c.sk.panel(det["trim"], X(s, [(-.62, .325), (.0, .325), (.62, .335)]), X(s, [(-.58, .455), (.0, .455), (.66, .465)]), d, .004, 24, 3)  # the stripe along the door
        lettering(det["paint"], "SHIKRA RS", .098, lambda a, b: c.sk.on((s * 2, -.04 + s * a, .39 + b), d, .010), fine=3, fat=.035)
        c.sk.panel(det["trim"], X(s, [(.452, .962), (.568, .967)]), X(s, [(.452, 1.168), (.568, 1.162)]), d, .005, 3, 5)  # the pillar between the windows
        for k in range(4):  # louvres over the front wheels
            c.lines("trim", U([(s * .70, -1.40 + k * .06), (s * .845, -1.385 + k * .06)]), TOP, .026, .004, 0, 8)
    roof = [(-.45, .0), (-.20, -.055), (.20, -.055), (.45, .0)], [(-.40, .82), (-.20, .84), (.20, .84), (.40, .82)]
    c.sk.panel(det["carbon"], U(roof[0]), U(roof[1]), TOP, .004, 14, 14)  # carbon roof
    c.sk.panel(det["carbon"], U([(-.30, -2.0), (0, -2.02), (.30, -2.0)]), U([(-.56, -.96), (0, -1.0), (.56, -.96)]), TOP, .006, 18, 20)  # carbon bonnet
    for s in (-1, 1):
        c.sk.panel(det["trim"], U([(s * .07, -1.62), (s * .25, -1.56)]), U([(s * .09, -1.30), (s * .31, -1.24)]), TOP, .012, 6, 5)  # nostril
        for k in range(3):  # open slats on top of the front fenders
            c.lines("carbon", U([(s * .66, -1.12 + k * .075), (s * .84, -1.06 + k * .075)]), TOP, .042, .006, .012, 8)
        for k in range(2):  # LED points in the round lamps
            for j in (-1, 1):
                p = c.sk.on((s * (.695 + j * .036), -3, .69 + (k * 2 - 1) * .032), FRONT, .040)
                if p:
                    box(det["drl"], p, (.022, .010, .018))
    c.lines("tail", U([(-.26, 1.655), (.26, 1.655)]), TOP, .014, .008, .003, 14)  # third brake light
    rows = []  # the tail kicks up: a spoiler from hip to hip
    for k in range(17):
        x = (k / 8 - 1) * .80
        y = 2.13 - .16 * (abs(x) / .80) ** 2.4
        z = c.on((x, y - .10, 3), TOP).z
        h = .052 * (1 - .55 * (abs(x) / .80) ** 3)
        rows.append([(x, y - .17, c.on((x, y - .17, 3), TOP).z - .004), (x, y - .07, z + h * .42), (x, y + .035, z + h), (x, y + .045, z + h - .010), (x, y + .015, z + h * .35 - .02), (x, y - .03, z - .05)])
    loft(det["wing"], rows)
    sec = [(-.5, 0), (-.4, .06), (-.1, .085), (.3, .05), (.5, .01), (.5, -.012), (0, -.035), (-.4, -.03)]  # the big wing over it
    loft(det["wing"], [[(f * .86, 2.13 - .03 * f * f + a * .32, 1.285 + .20 * (b + a * .12)) for a, b in sec] for f in [k / 8 - 1 for k in range(17)]])
    for s in (-1, 1):
        plate(det["wingc"], [(s * .875, 1.93, 1.19), (s * .875, 2.33, 1.22), (s * .875, 2.33, 1.335), (s * .875, 2.02, 1.32)], (1, 0, 0), .016)
        foot = c.on((s * .40, 1.78, 3), TOP).z
        neck = [(1.66, foot - .03), (1.86, foot - .03), (2.02, 1.10), (2.14, 1.30), (2.10, 1.335), (2.00, 1.30), (1.88, 1.12)]  # swan neck: it takes the blade from above
        plate(det["wingc"], [(s * .40, y, z) for y, z in neck], (1, 0, 0), .022)
    c.sk.panel(det["trim"], B([(-.60, .335), (0, .335), (.60, .335)]), B([(-.52, .485), (0, .50), (.52, .485)]), BACK, .008, 24, 4)  # the dark middle of the bumper
    for x in (-.44, -.28, .28, .44):
        y = c.sk.on((x, 3, .40), BACK).y
        plate(det["carbon"], [(x, y - .16, .30), (x, y + .05, .33), (x, y + .045, .44), (x, y - .02, .47)], (1, 0, 0), .013)
    for s in (-1, 1):
        p = c.sk.on((s * .125, 3, .405), BACK)
        for key, prof in (("chrome", [(-.05, .066), (.055, .070), (.062, .066), (.062, .060)]), ("titan", [(.062, .060), (.0, .056), (-.05, .054)]), ("trim", [(-.045, .055), (-.044, 0)])):
            lathe(det[key], p, (0, 1, 0), prof, 0, 32)
    for s in (-1, 1):  # round mirrors: a painted shell on a dark foot
        root = c.on((s * 2, -.42, .925), (-s, 0, 0))
        oval = lambda x, k, dy, front=1.0: [(s * x, -.42 + dy + (front if math.cos(a) < 0 else .55) * .075 * k * math.cos(a), 1.02 + .058 * k * math.sin(a)) for a in (2 * PI * j / 18 for j in range(18))]
        loft(det["paint"], [oval(*r) for r in ((.835, .30, 0), (.845, .72, 0), (.875, .93, 0), (.93, 1.0, 0), (.99, .98, .004), (1.03, .85, .010), (1.052, .58, .016), (1.058, .25, .02))])
        lathe(det["trim"], (s * .948, -.38, 1.02), (0, 1, 0), [(-.012, .040), (.006, .053), (.008, .049)], 0, 24)
        lathe(det["chrome"], (s * .948, -.373, 1.02), (0, 1, 0), [(-.001, .050), (0, 0)], 0, 24)
        c_ = Vector((s * .875, -.42, .972))
        loft(det["trim"], [[p + Vector((0, a * w, b * h)) for a, b in ((-1, -.6), (-.5, -1), (.5, -1), (1, -.6), (1, .6), (.5, 1), (-.5, 1), (-1, .6))] for p, w, h in ((root - Vector((s * .03, 0, .0)), .055, .014), (root.lerp(c_, .5), .042, .013), (c_, .040, .016))])
        bar(det["amber"], (s * .90, -.4915, 1.015), (s * 1.02, -.480, 1.018), .008, .010)


MUSCLE = dict(paint=(.50, .012, .008), second=(.01, .01, .011), rim_color=(.018, .018, .021), caliper=(.50, .012, .01), rim="twin5", fin=1.05, haunch=(.03, .045),
              body=[(-2.38, .78, .17, .86, .26, .87, .52, .82, .69, .50, .73, .74), (-2.18, .88, .15, .95, .27, .96, .56, .88, .77, .58, .81, .82),
                    (-1.80, .90, .15, .98, .29, .99, .60, .91, .86, .62, .88, .90), (-1.36, .90, .15, 1.0, .31, 1.02, .64, .92, .90, .64, .91, .94),
                    (-.90, .90, .15, .97, .31, .98, .67, .90, .92, .64, .94, .97), (0.0, .90, .15, .95, .31, .97, .70, .89, .94, .65, .97, .98),
                    (.90, .90, .15, .98, .32, .99, .73, .91, .97, .65, .99, 1.0), (1.36, .90, .16, 1.01, .34, 1.03, .74, .92, 1.0, .65, 1.01, 1.02),
                    (2.0, .86, .21, .97, .39, .98, .76, .89, .99, .62, 1.01, 1.02), (2.38, .78, .32, .88, .46, .89, .72, .83, .92, .56, .95, .96)],
              cabin=[(-.90, .72, .84, .70, .88, .60, .93, .95), (-.55, .80, .90, .75, 1.00, .61, 1.11, 1.13), (-.05, .82, .92, .75, 1.13, .60, 1.31, 1.34),
                     (.40, .82, .92, .74, 1.16, .60, 1.35, 1.38), (.95, .80, .92, .72, 1.13, .57, 1.29, 1.32), (1.50, .76, .92, .68, 1.04, .52, 1.15, 1.17), (2.02, .68, .94, .60, .98, .46, 1.02, 1.03)],
              chaikin=(1, .20), sweep=(.26, 2.4, .10), wheels=(-1.36, .345, .28, 1.36, .345, .28, 1.06), room=(-.60, 1.45, .36, 1.0), back_seat=.92,
              windows=[([(-.48, 1.02), (.50, 1.045)], [(-.12, 1.22), (.50, 1.30)]), ([(.61, 1.05), (1.36, 1.08)], [(.61, 1.30), (1.05, 1.22)])],
              screen=([(-.64, 1.01), (0, 1.01), (.64, 1.01)], [(-.51, 1.26), (0, 1.30), (.51, 1.26)]), rear=([(-.54, 1.07), (.54, 1.07)], [(-.45, 1.25), (.45, 1.25)]))


def muscle(c):
    # a long bonnet with a black vent, one wide dark face with three bars of light a side, three upright bars at the tail, four pipes under a black panel
    det = c.det
    c.mouth([(-.44, .47), (.44, .47), (.52, .55), (.46, .655), (-.46, .655), (-.52, .55)], -2.20, "mesh", 4, "trim", "trim", .008, .016)
    c.mouth([(-.54, .215), (.54, .215), (.60, .30), (.48, .375), (-.48, .375), (-.60, .30)], -2.16, "h", 3, "trim", "trim", .014)
    for s in (-1, 1):
        c.mouth(side([(.68, .24), (.80, .26), (.81, .42), (.72, .44)], s), -2.04, "h", 2, "trim", "trim")
    c.skin()
    c.lamp([(.56, .565), (.80, .59)], [(.52, .665), (.83, .685)], [[(.60, .655), (.575, .585)], [(.68, .665), (.655, .59)], [(.76, .672), (.735, .597)]], [])
    c.sk.panel(det["carbon"], B([(-.76, .60), (0, .59), (.76, .60)]), B([(-.78, .82), (0, .83), (.78, .82)]), BACK, .005, 24, 6)
    for s in (-1, 1):
        for x in (.50, .60, .70):  # three upright bars
            c.lines("trim", B(side([(x - .010, .625), (x + .010, .80)], s)), BACK, .074, .010, .006, 8)
            c.lines("tail", B(side([(x - .009, .635), (x + .009, .79)], s)), BACK, .048, .020, .008, 8)
    c.sk.panel(det["trim"], B([(-.72, .26), (.72, .26)]), B([(-.76, .40), (.76, .40)]), BACK, .006, 20, 4)
    c.splitter("carbon", .145, [(0, -2.46), (.52, -2.40), (.84, -2.08), (.88, -1.86)])
    c.splitter("carbon", .25, [(0, 2.42), (.64, 2.38), (.78, 1.92)])
    for x in (-.30, -.10, .10, .30):
        plate(det["carbon"], [(x, 2.08, .20), (x, 2.44, .26), (x, 2.42, .40), (x, 2.08, .32)], (1, 0, 0), .012)
    c.plates(.425, .50, "LEC 500")
    c.badge(.71, "MUSCLE GT", .70, .05)
    c.doors([(-.74, .94), (-.82, .56), (-.70, .24), (.46, .24), (.62, .56), (.56, .98)])
    c.handles([(.34, .86)], "trim")
    c.sk.panel(det["second"], U([(-.52, -.03), (0, -.07), (.52, -.03)]), U([(-.49, .92), (0, .96), (.49, .92)]), TOP, .004, 18, 18)  # black roof
    c.sk.panel(det["trim"], U([(-.30, -1.62), (.30, -1.62)]), U([(-.34, -1.30), (.34, -1.30)]), TOP, .004, 14, 6)  # the vent in the bonnet
    for k in range(5):
        c.lines("carbon", U([(-.30, -1.59 + k * .062), (.30, -1.59 + k * .062)]), TOP, .034, .014, .004, 14)
    for s in (-1, 1):
        d = (-s, 0, 0)
        c.lines("paint", U([(s * .36, -2.28), (s * .42, -1.6), (s * .46, -.92)]), TOP, .045, .0, .014)
        c.lines("trim", U([(s * .66, -.92), (s * .64, -1.7), (s * .54, -2.22)]), TOP)
        c.lines("paint", X(s, [(-.84, .40), (0, .40), (.86, .50)]), d, .034, .002, .014)
        c.lines("paint", X(s, [(-1.5, .80), (-.2, .84), (.5, .86), (1.0, .93), (1.9, .94)]), d, .024, .0, .010)  # the line that jumps over the rear wheel
        c.lines("carbon", X(s, [(-.92, .19), (0, .19), (.92, .20)]), d, .08, .004, .010)
        c.lines("trim", X(s, [(-.95, .52), (-.91, .68)]), d, .04, .006, .004, 8)
        plate(det["carbon"], [(s * .86, -2.10, .155), (s * .965, -1.86, .155), (s * .965, -1.86, .32), (s * .87, -2.06, .26)], (1, -.4, 0), .012)
        plate(det["wingc"], [(s * .56, 2.06, 1.00), (s * .56, 2.22, .99), (s * .56, 2.32, 1.10), (s * .56, 2.18, 1.11)], (1, 0, 0), .020)
    loft(det["wingc"], [[(f * .80, 2.24 - .06 * f * f + a * .24, 1.115 - .02 * f * f + .28 * (b + a * .14)) for a, b in [(-.5, 0), (-.42, .055), (-.15, .085), (.2, .06), (.5, .012), (.5, -.012), (.1, -.04), (-.3, -.045), (-.46, -.03)]] for f in [k / 8 - 1 for k in range(17)]])
    c.mirrors(-.58, .98, key="carbon")
    for x in (.50, .65):
        c.exhaust(x, .32, .056, 22)


CARS = dict(shikra=(SHIKRA, shikra, 1.38), sardar=(SARDAR, sardar, 2.15), faulad=(FAULAD, faulad, 2.15), nawab=(NAWAB, nawab, 1.62), badshah=(BADSHAH, badshah, 1.75), shahanshah=(SHAHANSHAH, shahanshah, 1.45),
            toofan=(TOOFAN, toofan, 1.56), nafees=(NAFEES, nafees, 1.40), baaz=(BAAZ, baaz, 1.30), muscle_gt=(MUSCLE, muscle, 1.46))


def build(name):
    C, detail, high = CARS[name]
    c = Car(name, C)
    detail(c)
    c.done(long=(4.4, 5.2), high=high, most=C.get("most", 52000))


if __name__ == "__main__":
    args = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    for car in [a for a in args if a in CARS] or CARS:
        build(car)
        if "preview" in args:
            H.pictures(car, args[args.index("preview") + 1], .66 if CARS[car][2] > 2 else .8, views=(0, 1, 2, 3, 4, 5) if car == "shikra" else (0, 2))
