# Detailed bikes, traced from a reference picture: a point of the picture and how far it is from the middle of the bike give its place in 3D.
#   blender -b --factory-startup -P models/bikes.py -- h2r            writes assets/bike_h2r.glb
# The rider, gloves, handlebars and meter come from Superbikes.blend (superbikes.py). Bike axes: x forward, y left, z up; metres.
import math
import os
import sys
import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hypercars as hc  # noqa: E402

PI = math.pi
F, RF, RR = .728, .304, .324  # half the wheelbase, wheel radii: car.gd's BIKE has the same
# The picture's camera (2688 x 1512), found from the outlines of the two wheels: place, yaw, pitch, roll, focal length / 1000 px.
CAM = [1.9321, -3.1771, .6325, 2.09189, -.00321, .00096, 3.34757]
KEEP = ("Controls", "Gloves", "Instruments", "LCD", "Rider", "TachCase", "TachNeedle")
SHIFT = Vector((.075, 0, -.062))  # they were made for the old, taller front


def axes():
    yaw, pitch, roll = CAM[3:6]
    d = Vector((math.cos(pitch) * math.cos(yaw), math.cos(pitch) * math.sin(yaw), math.sin(pitch)))
    r = d.cross(Vector((0, 0, 1))).normalized()
    u = r.cross(d)
    return r * math.cos(roll) + u * math.sin(roll), u * math.cos(roll) - r * math.sin(roll), d


RIGHT, UP, AHEAD = axes()
EYE = Vector(CAM[:3])


def ray(px, py):
    f = CAM[6] * 1000
    return (AHEAD + RIGHT * ((px - 1344) / f) - UP * ((py - 756) / f)).normalized()


def P(px, py, w):  # the point of the picture that lies w metres right of the middle
    v = ray(px, py)
    return EYE + v * ((-w - EYE.y) / v.y)


def flip(p):
    return Vector((p[0], -p[1], p[2]))


# ---------------- tools ----------------
def curve(pts, n):  # smooth line through the points, n steps between two of them
    pts = [Vector(p) for p in pts]
    if len(pts) < 3:
        return [pts[0].lerp(pts[-1], k / n) for k in range(n + 1)]
    d = [max((b - a).length, 1e-6) for a, b in zip(pts, pts[1:])]
    m = [(pts[1] - pts[0]) / d[0]]
    for i in range(1, len(pts) - 1):
        a, b = (pts[i] - pts[i - 1]) / d[i - 1], (pts[i + 1] - pts[i]) / d[i]
        m.append((a * d[i] + b * d[i - 1]) / (d[i] + d[i - 1]))
    m.append((pts[-1] - pts[-2]) / d[-1])
    out = []
    for i in range(len(pts) - 1):
        for k in range(n):
            t = k / n
            h = d[i]
            out.append(pts[i] * ((1 + 2 * t) * (1 - t) ** 2) + m[i] * (h * t * (1 - t) ** 2) + pts[i + 1] * (t * t * (3 - 2 * t)) + m[i + 1] * (h * t * t * (t - 1)))
    return out + [pts[-1]]


class Part:
    """One node of the model; `mats` maps a short name to a material slot."""

    def __init__(self, name, M, origin=(0, 0, 0)):
        self.name, self.M, self.origin = name, M, Vector(origin)
        self.bm = bmesh.new()
        self.uv = self.bm.loops.layers.uv.new("UVMap")
        self.own = self.bm.faces.layers.int.new("own_uv")
        self.used = []

    def mi(self, m):
        if m not in self.used:
            self.used.append(m)
        return self.used.index(m)

    def face(self, vs, m, uv=None):
        if len({v.index if v.index >= 0 else id(v) for v in vs}) < 3:
            return None
        f = self.bm.faces.new(vs)
        f.material_index = self.mi(m)
        if uv:
            f[self.own] = 1
            for l, c in zip(f.loops, uv):
                l[self.uv].uv = c
        return f

    def net(self, g, m, closed=False, uv=None):  # g[i][j]: a net of points
        vs = [[self.bm.verts.new(p) for p in r] for r in g]
        n = len(g[0])
        for i in range(len(g) - 1):
            for j in range(n if closed else n - 1):
                k = (j + 1) % n
                self.face((vs[i][j], vs[i][k], vs[i + 1][k], vs[i + 1][j]), m, uv and [uv(i, j), uv(i, j + 1), uv(i + 1, j + 1), uv(i + 1, j)])
        return vs

    def both(self, g, *a, **k):
        self.net(g, *a, **k)
        self.net([[flip(p) for p in r] for r in g], *a, **k)

    def sheet(self, rows, m, nu=4, nv=4, thick=.006, back=None, out=(0, -1, .2), two=True, relax=0):
        """A curved panel through rows of points (right side), with a real edge `thick` deep, on both sides of the bike."""
        nu, nv = max(2, nu - 1), max(2, nv - 1)
        a = [curve(r, nu) for r in rows]
        c = [curve([r[j] for r in a], nv) for j in range(len(a[0]))]
        g = [[c[j][i] for j in range(len(c))] for i in range(len(c[0]))]
        for _ in range(relax):  # irons out the small waves between the traced points; the edges stay, the middle line sinks with both halves
            new = [list(w) for w in g]
            for i in range(len(g) - 1):
                if i == 0 and abs(g[0][0].y) > 1e-4:
                    continue
                above = g[i - 1] if i else [flip(q) for q in g[1]]
                for k in range(1, len(g[i]) - 1):
                    new[i][k] = g[i][k] * .5 + (above[k] + g[i + 1][k] + g[i][k - 1] + g[i][k + 1]) * .125
            g = new
        nets = [(g, m)]
        if thick:
            I, J = len(g), len(g[0])
            inner = []
            for i in range(I):
                row = []
                for j in range(J):
                    n = (g[min(i + 1, I - 1)][j] - g[max(i - 1, 0)][j]).cross(g[i][min(j + 1, J - 1)] - g[i][max(j - 1, 0)])
                    n = n.normalized() if n.length > 1e-9 else Vector(out)
                    row.append(g[i][j] - (n if n.dot(Vector(out)) > 0 else -n) * thick)
                inner.append(row)
            if back:  # else the outer skin is seen from inside: materials are two-sided
                nets.append((inner, back))
            edge = [(0, j) for j in range(J)] + [(i, J - 1) for i in range(1, I)] + [(I - 1, j) for j in range(J - 2, -1, -1)] + [(i, 0) for i in range(I - 2, -1, -1)]
            nets.append(([[g[i][j] for i, j in edge], [inner[i][j] for i, j in edge]], m))
        for q, k in nets:
            (self.both if two else self.net)(q, k)

    def slab(self, pts, depth, m, bevel=.004, side=None, two=True, face=None):
        """A flat plate: outline on the right side, `depth` towards the middle, with a worked edge."""
        pts = [Vector(p) for p in pts]
        c = sum(pts, Vector()) / len(pts)
        d = Vector((0, depth, 0))
        b = Vector((0, bevel, 0))
        small = [p + (c - p).normalized() * bevel for p in pts]
        rings = [small, [p + b for p in pts], [p + d for p in pts]]
        for s in ((0, 1) if two else (0,)):
            r = [[flip(p) if s else p for p in ring] for ring in rings]
            vs = self.net(r, side or m, closed=True)
            self.face(vs[0], face or m)
            self.face(vs[-1], side or m)

    def turn(self, c, axis, profile, m, seg=20, two=False, uv=None, arc=None, cap=False):  # profile: (along the axis, radius)
        c, axis = Vector(c), Vector(axis).normalized()
        u = axis.orthogonal().normalized()
        v = axis.cross(u)
        a0, a1 = arc or (0, 2 * PI)
        n = seg + 1 if arc else seg
        g = [[c + axis * d + (u * math.cos(a0 + (a1 - a0) * k / seg) + v * math.sin(a0 + (a1 - a0) * k / seg)) * max(r, 1e-4) for k in range(n)] for d, r in profile]
        for s in ((0, 1) if two else (0,)):
            vs = self.net([[flip(p) for p in r] for r in g] if s else g, m, closed=not arc, uv=uv)
            if cap:
                self.face(vs[-1], m)

    def pipe(self, pts, r, m, n=10, steps=5, two=False, caps=False, flat=1.0, uv=None):
        """A tube along a smooth line; r is one radius or one for every point. uv: (start, end) along a strip texture."""
        line = curve(pts, steps) if steps > 1 else [Vector(p) for p in pts]
        rs = [r] * len(line) if not isinstance(r, (list, tuple)) else [v.x for v in curve([(x, i * .05, 0) for i, x in enumerate(r)], steps)]
        t = (line[1] - line[0]).normalized()
        a = t.cross(Vector((0, 1, 0)))
        a = (a if a.length > .1 else t.cross(Vector((0, 0, 1)))).normalized()
        g = []
        for i, p in enumerate(line):
            t = (line[min(i + 1, len(line) - 1)] - line[max(i - 1, 0)]).normalized()
            a = (a - t * a.dot(t)).normalized()
            b = t.cross(a)
            g.append([p + (a * math.cos(2 * PI * k / n) * flat + b * math.sin(2 * PI * k / n)) * rs[i] for k in range(n)])
        f = uv and (lambda i, j: (uv[0] + (uv[1] - uv[0]) * i / (len(line) - 1), .1 + .8 * j / n))
        for s in ((0, 1) if two else (0,)):
            vs = self.net([[flip(p) for p in q] for q in g] if s else g, m, closed=True, uv=f)
            if caps:
                self.face(vs[0], m)
                self.face(vs[-1], m)

    def bolt(self, p, n, r=.007, two=True, m="alloy"):
        n = Vector(n).normalized()
        self.turn(p, n, [(-.003, r), (.0022, r), (.0032, r * .8), (.0032, r * .48)], m, 8, two)
        self.turn(p, n, [(.0033, r * .5), (.0033, .0002)], "black", 6, two)

    def tree(self):
        self.bm.normal_update()
        return BVHTree.FromBMesh(self.bm)

    def decal(self, tree, top, low, m, off=.0022, n=30, k=3):
        """Paint between two lines of the picture, laid on what is already there."""
        g = []
        ups, lows = hc.resample([(*p, 0) for p in top], n), hc.resample([(*p, 0) for p in low], n)
        for i in range(k + 1):
            row = []
            for a, b in zip(ups, lows):
                q = a.lerp(b, i / k)
                hit, nor, _, _ = tree.ray_cast(EYE, ray(q.x, q.y))
                if hit is None:
                    return print("decal misses", self.name, q[:2])
                row.append(hit + (nor if nor.dot(EYE - hit) > 0 else -nor) * off)
            g.append(row)
        self.both(g, m)

    def word(self, tree, text, px, py, size, slope, m, off=.0015):  # readable on both sides
        for s in (1, -1):
            def place(x, y):
                hit, nor, _, _ = tree.ray_cast(EYE, ray(px + s * x, py - y + s * x * slope))
                q = hit + (nor if nor.dot(EYE - hit) > 0 else -nor) * off
                return q if s > 0 else flip(q)
            b = bmesh.new()
            hc.lettering(b, text, size, place, fine=2, fat=.025)
            for f in b.faces:
                self.face([self.bm.verts.new(v.co) for v in f.verts], m)
            b.free()

    def stud(self, tree, px, py, r=.007):
        hit, nor, _, _ = tree.ray_cast(EYE, ray(px, py))
        if hit is None:
            return print("bolt misses", self.name, px, py)
        self.bolt(hit, nor if nor.dot(EYE - hit) > 0 else -nor, r)

    def done(self, root, smooth=32, tile=70.0):
        bm = self.bm
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=2e-5)
        bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        for f in bm.faces:  # seen along the axis it faces most
            if not f[self.own]:
                k = max(range(3), key=lambda i: abs(f.normal[i]))
                for l in f.loops:
                    l[self.uv].uv = tuple(l.vert.co[i] * tile for i in range(3) if i != k)
        turn = Matrix.Rotation(-PI / 2, 4, "Z")  # the bike looks along -Y in Blender
        bm.transform(turn)
        bm.faces.layers.int.remove(self.own)
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        bm.free()
        for m in self.used:
            me.materials.append(self.M[m])
        me.shade_smooth()
        me.set_sharp_from_angle(angle=math.radians(smooth))
        o = bpy.data.objects.new(self.name, me)
        root.users_collection[0].objects.link(o)
        o.parent = root
        o.location = turn @ self.origin
        return o


# ---------------- pictures ----------------
def disc_picture(n=512):
    """A floating brake disc: drilled steel, and the black carrier it hangs on."""
    y, x = (np.mgrid[0:n, 0:n] + .5) / n * 2 - 1
    r, a = np.hypot(x, y), np.arctan2(y, x)
    rng = np.random.default_rng(3)
    steel = .60 + .05 * np.interp(r, np.linspace(0, 1, 240), rng.standard_normal(240))
    edge = .715 + .02 * np.cos(10 * a)
    g = np.where(r > edge, steel, .15)
    g = np.where((r > edge) & (r < edge + .012), .30, g)
    spokes = np.abs(((a / (2 * PI) * 10) % 1) - .5) * 2  # 0 between two arms
    g = np.where((r < edge - .01) & (r > .52) & (spokes < .52 - .9 * np.abs(r - .62)), .004, g)
    for k in range(10):
        t = (k + .5) * PI / 5
        for rad, size, tone in ((.47, .030, .003),):
            g = np.where(np.hypot(x - rad * np.cos(t), y - rad * np.sin(t)) < size, tone, g)
    for k in range(40):
        t = k * 2 * PI / 40
        for rad in ((.775, .925) if k % 2 else (.85,)):
            d = np.hypot(x - rad * np.cos(t), y - rad * np.sin(t))
            g = np.where(d < .027, .34, g)
            g = np.where(d < .021, .008, g)
    return np.dstack([g, g * .985, g * .95])


def tread_picture(n=256):
    """Across the tyre from bead to bead, and a sixth of the way round: smooth sport rubber with a few curved cuts."""
    v, u = np.mgrid[0:n, 0:n] / n
    h = np.ones((n, n))
    for u0, v0, du, dv, bend in ((.10, .30, .26, .10, .05), (.55, .33, .20, .13, .04), (.30, .47, .17, .10, -.03), (.80, .45, .18, .09, .04), (.05, .60, .2, .08, -.04), (.45, .62, .25, .09, .05), (.78, .67, .2, .07, .04)):
        for t in np.linspace(0, 1, 60):
            cu, cv = u0 + du * t, v0 + dv * t + bend * math.sin(PI * t)
            d = np.hypot((u - cu + .5) % 1 - .5, (v - cv) * 1.4)
            h = np.minimum(h, np.clip((d - .006 * math.sin(PI * min(max(t, .1), .9))) * 160, 0, 1))
    side = np.clip((np.abs(v - .5) - .36) * 30, 0, 1)
    g = (.105 - .03 * side) * (.35 + .65 * h)
    return np.dstack([g, g, g * 1.04]), h


def heat_picture(n=512):
    """Titanium from the engine (left) to the silencer (right): straw, purple and blue where it is hottest."""
    stops = [(0, (.50, .42, .34)), (.07, (.47, .33, .30)), (.12, (.34, .24, .50)), (.18, (.17, .30, .62)), (.24, (.17, .42, .62)), (.30, (.28, .27, .58)), (.36, (.48, .30, .48)), (.43, (.62, .44, .30)), (.50, (.64, .50, .36)),
             (.60, (.60, .50, .38)), (.72, (.55, .49, .42)), (1, (.56, .54, .51))]
    x = np.linspace(0, 1, n)
    rgb = np.stack([np.interp(x, [s[0] for s in stops], [s[1][c] for s in stops]) for c in range(3)], 1)
    return np.repeat(rgb[None], 8, 0)


def fine_weave():
    y, x = np.mgrid[0:64, 0:64]
    over = ((x // 16 + y // 16) % 4) < 2
    along = np.where(over, (y % 16) / 15.0, (x % 16) / 15.0)
    g = np.where(over, .25, .125) * (.65 + .35 * np.sin(PI * along))
    return np.dstack([g, g * 1.02, g * 1.05])


def mesh_picture():  # a woven grille
    y, x = np.mgrid[0:64, 0:64]
    line = np.minimum(np.abs((x + y) % 32 - 16), np.abs((x - y) % 32 - 16))
    g = np.where(line < 3, .42, .03)
    return np.dstack([g] * 3)


def materials(code, paint, tank, trim):
    m = hc.mat
    M = dict(paint=m("Mat_PaintSatin", paint, .27, .88), tank=m("Mat_PaintMirror", tank, .15, 1.0), trim=m("Race trim", trim, .22, .35), carbon=m("Carbon", (.03, .03, .032), .27, .25),
             black=m("Black", (.006, .006, .007), .55), matte=m("Satin black", (.036, .038, .042), .46, .15), metal=m("Dark metal", (.055, .058, .064), .42, .75), alloy=m("Alloy", (.62, .63, .64), .24, .95),
             cast=m("Cast alloy", (.40, .40, .385), .44, .75), gold=m("Fork gold", (.52, .37, .17), .24, .9), steel=m("Fork steel", (.60, .61, .63), .10, 1.0), seat=m("Saddle", (.018, .018, .021), .62),
             rubber=m("Tyre", (.02, .02, .021), .72), letters=m("Tyre letters", (.034, .034, .036), .55), face=m("Machined", (.72, .73, .74), .36, .7), disc=m("Disc", (.5, .5, .5), .30, .9), titan=m("Titanium", (.5, .45, .4), .22, .95),
             brushed=m("Silencer", (.50, .48, .45), .30, .95), red=m("Red", (.55, .02, .02), .3, .2), acrylic=m("Optical acrylic", (.42, .47, .52), .05), mirror=m("Iridium", (.10, .16, .2), .08, 1.0),
             tail=m("Taillight", (1, .01, .02), .25), mesh=m("Intake mesh", (.012, .012, .013), .6, .4))
    hc.texture(M["carbon"], code + "_weave", fine_weave())
    hc.texture(M["rubber"], code + "_tyre", *tread_picture(), bump=1.2)
    hc.texture(M["disc"], code + "_disc", disc_picture())
    hc.texture(M["mesh"], code + "_mesh", mesh_picture())
    hc.texture(M["titan"], code + "_heat", heat_picture())
    for k, a in (("acrylic", .30),):
        b = next(n for n in M[k].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        b.inputs["Alpha"].default_value = a
    b = next(n for n in M["tail"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value = (1, .01, .02, 1)
    b.inputs["Emission Strength"].default_value = 1.5
    return M


# ---------------- wheels ----------------
def wheel(M, root, front):
    R, w = (RF, .061) if front else (RR, .096)
    p = Part("RotorFront" if front else "RotorRear", M, (F if front else -F, 0, R))
    Y = (0, 1, 0)
    half = [(-.70, .219 - R), (-.80, .226 - R), (-.95, .246 - R), (-1.0, -.050), (-.965, -.033), (-.86, -.019), (-.68, -.0098), (-.45, -.0038), (-.22, -.0008), (0, 0)]
    prof = [(y * w, R + d) for y, d in half] + [(-y * w, R + d) for y, d in reversed(half[:-1])]
    n = len(prof) - 1
    p.turn((0, 0, 0), Y, prof, "rubber", 60, uv=lambda i, j: (j / 60 * 6, i / n))
    e = .72 * w
    rim = [(-e, .220), (-e - .003, .2215), (-e - .003, .214), (-e + .006, .207), (-e + .016, .203), (-.3 * w, .196), (0, .194)]
    p.turn((0, 0, 0), Y, rim + [(-y, r) for y, r in reversed(rim[:-1])], "metal", 48)
    for s in (-1, 1):
        for a in (.35, 3.0):
            p.turn((0, s * (e + .0036), 0), Y, [(0, .2145), (0, .2185)], "trim", 18, arc=(a, a + 1.9))
        for i, ch in enumerate("JUNOON ROAD   SPORT %s   " % ("120/70" if front else "200/55")):  # raised letters on the side
            for turn in (0, PI):
                if ch == " ":
                    continue
                a = turn - s * i * .092
                q = Matrix.Rotation(a, 3, "Y")
                bm = bmesh.new()
                hc.lettering(bm, ch, .015, lambda x, y: q @ Vector((-x * s, 0, y)), fine=2 if ch in "O0" else 0)
                r = R - .058 if front else R - .064
                at = q @ Vector((0, 0, r))
                for f in bm.faces:
                    p.face([p.bm.verts.new(v.co + at + Vector((0, s * (w * (.985 if front else .975) + .0012), 0))) for v in f.verts], "letters")
                bm.free()
    # five-armed star: two blades meet in a point at the rim
    y0, y1 = (.020, .030) if front else (.030, .052)
    for i in range(5):
        for k in (-1, 1):
            a = PI / 2 + i * 2 * PI / 5
            path = [(.034, k * .64), (.064, k * .60), (.100, k * .36), (.150, k * .185), (.203, k * .040)]
            line = curve([(r * math.cos(a + t), 0, r * math.sin(a + t)) for r, t in path], 3)
            rings, tops = [], {-1: [], 1: []}
            for j, q in enumerate(line):
                d = (line[min(j + 1, len(line) - 1)] - line[max(j - 1, 0)]).normalized()
                side = Vector((-d.z, 0, d.x))
                t = j / (len(line) - 1)
                b = .0165 - .0055 * t
                h = y0 + (y1 - y0) * t
                rings.append([q + side * x + Vector((0, y, 0)) for x, y in ((-b, -h * .55), (-b * .62, -h), (b * .62, -h), (b, -h * .55), (b, h * .55), (b * .62, h), (-b * .62, h), (-b, h * .55))])
                for s in (-1, 1):
                    f = .26 if front else .60
                    tops[s].append([q + side * x + Vector((0, s * (h + .0006), 0)) for x in (-b * f, b * f)])
            vs = p.net(rings, "black", closed=True)
            for s in (-1, 1):
                p.net(tops[s], "face")
        a = PI / 2 + (i + .5) * 2 * PI / 5
        for s in (-1, 1):
            p.bolt((.047 * math.cos(a), s * (y0 + .004), .047 * math.sin(a)), (0, s, 0), .0085, two=False)
    p.turn((0, 0, 0), Y, [(-y0 - .012, .013), (-y0 - .012, .024), (-y0 - .006, .030), (-y0, .056), (y0, .056), (y0 + .006, .030), (y0 + .012, .024), (y0 + .012, .013)], "black", 24)
    p.turn((0, 0, 0), Y, [(-.082 if front else -.052, .012), (-.082 if front else -.052, .017), (.082 if front else .09, .017), (.082 if front else .09, .012)], "metal", 16)
    r = .165 if front else .125
    for s in ((-1, 1) if front else (1,)):
        y = s * (.074 if front else .066)
        g = [[Vector((q * math.cos(2 * PI * k / 60), y + d, q * math.sin(2 * PI * k / 60))) for k in range(60)] for q, d in ((r * .40, -.002), (r, -.002), (r, .002), (r * .40, .002))]
        rad = (r * .40, r, r, r * .40)
        p.net(g, "disc", closed=True, uv=lambda i, j: (.5 + .5 * rad[i] / r * math.cos(2 * PI * j / 60), .5 + .5 * rad[i] / r * math.sin(2 * PI * j / 60)))
        p.turn((0, y, 0), Y, [(-.008, .030), (-.004, r * .41), (.004, r * .41), (.008, .030)], "black", 24)
        for k in range(10):
            a = (k + .5) * PI / 5
            p.turn((r * .70 * math.cos(a), y, r * .70 * math.sin(a)), (0, s, 0), [(-.004, .0088), (.0045, .0088), (.0055, .0065), (.0055, .003), (.003, .002)], "alloy", 10)
    return p.done(root, 34)


# ---------------- H2R ----------------
def h2r(M, root):
    def L(w, *px):
        return [P(x, y, w) for x, y in px]

    def Q(*pts):
        return [P(*p) for p in pts]
    wheel(M, root, True)
    wheel(M, root, False)

    # ---- tank: mirror finish, a sharp shoulder line, hollow flanks
    t = Part("FuelTank", M)
    up = (0, -.4, 1)
    ridge = Q((1088, 548, 0), (1126, 457, 0), (1200, 392, 0), (1310, 362, 0), (1395, 370, 0), (1465, 392, 0), (1535, 420, 0))
    t.sheet([ridge, [q + Vector((0, -.022, -.0008)) for q in ridge],  # level across the middle: no seam in the reflection
             Q((1088, 552, .045), (1129, 462, .062), (1203, 404, .082), (1311, 374, .092), (1396, 381, .088), (1462, 403, .075), (1530, 430, .06)),
             Q((1089, 556, .072), (1131, 466, .098), (1196, 452, .142), (1308, 420, .165), (1367, 408, .160), (1445, 428, .142), (1512, 448, .115)),
             Q((1090, 560, .080), (1133, 468, .106), (1200, 499, .152), (1302, 467, .181), (1366, 443, .174), (1440, 449, .158), (1505, 470, .130))], "tank", 5, 5, 0, out=up, relax=6)
    t.sheet([Q((1090, 560, .080), (1133, 468, .106), (1200, 499, .152), (1228, 508, .163)), Q((1091, 577, .080), (1128, 520, .092), (1186, 530, .118), (1228, 512, .160)), Q((1092, 593, .100), (1122, 584, .116), (1176, 562, .136), (1230, 516, .163))], "tank", 5, 5, 0)
    t.sheet([Q((1228, 509, .165), (1302, 469, .180), (1366, 446, .175), (1435, 455, .165), (1495, 486, .148), (1522, 520, .128)), Q((1232, 511, .167), (1312, 482, .172), (1372, 470, .152), (1435, 485, .146), (1492, 515, .142), (1522, 535, .13)),
             Q((1238, 514, .170), (1296, 520, .176), (1358, 532, .158), (1430, 542, .155), (1486, 545, .150), (1522, 545, .135)), Q((1240, 518, .170), (1280, 547, .188), (1355, 566, .192), (1440, 583, .188), (1484, 569, .172), (1522, 553, .150))], "tank", 5, 4, .004)
    tr = t.tree()
    t.stud(tr, 1268, 523, .008)
    t.word(tr, "JUNOON", 1303, 420, 35, .13, "metal")
    t.bolt(P(1401, 394, .075), (0, -.5, 1), .007)
    t.turn(P(1420, 385, 0) + Vector((0, 0, .004)), (-.12, 0, 1), [(0, .040), (.010, .040), (.013, .036), (.013, .026), (.010, .024), (.010, .001)], "metal", 32)
    for k in range(6):
        a = k * PI / 3
        t.bolt(P(1420, 385, 0) + Vector((.031 * math.cos(a), .031 * math.sin(a), .0175)), (-.12, 0, 1), .0035, two=False)
    t.done(root, 26)

    # ---- frame: green trellis
    f = Part("Frame", M)
    g = "trim"
    A, B = P(1085, 692, .140), P(1250, 682, .142)
    f.pipe([A, P(1150, 645, .143), P(1240, 577, .142), P(1312, 547, .132), P(1420, 515, .105), P(1545, 470, .05)], .0165, g, 10, 5, True)
    f.pipe([P(1155, 648, .141), B], .0135, g, 9, 1, True)
    f.pipe([B, P(1316, 556, .131)], .0135, g, 9, 1, True)
    f.pipe([B, P(1390, 606, .130), P(1545, 540, .055)], .0145, g, 9, 1, True)
    f.pipe([B, P(1335, 742, .135), P(1440, 830, .12)], .0145, g, 9, 1, True)
    f.pipe([P(1350, 690, .12), P(1440, 703, .11), P(1545, 560, .05)], .0125, g, 8, 1, True)
    f.pipe([P(1440, 703, .11), P(1390, 775, .12)], .0125, g, 8, 1, True)
    f.pipe([A, P(1066, 818, .148), P(1054, 920, .152), P(1042, 1002, .150)], [.0175, .019, .0195, .018], g, 10, 4, True)
    for q, r in ((A, .023), (B, .023), (P(1064, 820, .150), .023), (P(1054, 924, .154), .028), (P(1040, 1003, .152), .023)):
        f.turn(q, (0, -1, 0), [(-.022, r * .62), (-.022, r), (.020, r), (.024, r * .92), (.024, r * .68), (.004, r * .62), (.004, .001)], g, 16, True)
        f.turn(q, (0, -1, 0), [(.0045, r * .62), (.0045, .001)], "black", 12, True)
    f.pipe([P(1553, 492, .0), P(1575, 610, .0)], .032, g, 14, 1)
    # swingarm on the left side only, chain and sprocket
    hub = Vector((-F, .118, RR))
    f.sheet([[Vector((-.20, y, .455)), Vector((-.36, y * .4 + .066, .475)), Vector((-.55, .108 + (y > 0) * .035, .450)), hub + Vector((-.055, .0 + (y > 0) * .035, .050))] for y in (-.12, .12)], "metal", 5, 2, 0, two=False)
    f.sheet([[Vector((-.20, y, .345)), Vector((-.36, y * .4 + .066, .350)), Vector((-.55, .108 + (y > 0) * .035, .315)), hub + Vector((-.055, .0 + (y > 0) * .035, -.050))] for y in (-.12, .12)], "metal", 5, 2, 0, two=False)
    for y in (-.12, .12):
        f.sheet([[Vector((-.20, y, z0)), Vector((-.36, y * .4 + .066, z1)), Vector((-.55, .108 + (y > 0) * .035, z2)), hub + Vector((-.055, .0 + (y > 0) * .035, z3))] for z0, z1, z2, z3 in ((.455, .475, .450, .050), (.40, .41, .38, 0), (.345, .350, .315, -.050))], "metal", 5, 2, 0, two=False)
    f.turn(hub, (0, 1, 0), [(-.02, .03), (-.02, .062), (.034, .062), (.040, .055), (.040, .028), (.052, .026), (.052, .012), (.03, .01)], "metal", 24)
    f.turn((-F, .168, RR), (0, 1, 0), [(-.003, .055), (-.003, .100), (.003, .100), (.003, .055)], "gold", 34)
    for z0, z1 in ((RR + .100, .425), (RR - .100, .355)):
        f.pipe([(-F, .168, z0), (-.17, .150, z1)], .0065, "metal", 6, 1, flat=1.3)
    f.slab([(-F + x, .088, RR + z) for x, z in ((.075, -.075), (.12, -.05), (.12, .01), (.085, .03), (.06, -.02))], .02, "cast", two=False)
    # rear shock with its gold reservoir
    f.pipe([P(942, 688, .115), P(900, 700, .13)], .020, "metal", 12, 1, caps=True)
    f.pipe([P(925, 694, .122), P(872, 706, .137)], .0175, "gold", 12, 1)
    for k in range(6):
        a, b = P(925, 694, .122), P(872, 706, .137)
        q = a.lerp(b, .15 + k * .14)
        f.turn(q, b - a, [(-.002, .0175), (0, .0205), (.002, .0175)], "black" if k % 2 else "gold", 12)
    f.pipe([P(876, 705, .136), P(840, 713, .146)], .0245, "matte", 12, 1, caps=True)
    f.pipe([P(925, 705, .122), P(935, 745, .125), P(965, 778, .13), P(1010, 790, .13)], .0035, "alloy", 6, 4)
    # rearsets
    f.slab(L(.178, (890, 834), (958, 843), (1000, 884), (990, 915), (968, 925), (905, 898)), .008, "face", .003)
    f.slab(L(.1785, (921, 850), (928, 849), (962, 866), (956, 874), (948, 873)), .004, "black", .0005)
    f.slab(L(.172, (968, 893), (985, 900), (1035, 915), (1040, 935), (1020, 938), (985, 945), (958, 985), (940, 976), (935, 962), (962, 925)), .014, "face", .004)
    f.slab(L(.166, (955, 975), (975, 968), (1022, 1015), (1040, 1030), (1030, 1042), (1005, 1025)), .010, "face", .003)
    f.pipe([P(950, 970, .175), P(888, 958, .245)], .0095, "cast", 9, 1, True, True)
    for k in range(6):
        f.turn(P(950, 970, .175).lerp(P(888, 958, .245), .25 + k * .13), P(888, 958, .245) - P(950, 970, .175), [(-.002, .0095), (0, .0122), (.002, .0095)], "cast", 9, True)
    f.pipe([P(1008, 1032, .172), P(1040, 1030, .205)], .007, "alloy", 8, 1, True, True)
    for x, y, w in ((973, 925, .180), (1028, 926, .173), (950, 970, .176), (960, 998, .172), (1012, 992, .173)):
        f.bolt(P(x, y, w), (0, -1, 0), .0075)
    f.turn(P(1032, 800, .165), (0, .1, -1), [(-.022, .001), (-.022, .017), (-.012, .017), (.014, .014), (.022, .008), (.022, .001)], "gold", 14)
    f.pipe([P(1035, 822, .165), P(1036, 860, .165), P(1010, 880, .165)], .0055, "black", 7, 4)
    f.done(root, 44)

    # ---- engine
    e = Part("Engine", M)
    e.net([[Vector((x, y, z)) for x, z in ((-.20, .30), (-.22, .55), (-.12, .80), (.16, .84), (.30, .62), (.24, .32), (.06, .235), (-.12, .25))] for y in (-.115, .115)], "black", closed=True)
    for s in (0, 1):
        pts = [Vector((x, -.115 if s else .115, z)) for x, z in ((-.20, .30), (-.22, .55), (-.12, .80), (.16, .84), (.30, .62), (.24, .32), (.06, .235), (-.12, .25))]
        e.face([e.bm.verts.new(q) for q in pts], "black")
    e.slab(L(.165, (1100, 1040), (1160, 1045), (1200, 1015), (1310, 990), (1372, 965), (1388, 1010), (1380, 1096), (1290, 1105), (1160, 1062)), .10, "cast", .008)  # sump
    e.slab(L(.158, (1290, 890), (1345, 880), (1385, 880), (1392, 962), (1310, 990)), .10, "cast", .006)
    e.slab(L(.185, (1098, 800), (1150, 783), (1215, 788), (1250, 826), (1292, 858), (1345, 888), (1358, 930), (1312, 988), (1250, 1003), (1200, 1022), (1140, 1052), (1086, 1040), (1072, 960), (1068, 880)), .07, "matte", .010)
    c = P(1135, 880, .215)
    e.turn(c, (0, -1, 0), [(-.04, .104), (-.012, .101), (.004, .093), (.010, .082), (.012, .001)], "matte", 40, True)
    e.slab(L(.2305, (1077, 850), (1108, 815), (1114, 846), (1098, 888), (1080, 900), (1072, 880)), .010, "matte", .003)
    c = P(1242, 930, .193)
    e.turn(c, (0, -1, 0), [(-.01, .036), (.006, .036), (.008, .033), (.006, .030), (.007, .008), (.003, .005), (.003, .001)], "matte", 28, True)
    e.turn(P(1202, 824, .194), (0, -1, 0), [(-.02, .029), (.012, .026), (.016, .021), (.012, .016), (.006, .013), (.006, .001)], "black", 24, True)
    e.turn(P(1202, 824, .194), (0, -1, 0), [(.006, .010), (.011, .009), (.011, .004), (.007, .003)], "metal", 10, True)
    e.turn(P(1142, 1023, .186), (0, -1, 0), [(-.01, .020), (.006, .020), (.008, .017), (.002, .015), (.002, .001)], "matte", 18, True)
    e.turn(P(1142, 1023, .188), (0, -1, 0), [(0, .0125), (.003, .0115), (.003, .001)], "gold", 12, True)
    # supercharger housing with its red ring
    e.slab(L(.172, (1100, 790), (1103, 745), (1112, 712), (1138, 693), (1168, 697), (1232, 762), (1225, 790)), .07, "cast", .008)
    c = P(1138, 730, .176)
    e.turn(c, (0, -1, 0), [(-.02, .036), (.004, .035), (.007, .031), (.007, .0285)], "cast", 28, True)
    e.turn(c, (0, -1, 0), [(.006, .0285), (.009, .0275), (.009, .0245), (.006, .0235)], "red", 28, True)
    e.turn(c, (0, -1, 0), [(.0065, .0245), (.0065, .001)], "black", 24, True)
    for k in range(3):
        e.slab(L(.1845, (1126 + k * 7, 722), (1130 + k * 7, 722), (1130 + k * 7, 738), (1126 + k * 7, 738)), .002, "alloy", .0003)
    # turned metal duct above the clutch, and the big hose over it
    e.sheet([Q((1218, 792, .185), (1285, 752, .200), (1350, 748, .200), (1396, 758, .185)), Q((1240, 812, .192), (1290, 790, .212), (1345, 790, .212), (1385, 800, .192)), Q((1284, 858, .186), (1300, 850, .205), (1340, 850, .205), (1372, 850, .188)), Q((1300, 880, .178), (1312, 885, .190), (1340, 876, .190), (1360, 866, .180))], "paint", 4, 4, .012)
    e.sheet([Q((1218, 790, .160), (1285, 742, .165), (1350, 742, .165), (1396, 754, .160)), Q((1218, 792, .185), (1285, 752, .200), (1350, 748, .200), (1396, 758, .185))], "tank", 4, 2, .003, out=(0, -.2, 1))
    e.turn(P(1334, 832, .205), (0, -1, 0), [(.004, .016), (.007, .015), (.004, .012), (-.004, .011), (-.004, .001)], "black", 18, True)
    e.bolt(P(1336, 832, .206), (0, -1, 0), .006)
    e.pipe([P(1232, 752, .150), P(1262, 724, .150), P(1295, 712, .148), P(1370, 718, .150), P(1468, 730, .150)], .0195, "matte", 12, 4, True)
    e.pipe([P(1155, 672, .11), P(1300, 716, .12), P(1400, 740, .12)], .010, "black", 8, 3, True)
    # airbox and plugs behind the trellis
    e.slab(L(.105, (1235, 640), (1265, 570), (1300, 555), (1335, 575), (1320, 620), (1280, 655), (1255, 660)), .04, "matte", .006)
    e.turn(P(1262, 632, .107), (0, -1, 0), [(0, .024), (.008, .022), (.008, .016), (.001, .015), (.001, .001)], "metal", 20, True)
    e.slab(L(.125, (1205, 705), (1235, 698), (1265, 712), (1262, 738), (1225, 748), (1205, 730)), .04, "cast", .004)
    for x, y, w, r in ((1163, 702, .180, .0095), (1104, 755, .178, .009), (1142, 780, .190, .0085), (1190, 783, .190, .0085), (1093, 810, .19, .008), (1070, 862, .189, .007), (1073, 908, .189, .007), (1067, 974, .189, .0085), (1083, 1033, .188, .0085),
                       (1155, 1055, .187, .0085), (1199, 1010, .189, .0085), (1230, 1000, .189, .0085), (1283, 997, .189, .0085), (1319, 934, .188, .009), (1268, 1015, .170, .009), (1250, 1025, .170, .013), (1222, 712, .129, .010), (1376, 944, .162, .007), (1384, 919, .162, .009),
                       (1300, 1100, .168, .006), (1322, 1070, .170, .008), (1332, 1033, .170, .008)):
        e.bolt(P(x, y, w), (0, -1, 0), r)
    for x in (1218, 1270):  # ribs and bosses of the sump
        e.pipe([P(x, 1045, .168), P(x - 3, 1095, .166)], .0095, "cast", 8, 1, True, True)
    for k in range(6):
        e.slab(L(.176, (1322, 1028 + k * 9), (1362, 1052 + k * 9), (1362, 1056 + k * 9), (1322, 1032 + k * 9)), .02, "black", .001)
    # radiator
    lo, hi = P(1535, 1010, .15), P(1660, 800, .17)
    e.slab([Vector((lo.x - .02, -.155, lo.z)), Vector((lo.x + .02, -.155, lo.z)), Vector((hi.x + .02, -.165, hi.z)), Vector((hi.x - .02, -.165, hi.z))], .31, "black", .003, two=False)
    for k in range(22):
        q = lo.lerp(hi, (k + .5) / 22)
        e.slab([Vector((q.x + a, -.158, q.z + b)) for a, b in ((.018, -.002), (.027, -.002), (.027, .0015), (.018, .0015))], .316, "metal", .0003, two=False)
    e.done(root, 37)

    # ---- exhaust: four headers, one silencer
    x = Part("Exhaust", M)
    mid = P(1245, 1152, .10)
    for k, y in enumerate((-.118, -.042, .038, .114)):
        way = [P(*q, .118) for q in ((1424, 868), (1417, 960), (1422, 1045), (1404, 1108), (1352, 1143))]
        low = .026 * (k % 2)  # the second and fourth run under the others
        line = [Vector((q.x + .017 * k * (1 - i / 5), y, q.z - low * (i / 4) ** 2)) for i, q in enumerate(way)]
        end = mid + Vector((.060, .010 * (k - 1.5) + (y + .118) * .20, .016 - low * 1.25))
        x.pipe([line[0] + Vector((-.05, 0, .045)), *line, end, mid + Vector((-.02, 0, 0))], .0245, "titan", 12, 5, uv=(.0 + .015 * k, .54))
        x.turn(line[0].lerp(line[1], .28), line[1] - line[0], [(-.004, .0245), (-.002, .0262), (.002, .0262), (.004, .0245)], "brushed", 12)
        q = line[4].lerp(end, .45)
        x.turn(q, end - line[4], [(-.007, .0245), (-.005, .0268), (.005, .0268), (.007, .0245)], "brushed", 12)
    x.pipe([mid + Vector((.05, .015, 0)), mid, P(1180, 1138, .115), P(1110, 1108, .135), P(1050, 1062, .155), P(1012, 1034, .165)], [.036, .036, .034, .033, .033, .035], "titan", 16, 5, uv=(.52, .80))
    for (px, py, w), (qx, qy, qw), r in (((1200, 1143, .11), (1180, 1138, .115), .0355), ((1075, 1083, .147), (1062, 1072, .15), .0345), ((1125, 1116, .13), (1112, 1109, .134), .0345)):
        a, b = P(px, py, w), P(qx, qy, qw)
        x.turn(a, b - a, [(-.004, r - .002), (-.003, r + .0015), (.003, r + .0015), (.004, r - .002)], "brushed", 16)
    a, b = P(1020, 1040, .163), P(787, 905, .205)
    ax = (b - a).normalized()
    ln = (b - a).length
    x.turn(a, ax, [(0, .035), (.004, .0375), (.012, .0375), (.016, .036), (.022, .0385), (.034, .040), (.055, .046), (ln * .45, .056), (ln * .80, .058)], "brushed", 26)
    x.turn(a, ax, [(ln * .76, .0578), (ln * .765, .0605), (ln * .795, .0605), (ln * .80, .0578)], "alloy", 26)
    u = ax.cross(Vector((0, 1, 0))).normalized()  # the slanted mouth
    v = ax.cross(u)
    ring = lambda d, r, cut: [a + ax * (d + cut * math.cos(2 * PI * k / 26)) + (u * math.cos(2 * PI * k / 26) + v * math.sin(2 * PI * k / 26)) * r for k in range(26)]
    s = 1 if u.z > 0 else -1
    x.net([ring(ln * .80, .058, 0), ring(ln * .99, .057, s * .034), ring(ln * .995, .0555, s * .034), ring(ln * .97, .053, s * .034), ring(ln * .82, .050, 0)], "brushed", closed=True)
    vs = x.net([ring(ln * .82, .050, 0), ring(ln * .70, .036, 0)], "black", closed=True)
    x.face(vs[-1], "black")
    x.slab([P(900, 985, .20), P(925, 1000, .20), P(960, 985, .178), P(950, 965, .178)], .006, "alloy", .002, two=False)
    x.done(root, 34)

    # ---- seat, tail
    s = Part("Seat", M)
    s.sheet([Q((838, 516, 0), (930, 540, 0), (1015, 550, 0), (1060, 551, 0), (1096, 546, 0)), Q((842, 520, .07), (930, 547, .085), (1015, 556, .078), (1062, 556, .07), (1097, 553, .062)), Q((848, 548, .112), (930, 572, .130), (1010, 580, .118), (1062, 580, .102), (1096, 572, .088)),
             Q((862, 580, .118), (930, 597, .132), (1005, 612, .125), (1040, 630, .118), (1092, 602, .102)), Q((866, 584, .09), (930, 602, .10), (1005, 618, .10), (1040, 634, .09), (1090, 606, .08))], "seat", 5, 4, 0, out=up)
    s.slab(L(.078, (800, 440), (812, 412), (846, 406), (876, 412), (896, 448), (884, 482), (852, 491), (815, 474)), .156, "seat", .020, two=False)
    s.pipe([P(850, 480, .03), P(850, 530, .03)], .012, "alloy", 10, 1, True)
    s.pipe([P(872, 475, .03), P(885, 540, .03)], .010, "metal", 10, 1, True)
    s.sheet([Q((770, 437, .110), (795, 441, .108), (822, 468, .104), (838, 492, .100)), Q((770, 460, .122), (796, 468, .124), (820, 495, .124), (836, 512, .120)), Q((776, 482, .124), (798, 508, .130), (816, 526, .132), (834, 536, .130))], "seat", 4, 4, .016)
    # black plastic under the seat, and the strip that runs up beside the tank
    s.sheet([Q((858, 588, .115), (930, 604, .128), (1000, 618, .128), (1040, 640, .128), (1068, 672, .130)), Q((890, 625, .112), (940, 640, .122), (1000, 650, .126), (1045, 675, .130), (1072, 695, .134)), Q((925, 668, .100), (955, 690, .112), (1000, 715, .118), (1040, 735, .124), (1066, 740, .128)), Q((960, 700, .09), (980, 735, .100), (1005, 775, .105), (1035, 782, .112), (1060, 784, .118))], "matte", 4, 4, .006)
    s.sheet([Q((1044, 637, .128), (1100, 603, .128), (1178, 565, .146), (1232, 516, .170), (1262, 530, .172)), Q((1060, 652, .140), (1118, 618, .148), (1190, 575, .164), (1240, 532, .180), (1275, 538, .178)), Q((1082, 668, .138), (1130, 636, .146), (1196, 590, .160), (1246, 555, .172), (1292, 541, .172))], "matte", 5, 3, .008)
    tr = s.tree()
    s.stud(tr, 1062, 636, .008)
    s.turn(P(1055, 688, .134), (0, -1, 0), [(0, .009), (.004, .008), (.004, .001)], "cast", 10, True)
    s.turn(P(953, 687, .115), (0, -1, 0), [(-.01, .016), (.012, .012), (.012, .001)], "matte", 14, True)
    # rear hugger
    s.sheet([Q((836, 745, .088), (880, 758, .095), (906, 772, .100), (935, 772, .105)), Q((842, 805, .100), (880, 815, .115), (920, 818, .125), (965, 812, .125)), Q((862, 858, .100), (890, 872, .115), (925, 885, .125), (985, 880, .125)), Q((905, 905, .095), (925, 925, .11), (955, 940, .115), (1000, 930, .118))], "matte", 4, 4, .005)
    s.net([[P(x0, y0, w) for w in (.09, .045, 0, -.045, -.09)] for x0, y0 in ((836, 745), (880, 752), (930, 765), (985, 800), (1010, 860))], "matte")
    s.done(root, 30)

    c = Part("Tail", M)
    c.sheet([Q((668, 411, 0), (730, 402, 0), (800, 401, 0), (840, 403, 0)), Q((672, 412, .045), (732, 405, .062), (800, 404, .072), (838, 408, .072)), Q((682, 428, .066), (735, 430, .092), (765, 437, .108), (800, 442, .106))], "tank", 5, 4, .004, out=up)
    c.sheet([Q((682, 428, .066), (735, 430, .092), (766, 437, .110), (771, 440, .112)), Q((690, 475, .070), (735, 482, .088), (764, 478, .112), (773, 474, .118)), Q((703, 512, .072), (745, 522, .098), (792, 536, .130), (810, 540, .134))], "tank", 5, 5, .004)
    c.sheet([Q((703, 512, .072), (745, 522, .098), (792, 536, .130), (812, 541, .134), (848, 552, .132)), Q((735, 558, .078), (768, 560, .098), (800, 560, .122), (840, 575, .130), (872, 592, .128)), Q((790, 612, .080), (820, 610, .095), (845, 612, .108), (868, 620, .118), (900, 632, .116)), Q((826, 652, .080), (845, 655, .086), (862, 655, .094), (890, 662, .104), (926, 668, .106))], "tank", 4, 4, .004)
    c.sheet([Q((735, 560, .06), (800, 610, .062), (828, 652, .064)), Q((735, 566, 0), (800, 616, 0), (828, 656, 0))], "matte", 4, 2, .003, out=(0, 0, -1))
    c.sheet([Q((826, 655, .078), (862, 659, .09), (926, 672, .10)), Q((880, 690, .05), (920, 700, .06), (960, 705, .07))], "matte", 4, 2, .004)
    c.sheet([Q((664, 419, .0), (668, 420, .03), (683, 428, .064)), Q((676, 450, 0), (680, 452, .03), (690, 470, .068))], "tail", 4, 3, .006, out=(-1, 0, 0))
    c.sheet([Q((676, 451, 0), (680, 453, .03), (690, 472, .067)), Q((700, 512, 0), (703, 512, .03), (706, 514, .070)), Q((735, 562, 0), (736, 562, .03), (737, 562, .076))], "matte", 3, 3, .004, out=(-1, 0, 0))
    c.sheet([Q((660, 416, 0), (664, 417, .035), (684, 430, .070)), Q((668, 410, 0), (672, 411, .035), (690, 427, .070))], "steel", 4, 1, .004, out=(-1, 0, .5))
    tr = c.tree()
    c.decal(tr, [(678, 413), (730, 419), (760, 431)], [(676, 415), (725, 424), (756, 435)], "trim", n=18, k=1)
    c.done(root, 28)

    # ---- fairing: satin metal, a shoulder that rolls into a deep hollow
    b = Part("Fairings", M)
    b.sheet([Q((1345, 650, .186), (1400, 616, .198), (1455, 585, .206), (1525, 565, .212), (1590, 540, .216), (1650, 514, .216), (1760, 549, .206), (1872, 585, .180)),
             Q((1372, 662, .196), (1420, 645, .218), (1475, 625, .232), (1545, 605, .242), (1605, 585, .246), (1670, 566, .244), (1765, 580, .224), (1848, 606, .186)),
             Q((1420, 680, .200), (1445, 675, .222), (1492, 660, .240), (1560, 640, .252), (1620, 625, .256), (1685, 615, .250), (1762, 615, .226), (1822, 630, .190)),
             Q((1468, 700, .198), (1478, 694, .216), (1510, 680, .238), (1575, 658, .254), (1635, 646, .258), (1695, 642, .250), (1755, 645, .226), (1800, 650, .194)),
             Q((1463, 735, .192), (1480, 730, .200), (1515, 718, .214), (1572, 700, .230), (1630, 690, .244), (1686, 688, .244), (1740, 685, .226), (1776, 686, .200)),
             Q((1452, 785, .188), (1474, 785, .192), (1508, 782, .197), (1552, 776, .206), (1600, 762, .222), (1645, 752, .232), (1682, 752, .222), (1712, 760, .200)),
             Q((1444, 840, .184), (1466, 842, .188), (1496, 842, .192), (1532, 840, .198), (1568, 832, .208), (1600, 828, .216), (1626, 832, .210), (1648, 838, .194)),
             Q((1438, 900, .178), (1458, 902, .182), (1482, 904, .186), (1510, 905, .191), (1536, 902, .197), (1560, 900, .200), (1582, 902, .195), (1602, 906, .184)),
             Q((1442, 968, .168), (1457, 972, .171), (1474, 976, .174), (1492, 979, .177), (1510, 980, .179), (1527, 981, .180), (1542, 984, .176), (1555, 987, .170)),
             Q((1450, 1008, .160), (1458, 1016, .162), (1466, 1024, .164), (1474, 1032, .165), (1481, 1040, .166), (1488, 1046, .166), (1494, 1051, .164), (1500, 1056, .160))], "paint", 3, 3, .006, "black", relax=8)
    tr = b.tree()
    b.decal(tr, [(1470, 582), (1530, 570), (1590, 598), (1655, 627)], [(1472, 586), (1530, 598), (1590, 614), (1652, 628)], "trim")
    b.decal(tr, [(1532, 569), (1590, 594), (1655, 625)], [(1534, 573), (1588, 598), (1652, 628)], "alloy", .0030, 24, 1)
    b.decal(tr, [(1630, 526), (1652, 519), (1730, 543), (1800, 566)], [(1628, 531), (1660, 536), (1730, 552), (1796, 568)], "trim")
    for q in ((1470, 607), (1567, 627), (1677, 649)):
        b.stud(tr, *q)
    # carbon band along its top edge, and the corner at the frame
    b.sheet([Q((1395, 604, .188), (1460, 566, .196), (1550, 540, .198), (1612, 496, .196), (1662, 468, .196), (1700, 474, .200)), Q((1400, 612, .194), (1458, 577, .201), (1540, 554, .205), (1600, 520, .206), (1655, 490, .206), (1720, 500, .206)), Q((1402, 618, .198), (1456, 586, .205), (1528, 565, .210), (1592, 540, .214), (1651, 515, .214), (1740, 540, .206))], "carbon", 5, 3, .005)
    b.sheet([Q((1275, 685, .178), (1308, 665, .180), (1345, 645, .182), (1400, 612, .190)), Q((1290, 690, .184), (1322, 678, .188), (1358, 665, .190), (1405, 640, .194)), Q((1300, 690, .180), (1340, 692, .184), (1366, 688, .184), (1392, 674, .186))], "carbon", 4, 3, .006)
    b.stud(b.tree(), 1322, 676, .008)
    # lower wings: carbon end plate, two blades with a green edge
    b.sheet([Q((1410, 769, .305), (1450, 790, .305), (1492, 814, .302), (1560, 830, .285)), Q((1410, 812, .312), (1450, 826, .312), (1492, 838, .306), (1540, 838, .288)), Q((1411, 848, .306), (1432, 862, .306), (1470, 868, .302), (1520, 850, .290))], "carbon", 5, 4, .004)
    b.sheet([Q((1410, 769, .305), (1450, 790, .305), (1492, 814, .302), (1560, 830, .285), (1634, 826, .235)), Q((1432, 768, .20), (1462, 772, .20), (1505, 805, .205), (1560, 816, .210), (1630, 820, .215))], "carbon", 5, 3, .005, out=(0, 0, 1))
    b.sheet([Q((1345, 775, .300), (1410, 790, .305)), Q((1392, 768, .20), (1455, 780, .19))], "carbon", 5, 3, .004, out=(0, 0, 1))
    b.pipe([P(1345, 775, .300), P(1412, 791, .306)], .0032, "trim", 6, 1, True, True)
    b.sheet([Q((1300, 851, .285), (1385, 868, .290), (1465, 885, .290)), Q((1365, 846, .19), (1440, 860, .185), (1500, 874, .19))], "carbon", 4, 3, .004, out=(0, 0, 1))
    b.pipe([P(1300, 851, .286), P(1385, 868, .291), P(1466, 885, .291)], .0034, "trim", 6, 3, True, True)
    b.turn(P(1466, 885, .291), (0, -1, 0), [(-.003, .003), (-.003, .0075), (.003, .0075), (.003, .003)], "trim", 12, True)
    # front mudguard: a blade over the tyre and a plate down each fork leg
    arc = [(-.38 + 1.0 * k / 13) for k in range(14)]
    g = []
    for a in arc:
        r = RF + .020 + .030 * max(0, a - .05)
        nose = max(0, (a - .12) / .50)
        half = .074 * (1 - nose ** 2.2 * .86)
        g.append([Vector((F + (r - d) * math.sin(a), half * yy, RF + (r - d) * math.cos(a))) for yy, d in ((-1, .030), (-.97, .012), (-.72, .002), (-.36, -.003), (0, -.004), (.36, -.003), (.72, .002), (.97, .012), (1, .030))])
    b.net(g, "paint")
    b.net([[q + (Vector((F, q.y, RF)) - q).normalized() * .005 for q in r] for r in g], "black")
    b.sheet([Q((1768, 801, .100), (1850, 802, .096), (1912, 795, .088), (1965, 800, .080)), Q((1788, 850, .112), (1845, 832, .110), (1890, 838, .104), (1918, 838, .094)), Q((1792, 872, .114), (1822, 870, .116), (1842, 872, .118), (1870, 868, .102))], "paint", 4, 4, .005)
    b.sheet([Q((1782, 858, .113), (1812, 862, .117), (1840, 866, .119), (1866, 866, .104)), Q((1808, 925, .117), (1828, 928, .119), (1848, 928, .117), (1882, 925, .102)), Q((1846, 1023, .117), (1858, 1015, .118), (1876, 1005, .114), (1900, 985, .101))], "paint", 4, 4, .005)
    tr = b.tree()
    b.stud(tr, 1807, 882, .0085)
    b.stud(tr, 1843, 981, .0085)
    # fork legs, brakes
    foot, top = Vector((F, -.104, RF)), P(1625, 372, .104)
    way = (top - foot).normalized()
    b.turn(foot, way, [(.33, .021), (.33, .0275), (.345, .0290), (.36, .0275), (.375, .0275), (.39, .0265), (.63, .0265), (.64, .0240)], "gold", 18, True)
    b.turn(foot, way, [(.09, .0205), (.34, .0205)], "steel", 16, True)
    b.turn(foot, way, [(.32, .0215), (.325, .0262), (.337, .0262), (.34, .0215)], "black", 18, True)
    b.turn(foot, way, [(.0, .020), (.035, .024), (.05, .0285), (.125, .0285), (.13, .0215)], "black", 18, True)
    b.turn(foot, (0, -1, 0), [(-.03, .026), (.018, .026), (.021, .023), (.021, .017), (.010, .0155), (.010, .001)], "black", 22, True)
    b.turn(foot, (0, -1, 0), [(.0215, .0185), (.0235, .0175), (.0235, .0145), (.012, .0135)], "alloy", 20, True)
    b.pipe([P(1705, 988, .100), P(1745, 1000, .104), P(1800, 1022, .106)], .0125, "black", 9, 3, True, True)
    b.pipe([P(1690, 1100, .100), P(1745, 1102, .104), P(1815, 1098, .106)], .0125, "black", 9, 3, True, True)
    b.slab(L(.122, (1712, 990), (1736, 998), (1742, 1026), (1731, 1044), (1742, 1062), (1730, 1101), (1687, 1103), (1674, 1070), (1676, 1036), (1690, 1008)), .050, "cast", .009)
    for px, py in ((1712, 1022), (1709, 1076)):
        b.turn(P(px, py, .1225), (0, -1, 0), [(-.004, .0135), (.003, .0130), (.0045, .0105), (.002, .0095), (.002, .001)], "cast", 14, True)
    b.slab(L(.1235, (1690, 1040), (1720, 1040), (1720, 1057), (1688, 1057)), .003, "red", .001)
    for q in ((1697, 990, .110), (1684, 1098, .110)):
        b.turn(P(*q), (0, -1, 0), [(-.02, .010), (.004, .010), (.006, .008), (.006, .001)], "alloy", 12, True)
    b.bolt(P(1743, 1071, .108), (0, -1, 0), .009)
    b.pipe([P(1648, 822, .12), P(1665, 850, .115), P(1700, 895, .108), P(1706, 950, .104), P(1712, 985, .104)], .0048, "black", 7, 4, True)
    # rear-view glass on the back edge of the big wings: only the rider sees it
    a, d = P(1564, 345, .425), P(1640, 376, .345)
    b.both([[q + Vector((-.006, 0, z)) for q in (a, d)] for z in (.003, .042)], "mirror")
    b.done(root, 30)

    # ---- carbon nose
    n = Part("Cowl", M)
    fwd = (.6, -.6, .5)
    n.sheet([Q((2070, 566, 0), (2025, 518, 0), (1975, 470, 0), (1926, 424, 0)), Q((2064, 566, .012), (2015, 522, .028), (1958, 474, .040), (1900, 424, .048)), Q((2060, 570, .022), (2000, 540, .070), (1935, 508, .098), (1866, 460, .125))], "carbon", 4, 4, 0, out=fwd)
    n.sheet([Q((1926, 424, 0), (1900, 424, .048), (1866, 408, .085), (1790, 352, .132), (1700, 312, .152), (1610, 262, .168), (1548, 254, .176)), Q((1925, 450, .060), (1890, 445, .095), (1850, 428, .130), (1770, 372, .172), (1690, 335, .188), (1615, 295, .196), (1550, 275, .198)),
             Q((1935, 508, .098), (1866, 460, .125), (1835, 440, .160), (1750, 385, .200), (1680, 352, .208), (1615, 322, .210), (1557, 302, .206))], "carbon", 5, 4, .005, out=fwd)
    n.sheet([Q((1935, 508, .098), (1866, 460, .125), (1835, 440, .160), (1750, 385, .200), (1682, 356, .208)), Q((1915, 518, .125), (1862, 482, .155), (1822, 462, .185), (1745, 430, .212), (1678, 405, .216)), Q((1890, 523, .150), (1852, 502, .178), (1800, 495, .200), (1735, 485, .212), (1664, 466, .214))], "carbon", 5, 4, .005, out=fwd)
    n.sheet([Q((2060, 570, .022), (2000, 540, .070), (1935, 508, .098), (1890, 523, .150)), Q((2058, 573, .024), (2000, 549, .076), (1945, 535, .112), (1892, 526, .152)), Q((2050, 574, .030), (2000, 556, .076), (1945, 543, .110), (1890, 530, .148))], "carbon", 4, 2, .003, out=fwd)  # brow
    n.sheet([Q((1664, 466, .214), (1735, 485, .212), (1800, 495, .200), (1852, 502, .178), (1890, 523, .150)), Q((1660, 492, .212), (1740, 505, .206), (1800, 515, .194), (1845, 522, .176), (1872, 535, .158)), Q((1660, 532, .205), (1745, 558, .195), (1805, 574, .184), (1840, 584, .174), (1846, 566, .164))], "carbon", 4, 3, .004)
    # intake: a dark mouth behind a mesh
    mouth = Q((1836, 566, .160), (1846, 547, .160), (1888, 526, .140), (1968, 552, .098), (1902, 616, .118), (1850, 606, .150))
    for s_ in (0, 1):
        n.face([n.bm.verts.new((flip(q) if s_ else q) + Vector((-.012, 0, 0))) for q in mouth], "mesh")
    n.sheet([Q((1836, 566, .162), (1850, 606, .152), (1902, 616, .120), (1968, 552, .100), (2030, 560, .052)), Q((1822, 600, .176), (1852, 626, .160), (1922, 632, .118), (1985, 595, .084), (2026, 580, .050)), Q((1800, 645, .186), (1860, 640, .165), (1930, 640, .118), (1985, 634, .076), (2006, 630, .050))], "carbon", 4, 4, .005, out=fwd)
    n.sheet([Q((2050, 574, .030), (2060, 575, .015), (2070, 568, 0)), Q((2030, 595, .046), (2048, 598, .022), (2058, 598, 0)), Q((2006, 630, .050), (2020, 634, .025), (2030, 636, 0))], "carbon", 3, 4, 0, out=(1, 0, 0))
    n.sheet([Q((1985, 634, .076), (2006, 632, .05), (2030, 637, 0)), Q((1900, 690, .078), (1915, 695, .05), (1930, 700, 0)), Q((1830, 745, .08), (1835, 748, .05), (1840, 750, 0))], "black", 3, 3, 0, out=(0, 0, -1))
    # chin wings
    n.sheet([Q((1745, 642, .205), (1800, 648, .196), (1870, 640, .165), (1930, 640, .130), (1966, 640, .112)), Q((1762, 668, .232), (1812, 668, .222), (1880, 664, .190), (1940, 666, .152), (1980, 668, .128)), Q((1776, 686, .250), (1826, 682, .240), (1890, 682, .206), (1945, 686, .166), (1990, 692, .140))], "carbon", 4, 3, .005)
    tr = n.tree()
    n.decal(tr, [(1792, 652), (1828, 668), (1900, 668), (1984, 678)], [(1790, 654), (1826, 674), (1900, 675), (1986, 682)], "trim", n=36, k=1)
    n.decal(tr, [(1702, 326), (1770, 362), (1840, 410), (1920, 470), (1990, 521)], [(1704, 330), (1768, 367), (1836, 416), (1916, 475), (1988, 523)], "trim", n=60, k=1)
    # big upper wings
    n.sheet([Q((1838, 436, .200), (1790, 400, .275), (1735, 366, .360), (1660, 334, .420), (1582, 308, .430)), Q((1815, 440, .205), (1765, 408, .270), (1708, 376, .345), (1636, 348, .400), (1573, 326, .436)), Q((1760, 418, .208), (1715, 396, .262), (1668, 378, .325), (1616, 372, .385), (1564, 345, .432))], "carbon", 4, 3, .006, out=(0, -.3, 1))
    n.sheet([Q((1735, 395, .205), (1780, 418, .205), (1815, 440, .200)), Q((1738, 412, .235), (1772, 428, .235), (1800, 440, .230))], "black", 3, 2, .012, out=(0, -.2, -1))
    # inner face, dark: what the rider sees past the meter
    n.sheet([Q((1550, 258, .170), (1615, 268, .162), (1705, 318, .146), (1795, 358, .126)), Q((1580, 400, .180), (1640, 420, .180), (1720, 440, .170), (1810, 460, .140))], "black", 4, 3, .003)
    tr = n.tree()
    for q in ((1591, 262), (1689, 309), (1861, 406)):
        n.stud(tr, *q, .0085)
    n.done(root, 28)

    v = Part("Windscreen", M)
    v.sheet([Q((1684, 189, 0), (1760, 262, 0), (1845, 345, 0), (1926, 424, 0)), Q((1660, 189, .048), (1738, 262, .044), (1820, 345, .036), (1912, 424, .026)), Q((1622, 205, .105), (1700, 272, .098), (1788, 338, .084), (1890, 420, .056)), Q((1552, 252, .172), (1650, 284, .160), (1772, 342, .136), (1868, 408, .084))], "acrylic", 6, 5, 0, out=(.5, -.3, 1))
    edge = curve(Q((1684, 189, 0), (1660, 189, .048), (1622, 205, .105), (1552, 252, .172)), 6)
    v.pipe(edge, .0022, "black", 6, 1, True)
    v.done(root, 60)


BIKES = {"h2r": (h2r, (.215, .228, .236), (.74, .755, .77), (.045, .44, .04))}


def build(code, root):
    make, paint, tank, trim = BIKES[code]
    make(materials(code, paint, tank, trim), root)
    turn = Matrix.Rotation(-PI / 2, 3, "Z")
    dark = next(m for m in bpy.data.materials if m.name.startswith("Dark metal") and m.users)
    for o in root.children:
        if o.name.startswith("LCD"):  # the game draws the meter; Superbikes.blend has a still picture there
            o.data.materials[0] = next(m for m in bpy.data.materials if m.name.startswith("Black") and m.users)
        if o.name.startswith("Controls"):
            for q in o.material_slots:
                if q.material.name.startswith("Alloy"):
                    q.material = dark
        if o.name.split(".")[0] in KEEP and not o.get("moved"):
            o.location += turn @ SHIFT
            o["moved"] = True


def tris(root):
    return {o.name: sum(len(q.vertices) - 2 for q in o.data.polygons) for o in root.children if o.type == "MESH"}


def export(code, root):
    bpy.ops.object.select_all(action="DESELECT")
    hidden = [o for o in root.children if o.hide_get()]
    for o in hidden:
        o.hide_set(False)
    root.select_set(True)
    for o in root.children:
        if o.type == "MESH":
            o.select_set(True)
    out = os.path.join(HERE, "..", "assets", "bike_%s.glb" % code)
    bpy.ops.export_scene.gltf(filepath=out, export_format="GLB", use_selection=True, export_yup=True, export_animations=False)
    for o in hidden:
        o.hide_set(True)
    print("%s: %d triangles, %d KB" % (code, sum(tris(root).values()), os.path.getsize(out) // 1024))


if __name__ == "__main__":
    for code in sys.argv[sys.argv.index("--") + 1:]:
        bpy.ops.wm.open_mainfile(filepath=os.path.join(HERE, "Superbikes.blend"))
        root = bpy.data.objects[code]
        root.location = (0, 0, 0)
        for o in list(root.children):
            if o.type == "MESH" and o.name.split(".")[0] not in KEEP:
                bpy.data.objects.remove(o)
        build(code, root)
        export(code, root)
