# Detailed bikes, traced from reference pictures (all four taken by the same camera): a point of the picture and how far it is from the middle of the bike give its place in 3D.
#   blender -b --factory-startup -P models/bikes.py -- h2r panigale s1000rr hayabusa   writes assets/bike_*.glb
# The rider, gloves, handlebars and meter come from Superbikes.blend (superbikes.py). Bike axes: x forward, y left, z up; metres.
import math
import os
import sys
import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.geometry import delaunay_2d_cdt

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import hypercars as hc  # noqa: E402

PI = math.pi
F, RF, RR = .728, .304, .324  # half the wheelbase, wheel radii: car.gd's BIKE has the same
# The picture's camera (2688 x 1512), found from the outlines of the two wheels: place, yaw, pitch, roll, focal length / 1000 px.
CAM = [1.9321, -3.1771, .6325, 2.09189, -.00321, .00096, 3.34757]
KEEP = ("Controls", "Gloves", "Instruments", "LCD", "PilotLights", "Rider", "SpeedCase", "SpeedNeedle", "TachCase", "TachNeedle")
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
class Skin:
    """A smooth side of the body: some points of the picture with their distance from the middle, and all that lies between them."""

    def __init__(self, *pts):
        p = np.array(pts, float)
        self.at = p[:, :2] / 1000
        n = len(p)
        A = np.zeros((n + 3, n + 3))
        A[:n, :n] = self.near(self.at) + np.eye(n) * 1e-4
        A[:n, n:] = np.c_[np.ones(n), self.at]
        A[n:, :n] = A[:n, n:].T
        self.k = np.linalg.solve(A, np.r_[p[:, 2], 0, 0, 0])

    def near(self, q):
        d = ((q[:, None] - self.at[None]) ** 2).sum(-1)
        return d * np.log(d + 1e-12)

    def __call__(self, x, y):
        q = np.array([[x / 1000, y / 1000]])
        w = float((self.near(q) @ self.k[:-3])[0] + self.k[-3] + q[0] @ self.k[-2:])
        return P(x, y, 0 if abs(w) < .006 else w)


def laid(tree):  # the same for what is already built
    def at(x, y):
        hit = tree.ray_cast(EYE, ray(x, y))[0]
        assert hit, "nothing at %d, %d" % (x, y)
        return hit
    return at


def flat(w):
    return lambda x, y: P(x, y, w)


def inside(q, loop):
    odd = False
    for (ax, ay), (bx, by) in zip(loop, loop[1:] + loop[:1]):
        if (ay > q[1]) != (by > q[1]) and q[0] < (bx - ax) * (q[1] - ay) / (by - ay) + ax:
            odd = not odd
    return odd


def rounded(line, r, step):  # a closed outline with round corners and no side longer than step
    pts = [Vector(p) for p in line]
    out = []
    for i, p in enumerate(pts):
        a, b = pts[i - 1] - p, pts[(i + 1) % len(pts)] - p
        q0, q1 = p + a * min(.4, r / a.length), p + b * min(.4, r / b.length)
        bend = a.normalized().dot(b.normalized())
        out += [q0, q0 * .25 + p * .5 + q1 * .25, q1] if bend > -.97 else [p]
    full = []
    for a, b in zip(out, out[1:] + out[:1]):
        n = max(1, math.ceil((b - a).length / step))
        full += [a.lerp(b, k / n) for k in range(n)]
    return full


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

    def panel(self, skin, line, m, holes=(), thick=.004, lift=0.0, step=20, r=7, bevel=.0016, two=True):
        """A piece of a skin with any outline (in the picture) and holes, with worked edges. thick=0: paint on it."""
        loops = [rounded(q, r, step) for q in (line, *holes)]
        solid = lambda q: inside(q, loops[0]) and not any(inside(q, h) for h in loops[1:])
        pts, sides = [], []
        for q in loops:
            sides += [(len(pts) + i, len(pts) + (i + 1) % len(q)) for i in range(len(q))]
            pts += q
        rim = len(pts)
        ends = np.array([[*pts[a], *pts[b]] for a, b in sides])

        def far(q):  # from the nearest edge
            a, d = ends[:, :2], ends[:, 2:] - ends[:, :2]
            t = np.clip(((q - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-9), 0, 1)
            return np.sqrt(((a + d * t[:, None] - q) ** 2).sum(1).min())
        if thick and bevel:
            for a, b in sides:
                d = pts[b] - pts[a]
                for s in (-1, 1):
                    q = (pts[a] + pts[b]) / 2 + Vector((-d.y, d.x)).normalized() * 4.5 * s
                    if solid(q) and far(np.array(q)) > 3.5:
                        pts.append(q)
        x0, x1, y0, y1 = (f(q[i] for q in loops[0]) for i in (0, 1) for f in (min, max))
        for j in range(int((y1 - y0) / step) + 1):
            for i in range(int((x1 - x0) / step) + 2):
                q = Vector((x0 + (i + (j % 2) * .5) * step, y0 + (j + .5) * step * .9))
                if solid(q) and far(np.array(q)) > step * .55:
                    pts.append(q)
        flat_, _, tri, old, _, _ = delaunay_2d_cdt(pts, sides, [], 0, 1e-3)
        tri = [t for t in tri if solid(sum((flat_[i] for i in t), Vector((0, 0))) / 3)]
        top, low = {}, {}
        for i in {i for t in tri for i in t}:
            x, y = flat_[i]
            q = skin(x, y)
            n = (skin(x + 2, y) - skin(x - 2, y)).cross(skin(x, y + 2) - skin(x, y - 2)).normalized()
            n = n if n.dot(EYE - q) > 0 else -n
            edge = thick and any(k < rim for k in old[i])
            top[i], low[i] = q + n * (lift - (bevel if edge else 0)), q + n * (lift - thick)
            if abs(q.y) < 1e-6:
                top[i].y = low[i].y = 0
        count = {}
        for t in tri:
            for a, b in zip(t, [*t[1:], t[0]]):
                count[frozenset((a, b))] = None if frozenset((a, b)) in count else (a, b)
        for s in ((0, 1) if two else (0,)):
            f = flip if s else (lambda q: q)
            up = {i: self.bm.verts.new(f(q)) for i, q in top.items()}
            for t in tri:
                self.face([up[i] for i in t], m)
            if thick:
                down = {i: self.bm.verts.new(f(low[i])) for e in count.values() if e for i in e}
                for e in count.values():
                    if e and not (abs(top[e[0]].y) < 1e-6 and abs(top[e[1]].y) < 1e-6):
                        self.face((up[e[0]], up[e[1]], down[e[1]], down[e[0]]), m)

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

    def word(self, tree, text, px, py, size, slope, m, off=.0015, spin=0, two=True):  # readable on both sides
        for s in ((1, -1) if two else (1,)):
            def place(x, y):
                x *= s
                x, y = x * math.cos(spin) - y * math.sin(spin), x * math.sin(spin) + y * math.cos(spin)
                hit, nor, _, _ = tree.ray_cast(EYE, ray(px + x, py - y + x * slope))
                assert hit, "%s: nothing at %d, %d" % (text, px + x, py - y + x * slope)
                q = hit + (nor if nor.dot(EYE - hit) > 0 else -nor) * off
                return q if s > 0 else flip(q)
            b = bmesh.new()
            hc.lettering(b, text, size, place, fine=2, fat=.025)
            for f in b.faces:
                self.face([self.bm.verts.new(v.co) for v in f.verts], m)
            b.free()

    def stud(self, tree, px, py, r=.007, two=True):
        hit, nor, _, _ = tree.ray_cast(EYE, ray(px, py))
        if hit is None:
            return print("bolt misses", self.name, px, py)
        self.bolt(hit, nor if nor.dot(EYE - hit) > 0 else -nor, r, two)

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


def heat_picture(calm=0, n=512):
    """Titanium from the engine (left) to the silencer (right): straw, purple and blue where it is hottest."""
    stops = [(0, (.50, .42, .34)), (.07, (.47, .33, .30)), (.12, (.34, .24, .50)), (.18, (.17, .30, .62)), (.24, (.17, .42, .62)), (.30, (.28, .27, .58)), (.36, (.48, .30, .48)), (.43, (.62, .44, .30)), (.50, (.64, .50, .36)),
             (.60, (.60, .50, .38)), (.72, (.55, .49, .42)), (1, (.56, .54, .51))]
    x = np.linspace(0, 1, n)
    rgb = np.stack([np.interp(x, [s[0] for s in stops], [s[1][c] for s in stops]) for c in range(3)], 1)
    return np.repeat((rgb * (1 - calm) + np.array((.42, .35, .30)) * calm)[None], 8, 0)


def fine_weave(bright=1):
    y, x = np.mgrid[0:64, 0:64]
    over = ((x // 16 + y // 16) % 4) < 2
    along = np.where(over, (y % 16) / 15.0, (x % 16) / 15.0)
    g = np.where(over, .25, .125) * bright * (.65 + .35 * np.sin(PI * along))
    return np.dstack([g, g * 1.02, g * 1.05])


def mesh_picture():  # a woven grille
    y, x = np.mgrid[0:64, 0:64]
    line = np.minimum(np.abs((x + y) % 32 - 16), np.abs((x - y) % 32 - 16))
    g = np.where(line < 3, .42, .03)
    return np.dstack([g] * 3)


def materials(code, colours, bright=1, calm=0):  # what is not as on the H2R: colours, how clear the weave of the carbon and how pale the heat colours are
    m = hc.mat
    M = dict(paint=m("Mat_PaintSatin", (.215, .228, .236), .27, .88), tank=m("Mat_PaintMirror", (.74, .755, .77), .15, 1.0), trim=m("Race trim", (.045, .44, .04), .22, .35), carbon=m("Carbon", (.03, .03, .032), .27, .25),
             black=m("Black", (.006, .006, .007), .55), matte=m("Satin black", (.036, .038, .042), .46, .15), metal=m("Dark metal", (.055, .058, .064), .42, .75), alloy=m("Alloy", (.62, .63, .64), .24, .95),
             cast=m("Cast alloy", (.40, .40, .385), .44, .75), gold=m("Fork gold", (.52, .37, .17), .24, .9), steel=m("Fork steel", (.60, .61, .63), .10, 1.0), seat=m("Saddle", (.018, .018, .021), .62),
             rubber=m("Tyre", (.02, .02, .021), .72), letters=m("Tyre letters", (.034, .034, .036), .55), face=m("Machined", (.72, .73, .74), .36, .7), disc=m("Disc", (.5, .5, .5), .30, .9), titan=m("Titanium", (.5, .45, .4), .22, .95),
             brushed=m("Silencer", (.50, .48, .45), .30, .95), red=m("Red", (.55, .02, .02), .3, .2), acrylic=m("Optical acrylic", (.42, .47, .52), .05), mirror=m("Iridium", (.10, .16, .2), .08, 1.0),
             tail=m("Taillight", (1, .01, .02), .25), mesh=m("Intake mesh", (.012, .012, .013), .6, .4), bronze=m("Bronze case", (.20, .165, .105), .46, .7), white=m("White", (.80, .80, .80), .22), amber=m("Amber", (.60, .24, .03), .2),
             drl=m("Daylight", (.9, .95, 1), .2), lens=m("Lens", (.45, .5, .55), .08, .9))
    M.update({k: m(*v) for k, v in colours.items()})
    hc.texture(M["carbon"], code + "_weave", fine_weave(bright))
    hc.texture(M["rubber"], code + "_tyre", *tread_picture(), bump=1.2)
    hc.texture(M["disc"], code + "_disc", disc_picture())
    hc.texture(M["mesh"], code + "_mesh", mesh_picture())
    hc.texture(M["titan"], code + "_heat", heat_picture(calm))
    for k, a in (("acrylic", .30),):
        b = next(n for n in M[k].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        b.inputs["Alpha"].default_value = a
    b = next(n for n in M["tail"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value = (1, .01, .02, 1)
    b.inputs["Emission Strength"].default_value = 1.5
    b = next(n for n in M["drl"].node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Emission Color"].default_value = (.85, .93, 1, 1)
    b.inputs["Emission Strength"].default_value = 1.2
    return M


# ---------------- wheels ----------------
ARMS = {"star": (5, ((.034, .64), (.064, .60), (.100, .36), (.150, .185), (.203, .040)), .0165, "black"),  # how many, the way of one blade (radius, angle), its half width
        "twin": (5, ((.034, .55), (.064, .40), (.100, .24), (.150, .165), (.203, .150)), .0108, "matte"),
        "seven": (7, ((.034, .20), (.064, .11), (.110, .055), (.165, .065), (.203, .170)), .0110, "black")}


def wheel(M, root, front, kind="star", rim_m="metal", arcs=((.35, 1.9, "trim"), (3.0, 1.9, "trim")), disc=1):
    """disc: which side the back brake is on (1 = left)."""
    R, w = (RF, .061) if front else (RR, .096)
    p = Part("RotorFront" if front else "RotorRear", M, (F if front else -F, 0, R))
    Y = (0, 1, 0)
    half = [(-.70, .219 - R), (-.80, .226 - R), (-.95, .246 - R), (-1.0, -.050), (-.965, -.033), (-.86, -.019), (-.68, -.0098), (-.45, -.0038), (-.22, -.0008), (0, 0)]
    prof = [(y * w, R + d) for y, d in half] + [(-y * w, R + d) for y, d in reversed(half[:-1])]
    n = len(prof) - 1
    p.turn((0, 0, 0), Y, prof, "rubber", 60, uv=lambda i, j: (j / 60 * 6, i / n))
    e = .72 * w
    rim = [(-e, .220), (-e - .003, .2215), (-e - .003, .214), (-e + .006, .207), (-e + .016, .203), (-.3 * w, .196), (0, .194)]
    p.turn((0, 0, 0), Y, rim + [(-y, r) for y, r in reversed(rim[:-1])], rim_m, 48)
    for s in (-1, 1):
        for a, ln, k in arcs:
            p.turn((0, s * (e + .0036), 0), Y, [(0, .2145), (0, .2185)], k, 18, arc=(a, a + ln))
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
    # arms of two blades each; on the star they meet in a point at the rim
    arms, way, wide, arm_m = ARMS[kind]
    y0, y1 = (.020, .030) if front else (.030, .052)
    for i in range(arms):
        for k in (-1, 1):
            a = PI / 2 + i * 2 * PI / arms
            line = curve([(r * math.cos(a + k * t), 0, r * math.sin(a + k * t)) for r, t in way], 3)
            rings, tops = [], {-1: [], 1: []}
            for j, q in enumerate(line):
                d = (line[min(j + 1, len(line) - 1)] - line[max(j - 1, 0)]).normalized()
                side = Vector((-d.z, 0, d.x))
                t = j / (len(line) - 1)
                b = wide * (1 - .333 * t)
                h = y0 + (y1 - y0) * t
                rings.append([q + side * x + Vector((0, y, 0)) for x, y in ((-b, -h * .55), (-b * .62, -h), (b * .62, -h), (b, -h * .55), (b, h * .55), (b * .62, h), (-b * .62, h), (-b, h * .55))])
                for s in (-1, 1):
                    f = .26 if front else .60
                    tops[s].append([q + side * x + Vector((0, s * (h + .0006), 0)) for x in (-b * f, b * f)])
            p.net(rings, arm_m, closed=True)
            for s in ((-1, 1) if kind == "star" else ()):
                p.net(tops[s], "face")
        a = PI / 2 + (i + .5) * 2 * PI / arms
        for s in (-1, 1):
            p.bolt((.047 * math.cos(a), s * (y0 + .004), .047 * math.sin(a)), (0, s, 0), .0085, two=False)
    p.turn((0, 0, 0), Y, [(-y0 - .012, .013), (-y0 - .012, .024), (-y0 - .006, .030), (-y0, .056), (y0, .056), (y0 + .006, .030), (y0 + .012, .024), (y0 + .012, .013)], "black", 24)
    p.turn((0, 0, 0), Y, [(-.082 if front else -.052, .012), (-.082 if front else -.052, .017), (.082 if front else .09, .017), (.082 if front else .09, .012)], "metal", 16)
    r = .165 if front else .125
    for s in ((-1, 1) if front else (disc,)):
        y = s * (.074 if front else .066)
        g = [[Vector((q * math.cos(2 * PI * k / 60), y + d, q * math.sin(2 * PI * k / 60))) for k in range(60)] for q, d in ((r * .40, -.002), (r, -.002), (r, .002), (r * .40, .002))]
        rad = (r * .40, r, r, r * .40)
        p.net(g, "disc", closed=True, uv=lambda i, j: (.5 + .5 * rad[i] / r * math.cos(2 * PI * j / 60), .5 + .5 * rad[i] / r * math.sin(2 * PI * j / 60)))
        p.turn((0, y, 0), Y, [(-.008, .030), (-.004, r * .41), (.004, r * .41), (.008, .030)], "black", 24)
        for k in range(10):
            a = (k + .5) * PI / 5
            p.turn((r * .70 * math.cos(a), y, r * .70 * math.sin(a)), (0, s, 0), [(-.004, .0088), (.0045, .0088), (.0055, .0065), (.0055, .003), (.003, .002)], "alloy", 10)
    if kind == "twin" and not front:  # the open hub of a one-sided swingarm
        p.turn((0, 0, 0), (0, -1, 0), [(.040, .046), (.056, .046), (.060, .042), (.060, .035)], "face", 30)
        p.turn((0, 0, 0), (0, -1, 0), [(.060, .035), (.063, .034), (.063, .031), (.060, .030)], "red", 30)
        p.turn((0, 0, 0), (0, -1, 0), [(.060, .030), (.072, .028), (.074, .024), (.066, .020), (.030, .019), (.030, .001)], "metal", 30)
        for i in range(5):
            a = PI / 2 + i * 2 * PI / 5
            q = Vector((.050 * math.cos(a), -.052, .050 * math.sin(a)))
            p.turn(q, (0, -1, 0), [(-.02, .013), (.004, .013), (.005, .011), (.005, .001)], "face", 14)
            p.bolt(q + Vector((0, -.005, 0)), (0, -1, 0), .009, two=False)
    return p.done(root, 34)


# ---------------- what the bikes share ----------------
def one_arm(f):
    """Swingarm on the left side only, chain and sprocket."""
    hub = Vector((-F, .118, RR))
    f.sheet([[Vector((-.20, y, .455)), Vector((-.36, y * .4 + .066, .475)), Vector((-.55, .108 + (y > 0) * .035, .450)), hub + Vector((-.055, .0 + (y > 0) * .035, .050))] for y in (-.12, .12)], "metal", 5, 2, 0, two=False)
    f.sheet([[Vector((-.20, y, .345)), Vector((-.36, y * .4 + .066, .350)), Vector((-.55, .108 + (y > 0) * .035, .315)), hub + Vector((-.055, .0 + (y > 0) * .035, -.050))] for y in (-.12, .12)], "metal", 5, 2, 0, two=False)
    for y in (-.12, .12):
        f.sheet([[Vector((-.20, y, z0)), Vector((-.36, y * .4 + .066, z1)), Vector((-.55, .108 + (y > 0) * .035, z2)), hub + Vector((-.055, .0 + (y > 0) * .035, z3))] for z0, z1, z2, z3 in ((.455, .475, .450, .050), (.40, .41, .38, 0), (.345, .350, .315, -.050))], "metal", 5, 2, 0, two=False)
    f.turn(hub, (0, 1, 0), [(-.02, .03), (-.02, .062), (.034, .062), (.040, .055), (.040, .028), (.052, .026), (.052, .012), (.03, .01)], "metal", 24)
    chain(f)
    f.slab([(-F + x, .088, RR + z) for x, z in ((.075, -.075), (.12, -.05), (.12, .01), (.085, .03), (.06, -.02))], .02, "cast", two=False)


def chain(f):
    f.turn((-F, .168, RR), (0, 1, 0), [(-.003, .055), (-.003, .100), (.003, .100), (.003, .055)], "gold", 34)
    for z0, z1 in ((RR + .100, .425), (RR - .100, .355)):
        f.pipe([(-F, .168, z0), (-.17, .150, z1)], .0065, "metal", 6, 1, flat=1.3)


def radiator(e, lo, hi, w0, w1, n, m="metal"):
    e.slab([Vector((lo.x - .02, -w0, lo.z)), Vector((lo.x + .02, -w0, lo.z)), Vector((hi.x + .02, -w1, hi.z)), Vector((hi.x - .02, -w1, hi.z))], 2 * w0, "black", .003, two=False)
    for k in range(n):
        q = lo.lerp(hi, (k + .5) / n)
        e.slab([Vector((q.x + a, -w0 - .003, q.z + b)) for a, b in ((.018, -.002), (.027, -.002), (.027, .0015), (.018, .0015))], 2 * w0 + .006, m, .0003, two=False)


def mudguard(b, m, inner="black"):  # a blade over the front tyre
    g = []
    for a in [(-.38 + 1.0 * k / 13) for k in range(14)]:
        r = RF + .020 + .030 * max(0, a - .05)
        nose = max(0, (a - .12) / .50)
        half = .074 * (1 - nose ** 2.2 * .86)
        g.append([Vector((F + (r - d) * math.sin(a), half * yy, RF + (r - d) * math.cos(a))) for yy, d in ((-1, .030), (-.97, .012), (-.72, .002), (-.36, -.003), (0, -.004), (.36, -.003), (.72, .002), (.97, .012), (1, .030))])
    b.net(g, m)
    b.net([[q + (Vector((F, q.y, RF)) - q).normalized() * .005 for q in r] for r in g], inner)


def fork(b, top, upper, foot_m, low=.33):  # low: where the upper tube begins, metres from the axle
    foot = Vector((F, -.104, RF))
    way = (top - foot).normalized()
    b.turn(foot, way, [(low, .021), (low, .0275), (low + .015, .0290), (low + .03, .0275), (low + .045, .0275), (low + .06, .0265), (.63, .0265), (.64, .0240)], upper, 18, True)
    b.turn(foot, way, [(.09, .0205), (low + .01, .0205)], "steel", 16, True)
    b.turn(foot, way, [(low - .01, .0215), (low - .005, .0262), (low + .007, .0262), (low + .01, .0215)], "black", 18, True)
    b.turn(foot, way, [(.0, .020), (.035, .024), (.05, .0285), (.125, .0285), (.13, .0215)], foot_m, 18, True)
    b.turn(foot, (0, -1, 0), [(-.03, .026), (.018, .026), (.021, .023), (.021, .017), (.010, .0155), (.010, .001)], foot_m, 22, True)
    b.turn(foot, (0, -1, 0), [(.0215, .0185), (.0235, .0175), (.0235, .0145), (.012, .0135)], "alloy", 20, True)


def mirror(b, root_, m):
    """A slim pod beside the screen, its glass towards the rider."""
    c = root_ + Vector((-.004, -.092, .006))
    rings = []
    for x, k in ((.050, .05), (.044, .45), (.028, .80), (.006, 1.0), (-.004, 1.0)):
        rings.append([c + Vector((x - .016 * max(0, -yy) * (x > 0), yy * .046 * k, zz * .020 * k)) for yy, zz in ((-1, -.25), (-.85, .7), (-.3, 1), (.4, 1), (.95, .8), (1, -.3), (.8, -.9), (0, -1), (-.8, -.85))])
    b.both([r + r[:1] for r in rings], m)
    b.both([[c + Vector((-.0035, y * .043, z * .018)) for y in (-1, 1)] for z in (-1, 1)], "mirror")
    b.pipe([root_ + Vector((.004, .012, -.010)), root_ + Vector((.020, -.026, .002)), c + Vector((.020, .034, 0))], [.007, .0055, .008], m, 8, 4, True, flat=.6)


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
    one_arm(f)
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
    radiator(e, P(1535, 1010, .15), P(1660, 800, .17), .155, .165, 22)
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
    mudguard(b, "paint")
    b.sheet([Q((1768, 801, .100), (1850, 802, .096), (1912, 795, .088), (1965, 800, .080)), Q((1788, 850, .112), (1845, 832, .110), (1890, 838, .104), (1918, 838, .094)), Q((1792, 872, .114), (1822, 870, .116), (1842, 872, .118), (1870, 868, .102))], "paint", 4, 4, .005)
    b.sheet([Q((1782, 858, .113), (1812, 862, .117), (1840, 866, .119), (1866, 866, .104)), Q((1808, 925, .117), (1828, 928, .119), (1848, 928, .117), (1882, 925, .102)), Q((1846, 1023, .117), (1858, 1015, .118), (1876, 1005, .114), (1900, 985, .101))], "paint", 4, 4, .005)
    tr = b.tree()
    b.stud(tr, 1807, 882, .0085)
    b.stud(tr, 1843, 981, .0085)
    # fork legs, brakes
    fork(b, P(1625, 372, .104), "gold", "black")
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


# ---------------- Panigale ----------------
def panigale(M, root):
    def L(w, *px):
        return [P(x, y, w) for x, y in px]

    def Q(*pts):
        return [P(*p) for p in pts]
    wheel(M, root, True, "twin", arcs=())
    wheel(M, root, False, "twin", arcs=())
    up = (0, -.4, 1)
    fwd = (.6, -.6, .5)

    # ---- tank: brushed metal behind, red in front
    t = Part("FuelTank", M)
    ridge = Q((1103, 550, 0), (1122, 490, 0), (1165, 437, 0), (1230, 399, 0), (1310, 377, 0), (1400, 382, 0), (1520, 415, 0))
    t.sheet([ridge, [q + Vector((0, -.022, -.0008)) for q in ridge],
             Q((1104, 553, .045), (1124, 494, .062), (1168, 442, .078), (1233, 406, .090), (1312, 385, .092), (1400, 392, .088), (1515, 425, .07)),
             Q((1104, 562, .075), (1128, 505, .098), (1180, 462, .122), (1245, 434, .138), (1318, 412, .146), (1400, 418, .140), (1505, 445, .112)),
             Q((1106, 575, .088), (1138, 535, .112), (1190, 500, .133), (1250, 478, .127), (1325, 455, .156), (1400, 450, .152), (1490, 470, .13)),
             Q((1125, 600, .098), (1152, 590, .112), (1185, 560, .130), (1245, 520, .150), (1325, 505, .156), (1400, 505, .158), (1480, 510, .14))], "tank", 5, 5, 0, out=up, relax=3)
    tr = t.tree()
    t.word(tr, "JUNOON", 1290, 413, 19, .12, "black", .0012)
    t.sheet([Q((1348, 373, 0), (1400, 378, 0), (1460, 394, 0), (1525, 411, 0)), Q((1347, 381, .093), (1400, 388, .091), (1460, 401, .083), (1520, 419, .071)), Q((1346, 399, .137), (1400, 409, .140), (1460, 424, .128), (1512, 439, .110)), Q((1346, 419, .152), (1400, 437, .156), (1458, 455, .145), (1500, 469, .127))], "paint", 5, 5, .004, out=up)
    side = Skin((1238, 501, .160), (1322, 447, .168), (1347, 421, .158), (1400, 439, .160), (1458, 457, .149), (1500, 470, .13), (1490, 500, .14), (1440, 521, .172), (1340, 521, .180), (1250, 516, .172), (1360, 480, .150), (1290, 497, .160))
    t.panel(side, [(1238, 501), (1322, 447), (1347, 422), (1400, 440), (1458, 458), (1500, 471), (1490, 500), (1440, 521), (1340, 521), (1250, 516)], "paint", lift=.002)
    low = Skin((1150, 602, .118), (1192, 532, .145), (1238, 503, .165), (1332, 558, .175), (1338, 570, .165), (1265, 606, .150), (1182, 620, .125), (1240, 560, .164))
    t.panel(low, [(1150, 602), (1166, 570), (1192, 532), (1238, 503), (1254, 528), (1332, 558), (1338, 570), (1265, 606), (1230, 618), (1182, 620), (1160, 612)], "paint", lift=.002)
    t.panel(Skin((1025, 635, .118), (1103, 582, .102), (1148, 602, .118), (1060, 630, .124)), [(1022, 638), (1060, 607), (1103, 582), (1126, 598), (1149, 602), (1122, 615), (1062, 631), (1032, 644)], "tank")
    tr = t.tree()
    for q in ((1368, 412), (1348, 437), (1463, 443)):
        t.stud(tr, *q, .0065)
    t.turn(P(1430, 385, 0) + Vector((0, 0, -.002)), (-.12, 0, 1), [(0, .040), (.010, .040), (.013, .036), (.013, .026), (.010, .024), (.010, .001)], "metal", 32)
    t.done(root, 30)

    # ---- frame
    f = Part("Frame", M)
    one_arm(f)
    beam = Skin((1325, 571, .165), (1415, 630, .205), (1240, 680, .172), (1200, 712, .160), (1185, 668, .158), (1250, 620, .160), (1350, 636, .190), (1300, 630, .178))
    f.panel(beam, [(1290, 588), (1326, 570), (1352, 573), (1390, 592), (1420, 634), (1350, 640), (1290, 658), (1240, 682), (1215, 698), (1196, 714), (1178, 702), (1174, 682), (1186, 666), (1210, 648), (1250, 618)], "matte", thick=.03)
    f.turn(P(1190, 692, .160), (0, -1, 0), [(-.02, .020), (.010, .020), (.013, .017), (.013, .013), (.008, .012), (.008, .001)], "matte", 22, True)
    f.turn(P(1190, 692, .160), (0, -1, 0), [(.0085, .012), (.012, .011), (.012, .006), (.009, .005), (.009, .001)], "alloy", 16, True)
    sub = Skin((878, 610, .110), (960, 630, .125), (1020, 645, .128), (1060, 632, .130), (1150, 605, .135), (1195, 650, .145), (1180, 672, .142), (1085, 690, .120), (1105, 770, .105), (990, 700, .100), (900, 645, .095))
    f.panel(sub, [(876, 609), (960, 631), (1022, 647), (1062, 634), (1150, 605), (1178, 625), (1197, 650), (1190, 667), (1160, 668), (1132, 656), (1110, 664), (1086, 688), (1075, 706), (1080, 732), (1108, 772), (1100, 774), (1050, 732), (990, 701), (900, 646)], "matte", thick=.012)
    for x, y in ((1053, 643), (1086, 633), (1119, 624)):
        f.panel(sub, [(x, y), (x + 17, y - 5), (x + 19, y), (x + 2, y + 6)], "black", thick=0, lift=.0012, r=1)
    f.bolt(P(1152, 652, .145), (0, -1, 0), .010)
    f.pipe([P(1553, 440, .0), P(1590, 610, .0)], .034, "metal", 14, 1)
    f.panel(flat(.055), [(1500, 500), (1720, 440), (1735, 545), (1700, 600), (1510, 590)], "black", thick=0, step=60)
    f.slab(L(.075, (1655, 480), (1690, 465), (1722, 500), (1720, 535), (1680, 545), (1650, 520)), .02, "bronze", .004)
    # shock: gold reservoir, body, brake pot and hoses
    f.pipe([P(975, 742, .118), P(1062, 760, .118)], .0195, "gold", 16, 1, caps=True)
    for k in range(3):
        f.turn(P(1025 + k * 9, 752 + k * 2, .118), P(1062, 760, .118) - P(975, 742, .118), [(-.002, .0195), (0, .0225), (.002, .0195)], "gold", 16)
    f.slab(L(.110, (1110, 700), (1165, 655), (1182, 672), (1140, 735), (1115, 760), (1098, 735)), .05, "black", .005)
    f.slab(L(.128, (1158, 725), (1185, 700), (1200, 712), (1180, 755), (1160, 775), (1140, 765)), .05, "cast", .004)
    for q in ((1165, 730, .130), (1157, 752, .130)):
        f.bolt(P(*q), (0, -1, 0), .010)
    f.turn(P(1150, 803, .150), (0, 0, 1), [(-.002, .001), (-.002, .018), (.028, .019), (.028, .001)], "bronze", 14, two=False)
    f.turn(P(1150, 803, .150), (0, 0, 1), [(.028, .001), (.028, .021), (.040, .021), (.042, .018), (.042, .001)], "black", 14, two=False)
    f.pipe([P(1135, 775, .152), P(1095, 780, .155), P(1070, 805, .158), P(1052, 832, .160), P(1012, 838, .162)], .0042, "black", 6, 4)
    f.pipe([P(1148, 806, .150), P(1140, 828, .150), P(1090, 832, .155), P(1055, 826, .158)], .0038, "black", 6, 4)
    a, d = P(990, 898, .160), P(1055, 830, .160)
    f.pipe([a, d], .0125, "cast", 12, 1, caps=True)
    f.pipe([a.lerp(d, .3), a.lerp(d, .62)], .0165, "cast", 12, 1, caps=True)
    # rearsets: heel guard, bracket, pegs
    f.panel(flat(.182), [(868, 834), (884, 832), (935, 874), (988, 902), (985, 912), (962, 916), (948, 930), (934, 960), (918, 955), (914, 925), (880, 882), (864, 852)], "face", [[(874, 850), (882, 846), (912, 890), (888, 888)]], .007, r=5)
    f.panel(flat(.178), [(955, 928), (1005, 905), (1045, 892), (1076, 897), (1090, 922), (1086, 950), (1078, 980), (1060, 986), (975, 966), (955, 955)], "face", [[(985, 938), (1040, 912), (1046, 935), (1052, 960), (995, 952)]], .012, r=6)
    f.panel(flat(.172), [(960, 972), (978, 966), (1012, 995), (1050, 1022), (1042, 1032), (1005, 1012), (965, 990)], "cast", (), .008, r=4)
    f.turn(P(1066, 920, .178), (0, -1, 0), [(-.01, .018), (.004, .018), (.004, .013), (-.004, .012), (-.004, .001)], "metal", 20, True)
    for a, d, r in ((P(955, 950, .180), P(893, 955, .250), .0100), (P(1000, 1008, .172), P(1036, 1010, .206), .0068)):
        f.pipe([a, d], r, "alloy", 10, 1, True, True)
        for k in range(6):
            f.turn(a.lerp(d, .3 + k * .12), d - a, [(-.002, r), (0, r + .0024), (.002, r)], "alloy", 10, True)
    for q in ((955, 950, .183), (965, 948, .182), (1065, 968, .179), (1062, 895, .179)):
        f.bolt(P(*q), (0, -1, 0), .008)
    f.done(root, 38)

    # ---- engine
    e = Part("Engine", M)
    core = ((-.20, .30), (-.22, .52), (-.12, .74), (.16, .78), (.30, .62), (.24, .32), (.06, .235), (-.12, .25))
    e.net([[Vector((x, y, z)) for x, z in core] for y in (-.112, .112)], "black", closed=True)
    for y in (-.112, .112):
        e.face([e.bm.verts.new((x, y, z)) for x, z in core], "black")
    e.panel(Skin((1215, 935, .165), (1345, 1000, .172), (1385, 1130, .165), (1290, 1190, .150), (1150, 1045, .165), (1265, 1100, .172)), [(1160, 1015), (1215, 960), (1228, 925), (1255, 925), (1300, 945), (1348, 990), (1352, 1045), (1392, 1125), (1392, 1160), (1330, 1160), (1318, 1190), (1290, 1194), (1270, 1184), (1262, 1150), (1205, 1062), (1165, 1050)], "bronze", thick=.05, bevel=.004)
    e.pipe([P(1165, 1047, .170), P(1250, 1050, .176), P(1355, 1046, .176)], .0055, "bronze", 8, 3, True)
    for x in (1218, 1250, 1300, 1322):
        e.slab(L(.178, (x - 7, 1032), (x + 7, 1032), (x + 6, 1066), (x - 6, 1066)), .03, "bronze", .003)
    e.panel(flat(.178), [(1348, 1050), (1356, 1053), (1262, 1152), (1254, 1146)], "black", thick=.004, r=2)
    e.panel(flat(.170), [(1322, 1105), (1390, 1120), (1388, 1160), (1318, 1150)], "bronze", thick=.03, bevel=.003)
    e.turn(P(1262, 985, .172), (0, -1, 0), [(-.01, .021), (.006, .020), (.006, .001)], "bronze", 20, True)
    e.turn(P(1265, 980, .178), (0, -1, 0), [(-.003, .014), (.003, .013), (.003, .007), (.001, .006), (.001, .001)], "gold", 18, True)
    # dry clutch: open basket, half of it under a carbon cover
    c = P(1147, 945, .192)
    e.turn(c, (0, -1, 0), [(-.06, .098), (.002, .098), (.006, .094), (.006, .084), (-.004, .083)], "alloy", 44, True)
    e.turn(c, (0, -1, 0), [(-.004, .083), (-.004, .068), (.002, .066), (.002, .052), (-.006, .050), (-.006, .001)], "black", 36, True)
    e.turn(c, (0, -1, 0), [(-.004, .034), (.004, .034), (.004, .029), (-.004, .029)], "red", 28, True)
    e.turn(c, (0, -1, 0), [(-.004, .016), (.009, .015), (.011, .012), (.011, .001)], "metal", 20, True)
    for k in range(6):
        a = k * PI / 3 + .3
        e.bolt(c + Vector((.042 * math.cos(a), -.0045, .042 * math.sin(a))), (0, -1, 0), .0075, m="red")
    for k in range(18):
        a = k * PI / 9
        q, d = Vector((math.cos(a), 0, math.sin(a))), Vector((-math.sin(a), 0, math.cos(a))) * .0055
        e.slab([c + q * .0665 - d + Vector((0, -.0055, 0)), c + q * .080 - d + Vector((0, -.0055, 0)), c + q * .080 + d + Vector((0, -.0055, 0)), c + q * .0665 + d + Vector((0, -.0055, 0))], .006, "metal", .0006)
    for k in range(5):
        a = k * 2 * PI / 5 + .5
        e.bolt(c + Vector((.103 * math.cos(a), .012, .103 * math.sin(a))), (0, -1, 0), .009)
    cover = lambda x, y: P(x, y, .206 + .012 * (1 - min(1, math.hypot((x - 1147) / 78, (y - 945) / 86)) ** 2))
    rim = [(1147 + 78 * math.cos(a), 945 - 88 * math.sin(a)) for a in np.linspace(math.radians(18), math.radians(252), 26)]
    e.panel(cover, rim + [(1150, 955)], "carbon", [[(1118 + dx, 893 + dy) for dx, dy in ((-14, 10), (12, -5), (18, -2), (18, 5), (-8, 17))], [(1178 + dx, 890 + dy) for dx, dy in ((-20, -8), (-12, -10), (16, 10), (14, 18), (-16, 1))], [(1090 + dx, 935 + dy) for dx, dy in ((-4, -14), (4, -14), (4, 14), (-4, 14))]], .006, r=4)
    # carbon box between shock and engine
    box = Skin((940, 800, .100), (965, 770, .110), (1040, 757, .120), (1140, 795, .120), (1125, 830, .120), (1000, 900, .100), (945, 865, .095), (935, 825, .096), (1030, 810, .165), (980, 830, .150), (1000, 780, .140))
    e.panel(box, [(936, 822), (944, 792), (962, 768), (995, 757), (1042, 757), (1100, 776), (1145, 798), (1142, 818), (1118, 830), (1060, 838), (1020, 870), (1000, 905), (980, 905), (948, 870)], "carbon", thick=.01, r=10)
    e.stud(e.tree(), 1034, 772, .008)
    for x, y, w, r_ in ((1230, 918, .170, .009), (1212, 1000, .172, .009), (1175, 1020, .172, .009), (1345, 985, .172, .008), (1300, 1160, .165, .008), (1385, 1140, .172, .008)):
        e.bolt(P(x, y, w), (0, -1, 0), r_)
    # radiators, the metal plate and the carbon blade beside them
    radiator(e, P(1572, 965, .150), P(1662, 800, .165), .150, .160, 20, "cast")
    radiator(e, P(1540, 1155, .100), P(1562, 1008, .150), .110, .150, 18, "cast")
    e.panel(Skin((1445, 1000, .150), (1480, 1000, .165), (1505, 1155, .140), (1470, 1150, .13), (1480, 1200, .11)), [(1445, 992), (1475, 1000), (1482, 1060), (1502, 1155), (1512, 1206), (1476, 1204), (1468, 1150), (1450, 1080)], "cast", thick=.03)
    e.panel(Skin((1505, 868, .205), (1560, 875, .195), (1540, 985, .178), (1535, 1010, .172), (1552, 1170, .130), (1575, 1200, .115), (1500, 1150, .148), (1470, 1000, .176), (1492, 920, .196), (1515, 1205, .118)),
            [(1500, 860), (1560, 868), (1550, 895), (1540, 980), (1534, 1015), (1542, 1110), (1552, 1168), (1570, 1190), (1588, 1168), (1592, 1178), (1572, 1212), (1555, 1217), (1520, 1206), (1500, 1150), (1482, 1060), (1465, 996), (1486, 992), (1492, 920)], "carbon", thick=.007)
    e.done(root, 36)

    # ---- exhaust
    x = Part("Exhaust", M)
    x.pipe([P(1410, 960, .125), P(1411, 1020, .128), P(1414, 1070, .128), P(1432, 1115, .118), P(1440, 1150, .100)], .0255, "titan", 14, 5, uv=(.0, .40))
    x.pipe([P(1482, 1090, .070), P(1475, 1140, .085), P(1430, 1165, .105), P(1395, 1146, .120), P(1370, 1140, .110)], .0255, "titan", 14, 5, uv=(.56, .30))
    for (px, py, w), d in (((1411, 1000, .127), (0, 0, 1)), ((1411, 1022, .128), (0, 0, 1)), ((1398, 1150, .118), (1, 0, -.6))):
        x.turn(P(px, py, w), d, [(-.004, .0255), (-.003, .0282), (.003, .0282), (.004, .0255)], "brushed", 16)
    x.pipe([P(1290, 1120, .060), P(1252, 1165, .085), P(1212, 1170, .112), P(1175, 1118, .140), P(1135, 1082, .152), P(1060, 1035, .160), P(1000, 1005, .150), P(950, 1000, .140)], .0265, "titan", 16, 5, uv=(.33, .72))
    x.pipe([P(1230, 1185, .030), P(1190, 1172, .070), P(1145, 1130, .108), P(1100, 1092, .128), P(1050, 1050, .142), P(1005, 1040, .152), P(960, 1045, .172)], [.0255, .0255, .0255, .027, .027, .031, .036], "titan", 16, 5, uv=(.62, .19))
    for (px, py, w), (qx, qy, qw) in (((1152, 1097, .148), (1135, 1082, .152)), ((1112, 1068, .155), (1095, 1057, .156)), ((1145, 1130, .108), (1128, 1115, .115))):
        a, d = P(px, py, w), P(qx, qy, qw)
        x.turn(a, d - a, [(-.004, .0262), (-.003, .0292), (.003, .0292), (.004, .0262)], "brushed", 16)
    a, d = P(972, 1052, .172), P(818, 978, .205)
    ax = (d - a).normalized()
    u = ax.cross(Vector((0, 1, 0))).normalized()
    v = ax.cross(u)
    ln = (d - a).length
    ring = lambda at, h, w, cut=0: [a + ax * (at + cut * math.cos(2 * PI * k / 28)) + u * h * math.copysign(abs(math.cos(2 * PI * k / 28)) ** .75, math.cos(2 * PI * k / 28)) + v * w * math.copysign(abs(math.sin(2 * PI * k / 28)) ** .75, math.sin(2 * PI * k / 28)) for k in range(28)]
    s = -1 if u.z > 0 else 1
    x.net([ring(-.004, .034, .034), ring(.02, .042, .036), ring(.06, .050, .040), ring(ln * .70, .056, .043), ring(ln * .72, .056, .043)], "brushed", closed=True)
    x.net([ring(ln * .72, .0585, .0455), ring(ln, .0585, .0455, s * .010), ring(ln + .004, .055, .042, s * .010), ring(ln * .86, .046, .034)], "brushed", closed=True)
    x.face(x.net([ring(ln * .86, .046, .034), ring(ln * .7, .03, .025)], "black", closed=True)[-1], "black")
    tr = x.tree()
    for q in ((854, 962), (838, 985), (826, 1016)):
        x.stud(tr, *q, .006, False)
    shield = Skin((880, 950, .235), (940, 965, .236), (985, 1030, .218), (945, 1070, .215), (890, 1000, .240), (930, 1020, .238))
    x.panel(shield, [(873, 953), (886, 947), (912, 953), (940, 972), (965, 1002), (988, 1034), (968, 1040), (958, 1062), (944, 1070), (926, 1060), (916, 1026), (892, 1000), (876, 975)], "matte", thick=.012, r=9, two=False)
    x.panel(Skin((985, 1085, .150), (1050, 1130, .130), (1190, 1175, .090), (1250, 1180, .07), (1080, 1178, .10), (1010, 1110, .135)), [(975, 1078), (1000, 1078), (1050, 1112), (1105, 1158), (1190, 1172), (1255, 1163), (1258, 1180), (1205, 1192), (1085, 1180), (1050, 1160), (1015, 1118)], "matte", thick=.02, r=8)
    x.done(root, 36)

    # ---- seat and tail
    s = Part("Seat", M)
    s.sheet([Q((840, 512, 0), (880, 494, 0), (940, 516, 0), (1010, 546, 0), (1060, 550, 0), (1106, 546, 0)), Q((842, 516, .07), (882, 499, .085), (942, 523, .088), (1012, 551, .080), (1062, 555, .072), (1107, 553, .062)), Q((842, 535, .100), (882, 540, .118), (945, 560, .122), (1015, 580, .116), (1062, 580, .102), (1106, 570, .088)),
             Q((858, 560, .108), (900, 581, .120), (960, 608, .124), (1020, 632, .118), (1060, 606, .110), (1104, 582, .098)), Q((862, 565, .09), (902, 587, .10), (962, 614, .10), (1020, 637, .09), (1062, 611, .085), (1104, 587, .08))], "seat", 5, 4, 0, out=up)
    s.panel(Skin((830, 402, .050), (880, 408, .055), (915, 445, .060), (918, 490, .062), (870, 460, .064), (870, 430, .070)), [(829, 402), (862, 404), (884, 410), (902, 428), (918, 447), (920, 490), (904, 492), (888, 484), (868, 458), (850, 438)], "seat", thick=.02, r=8, bevel=.005)
    s.sheet([Q((830, 401, 0), (884, 409, 0), (917, 446, 0), (920, 490, 0)), Q((830, 402, .052), (884, 410, .056), (917, 447, .061), (920, 490, .063))], "seat", 4, 2, 0, out=up)
    s.panel(Skin((810, 440, .080), (870, 470, .070), (850, 500, .085), (840, 540, .098), (815, 470, .092)), [(806, 420), (850, 440), (872, 465), (905, 492), (880, 520), (850, 530), (838, 530), (815, 500)], "black", thick=0)
    s.panel(Skin((855, 565, .108), (960, 612, .122), (1030, 642, .120), (960, 638, .118), (870, 600, .104)), [(850, 556), (880, 573), (960, 612), (1018, 636), (1036, 643), (1012, 650), (960, 638), (882, 612), (862, 590)], "carbon", thick=.006)
    # hugger over the back tyre
    s.sheet([Q((776, 693, .062), (830, 702, .080), (890, 730, .095), (950, 778, .100)), Q((800, 716, .085), (836, 738, .102), (892, 762, .112), (942, 800, .112)), Q((812, 736, .088), (846, 755, .104), (890, 785, .112), (930, 830, .108))], "carbon", 5, 4, .004)
    s.sheet([[P(x0, y0, w) for x0, y0 in ((776, 693), (830, 700), (890, 727), (952, 776))] for w in (0, .03, .062)], "carbon", 5, 2, 0, out=(0, 0, 1))
    s.done(root, 30)

    c = Part("Tail", M)
    c.sheet([Q((700, 393, 0), (760, 389, 0), (812, 390, 0), (850, 402, 0)), Q((701, 394, .045), (760, 391, .062), (812, 392, .066), (848, 404, .058)), Q((712, 408, .068), (758, 406, .092), (800, 411, .098), (836, 425, .092))], "carbon", 5, 4, .004, out=up)
    tail = Skin((712, 408, .068), (708, 436, .070), (757, 406, .093), (740, 430, .096), (735, 450, .094), (815, 420, .102), (836, 432, .100), (811, 470, .118), (835, 530, .124), (877, 586, .120), (800, 535, .106), (775, 495, .100), (850, 580, .112), (725, 470, .070), (790, 470, .112))
    c.panel(tail, [(757, 406), (790, 411), (818, 420), (836, 432), (831, 445), (815, 454), (810, 470), (819, 505), (836, 532), (852, 556), (866, 576), (878, 587), (870, 591), (850, 581), (800, 537), (775, 500), (735, 450), (740, 429)], "paint", thick=.005, r=9)
    c.panel(tail, [(711, 407), (757, 406), (740, 430), (735, 450), (708, 436)], "carbon", thick=.005, r=4)
    under = Skin((708, 436, .066), (735, 450, .088), (800, 537, .100), (850, 582, .106), (880, 610, .10), (780, 540, .070), (730, 480, .060))
    c.panel(under, [(708, 436), (735, 451), (775, 501), (800, 538), (850, 582), (872, 592), (884, 612), (840, 592), (790, 548), (745, 497)], "carbon", thick=.004, r=3)
    c.panel(under, [(722, 456), (738, 462), (772, 503), (786, 524), (764, 508), (728, 474)], "tail", thick=0, lift=.001, r=3)
    c.sheet([Q((700, 393, 0), (701, 394, .04), (712, 408, .068)), Q((694, 415, 0), (697, 416, .04), (709, 436, .066))], "carbon", 3, 3, .004, out=(-1, 0, 0))
    c.sheet([Q((698, 398, 0), (700, 399, .036), (708, 410, .058)), Q((696, 406, 0), (698, 407, .036), (707, 420, .058))], "tail", 3, 2, .002, out=(-1, 0, 0))
    c.sheet([Q((694, 415, 0), (697, 416, .04), (709, 436, .066)), Q((735, 485, 0), (738, 486, .04), (745, 497, .062)), Q((790, 545, 0), (790, 546, .04), (792, 549, .072)), Q((880, 612, 0), (880, 612, .05), (884, 612, .10)), Q((985, 700, 0), (985, 700, .05), (990, 700, .098))], "matte", 3, 3, .003, out=(-1, 0, -1))
    c.done(root, 30)

    # ---- fairing: one red skin with two open louvres, its arm runs back beside the tank
    b = Part("Fairings", M)
    body = Skin((1250, 516, .176), (1330, 522, .186), (1455, 522, .178), (1333, 533, .190), (1372, 562, .206), (1432, 616, .238), (1450, 620, .243), (1560, 602, .250), (1640, 584, .236), (1700, 561, .220), (1720, 546, .213), (1797, 578, .186), (1822, 618, .168), (1850, 665, .146), (1862, 682, .138),
                (1800, 640, .180), (1750, 650, .204), (1700, 740, .196), (1640, 772, .204), (1575, 806, .212), (1600, 700, .236), (1480, 700, .243), (1505, 868, .205), (1492, 920, .196), (1487, 992, .180), (1395, 970, .184), (1310, 945, .188), (1225, 922, .190), (1165, 857, .184), (1200, 840, .186), (1170, 755, .182), (1190, 715, .174), (1240, 680, .180), (1350, 637, .205), (1350, 760, .226), (1300, 860, .214), (1430, 850, .218), (1290, 545, .184))
    one = [(1345, 684), (1384, 681), (1421, 694), (1420, 708), (1378, 752), (1352, 785), (1349, 871), (1262, 846), (1230, 832), (1225, 762), (1236, 738), (1300, 703)]
    two = [(1465, 715), (1499, 729), (1501, 744), (1456, 783), (1432, 806), (1433, 896), (1422, 900), (1366, 874), (1362, 795), (1390, 762)]
    b.panel(body, [(1250, 516), (1330, 522), (1450, 520), (1460, 530), (1400, 531), (1335, 531), (1372, 561), (1410, 596), (1432, 616), (1450, 619), (1560, 601), (1640, 584), (1700, 561), (1719, 546), (1797, 578), (1822, 618), (1850, 665), (1862, 682), (1800, 700), (1700, 740), (1640, 772), (1575, 806), (1505, 868), (1492, 920), (1487, 992), (1395, 970), (1310, 945), (1225, 922), (1212, 896), (1172, 858), (1202, 838), (1195, 808), (1170, 755), (1173, 738), (1192, 714), (1240, 680), (1300, 655), (1350, 638), (1425, 634), (1402, 608), (1372, 580), (1330, 560), (1256, 531)], "paint", [one, two], .006, r=6, bevel=.0022)
    grow = lambda q, k: [(x + (x - sum(a for a, _ in q) / len(q)) * k, y + (y - sum(a for _, a in q) / len(q)) * k) for x, y in q]
    b.panel(Skin((1225, 760, .180), (1235, 740, .182), (1300, 700, .206), (1262, 850, .190), (1345, 682, .206), (1421, 694, .176), (1378, 752, .168), (1350, 790, .160), (1350, 872, .160), (1230, 832, .180), (1290, 780, .204)), grow(one, .05), "paint", thick=0, lift=-.006)
    b.panel(Skin((1362, 795, .212), (1366, 874, .200), (1390, 762, .218), (1465, 715, .222), (1501, 735, .178), (1456, 783, .168), (1432, 806, .160), (1433, 896, .162), (1400, 830, .200)), grow(two, .05), "paint", thick=0, lift=-.006)
    for q, w in (([(1385, 690), (1421, 694), (1420, 708), (1378, 752), (1352, 785), (1338, 780), (1362, 745)], .176), ([(1478, 722), (1499, 729), (1501, 744), (1456, 783), (1432, 806), (1440, 780), (1466, 752)], .176)):
        b.panel(flat(w), q, "black", thick=0, r=4)
    for q in ((1230, 912), (1348, 945), (1473, 977)):
        b.stud(b.tree(), *q, .0075)
    b.panel(body, [(1347, 640), (1422, 643), (1480, 660), (1622, 704), (1592, 722), (1476, 688), (1456, 673), (1402, 656)], "white", thick=0, lift=.0008, r=2)
    b.word(b.tree(), "JUNOON", 1532, 693, 21, .28, "black", .0012)
    # carbon between the arm and the tank, with its slot
    inner = Skin((1333, 533, .182), (1450, 531, .165), (1530, 556, .158), (1660, 551, .165), (1716, 537, .200), (1450, 618, .236), (1560, 600, .243), (1640, 583, .230), (1410, 594, .218), (1500, 580, .200))
    b.panel(inner, [(1331, 531), (1400, 532), (1450, 530), (1490, 545), (1530, 555), (1600, 558), (1660, 550), (1716, 535), (1718, 546), (1700, 562), (1640, 586), (1560, 602), (1450, 620), (1430, 616), (1408, 596), (1370, 562)], "carbon", thick=.004, r=4)
    b.panel(inner, [(1422, 561), (1478, 548), (1514, 563), (1498, 568), (1460, 567)], "black", thick=0, lift=.0012, r=3)
    # black keel of the nose
    b.panel(Skin((1575, 806, .203), (1650, 768, .195), (1740, 716, .180), (1862, 684, .132), (1985, 655, .035), (2008, 645, 0), (2009, 681, 0), (1990, 692, .025), (1890, 745, .070), (1760, 745, .130), (1680, 785, .165), (1600, 835, .185)), [(1570, 806), (1640, 770), (1740, 716), (1800, 698), (1862, 680), (1985, 652), (2008, 642), (2010, 681), (1985, 694), (1895, 728), (1850, 748), (1760, 748), (1680, 780), (1610, 832), (1585, 838)], "matte", thick=.004)
    # wings: two small ones at the nose, a long one below
    b.panel(flat(.325), [(1581, 599), (1591, 598), (1612, 612), (1660, 648), (1700, 671), (1727, 680), (1700, 691), (1640, 692), (1553, 656), (1578, 636), (1587, 618)], "carbon", thick=.005, r=4)
    b.sheet([Q((1598, 604, .322), (1655, 644, .322), (1725, 679, .312)), Q((1660, 628, .222), (1762, 648, .202), (1846, 662, .150))], "carbon", 6, 4, .006, out=(0, 0, 1))
    b.panel(flat(.338), [(1621, 653), (1650, 664), (1700, 684), (1746, 700), (1738, 740), (1702, 745), (1652, 729), (1622, 713), (1630, 682)], "carbon", [[(1648, 684), (1662, 688), (1716, 710), (1700, 716), (1666, 708)]], .005, r=5)
    b.sheet([Q((1624, 654, .336), (1680, 677, .336), (1744, 701, .325)), Q((1722, 668, .205), (1790, 682, .185), (1844, 684, .145))], "carbon", 6, 4, .006, out=(0, 0, 1))
    b.sheet([Q((1630, 700, .336), (1680, 730, .336), (1736, 738, .322)), Q((1722, 700, .200), (1780, 706, .175), (1800, 706, .165))], "carbon", 5, 3, .005, out=(0, 0, 1))
    b.sheet([Q((1402, 750, .236), (1470, 780, .232), (1560, 802, .218), (1615, 818, .200)), Q((1355, 757, .300), (1430, 788, .326), (1520, 815, .326), (1602, 830, .296)), Q((1357, 766, .300), (1428, 808, .326), (1510, 836, .322), (1594, 846, .293)), Q((1376, 784, .296), (1435, 828, .318), (1500, 861, .312), (1568, 877, .280)), Q((1420, 812, .250), (1450, 838, .262), (1505, 868, .255), (1562, 880, .240))], "carbon", 5, 3, .005)
    tr = b.tree()
    b.decal(tr, [(1428, 797), (1480, 816), (1540, 829), (1582, 833)], [(1427, 802), (1480, 821), (1540, 834), (1580, 838)], "alloy", .001, 18, 1)
    # mudguard with its long plates down the fork
    mudguard(b, "carbon", "carbon")
    leg = Skin((1775, 845, .100), (1860, 812, .098), (1935, 802, .082), (1912, 870, .100), (1903, 935, .102), (1880, 1030, .108), (1850, 1040, .114), (1825, 970, .118), (1800, 900, .116), (1850, 900, .119))
    b.panel(leg, [(1774, 846), (1800, 834), (1858, 812), (1900, 797), (1937, 801), (1916, 868), (1904, 935), (1902, 995), (1882, 1030), (1860, 1041), (1848, 1022), (1825, 970), (1800, 902), (1780, 862)], "carbon", [[(1850, 918), (1888, 902), (1892, 918), (1894, 978), (1882, 996), (1868, 986)]], .005, r=8)
    # fork, brakes
    fork(b, P(1570, 372, .104), "gold", "cast", .235)
    b.slab(L(.118, (1782, 1002), (1826, 990), (1850, 1050), (1846, 1100), (1812, 1108), (1800, 1060)), .030, "cast", .006)
    b.pipe([P(1712, 988, .100), P(1755, 1010, .106), P(1812, 1050, .108)], .0125, "cast", 10, 3, True, True)
    b.pipe([P(1690, 1094, .100), P(1745, 1096, .106), P(1815, 1090, .108)], .0125, "cast", 10, 3, True, True)
    b.slab(L(.124, (1704, 982), (1738, 990), (1746, 1016), (1735, 1034), (1746, 1056), (1738, 1078), (1718, 1100), (1688, 1101), (1680, 1078), (1692, 1040), (1696, 1008)), .050, "cast", .010)
    b.word(b.tree(), "JUNOON", 1713, 1044, 14, 0, "red", .001, math.radians(76))
    for q in ((1700, 985, .112), (1682, 1090, .112)):
        b.turn(P(*q), (0, -1, 0), [(-.02, .010), (.004, .010), (.006, .008), (.006, .001)], "alloy", 12, True)
    for x0 in (0, 26):
        b.pipe([P(1668 + x0, 800, .12), P(1672 + x0, 850, .115), P(1692 + x0, 920, .108), P(1712 + x0 * .3, 975, .104)], .0042, "black", 7, 4, True)
        b.pipe([P(1692 + x0 * .8, 915, .108), P(1704 + x0 * .7, 948, .106)], .0058, "alloy", 8, 1, True, True)
    mirror(b, P(1590, 306, .204), "carbon")
    b.done(root, 30)

    # ---- nose
    n = Part("Cowl", M)
    nose = Skin((1555, 292, .202), (1577, 285, .196), (1640, 318, .194), (1697, 346, .186), (1555, 315, .207), (1625, 370, .212), (1690, 425, .216), (1722, 485, .217), (1720, 545, .213), (1797, 575, .184), (1745, 420, .182), (1790, 455, .160), (1850, 480, .126), (1900, 500, .090), (1780, 520, .185), (1850, 540, .150),
                (1870, 562, .138), (1925, 590, .094), (1960, 602, .058), (1985, 645, .026), (1935, 484, 0), (1966, 524, 0), (1986, 562, 0), (1999, 602, 0), (2007, 645, 0), (1955, 560, .050), (1760, 395, .165), (1830, 440, .128), (1895, 468, .064))
    n.panel(nose, [(1555, 291), (1577, 285), (1640, 316), (1698, 347), (1721, 391), (1746, 421), (1790, 456), (1850, 481), (1900, 501), (1962, 530), (1966, 524), (1986, 562), (1999, 602), (2007, 645), (1988, 645), (1976, 616), (1960, 601), (1925, 589), (1870, 561), (1838, 552), (1815, 552), (1800, 561), (1797, 577), (1720, 545), (1727, 520), (1722, 485), (1705, 450), (1690, 425), (1664, 396), (1625, 370), (1575, 340), (1555, 316)], "paint", thick=.005, r=5, bevel=.0022)
    n.panel(nose, [(1698, 347), (1760, 395), (1830, 440), (1895, 468), (1935, 484), (1966, 524), (1962, 530), (1900, 501), (1850, 481), (1790, 456), (1746, 421), (1721, 391)], "carbon", thick=.004, r=2)
    n.panel(nose, [(1648, 378), (1664, 380), (1744, 436), (1800, 485), (1846, 536), (1840, 537), (1788, 496), (1718, 435)], "white", thick=0, lift=.0008, r=3)
    n.panel(nose, [(1799, 570), (1801, 559), (1816, 553), (1840, 554), (1870, 565), (1925, 591), (1960, 603), (1955, 610), (1926, 616), (1870, 591), (1840, 579)], "drl", thick=.003, lift=-.001, r=4)
    lamp = Skin((1797, 575, .172), (1840, 580, .144), (1925, 612, .078), (1970, 612, .040), (1985, 640, .024), (1870, 662, .124), (1850, 664, .134), (1815, 605, .162))
    n.panel(lamp, [(1794, 572), (1840, 578), (1925, 614), (1960, 606), (1976, 614), (1990, 644), (1870, 664), (1848, 666), (1820, 618)], "black", thick=0)
    q = lamp(1836, 606)
    n.turn(q, (.55, -.8, 0), [(-.02, .001), (.002, .020), (.006, .020), (.006, .017), (.003, .015), (.005, .009), (.006, .001)], "lens", 22, True)
    n.panel(Skin((1850, 664, .140), (1985, 640, .024), (1990, 652, .020), (1970, 666, .046), (1900, 682, .102), (1875, 685, .124), (1857, 676, .138)), [(1848, 664), (1870, 662), (1940, 650), (1984, 638), (1991, 650), (1972, 666), (1902, 683), (1876, 686), (1858, 678)], "carbon", thick=.012, lift=.003, r=4)
    n.sheet([Q((1550, 300, .180), (1615, 318, .172), (1705, 368, .150), (1795, 420, .110)), Q((1580, 410, .180), (1640, 440, .180), (1720, 470, .170), (1810, 490, .120))], "black", 4, 3, .003)
    tr = n.tree()
    for q in ((1569, 296), (1682, 354), (1907, 488)):
        n.stud(tr, *q, .0065)
    n.done(root, 30)

    v = Part("Windscreen", M)
    v.sheet([Q((1722, 194, 0), (1795, 283, 0), (1868, 383, 0), (1935, 484, 0)), Q((1700, 197, .045), (1772, 285, .043), (1846, 385, .036), (1922, 480, .024)), Q((1640, 222, .110), (1722, 295, .104), (1812, 390, .088), (1900, 471, .055)), Q((1577, 286, .194), (1680, 338, .186), (1775, 405, .154), (1870, 460, .092))], "acrylic", 6, 5, 0, out=(.5, -.3, 1))
    v.pipe(curve(Q((1722, 194, 0), (1700, 197, .045), (1640, 222, .110), (1577, 286, .194)), 6), .002, "black", 6, 1, True)
    v.done(root, 60)


# ---------------- S 1000 RR ----------------
def s1000rr(M, root):
    def L(w, *px):
        return [P(x, y, w) for x, y in px]

    def Q(*pts):
        return [P(*p) for p in pts]
    for front in (True, False):
        wheel(M, root, front, "seven", "carbon", ((.45, .55, "sky"), (1.15, .30, "red"), (3.35, .30, "red"), (3.75, .55, "sky")), -1)
    up = (0, -.4, 1)
    fwd = (.6, -.6, .5)

    # ---- tank: white on top, carbon flanks
    t = Part("FuelTank", M)
    ridge = Q((1117, 550, 0), (1130, 495, 0), (1165, 440, 0), (1225, 397, 0), (1310, 381, 0), (1410, 386, 0), (1535, 425, 0))
    t.sheet([ridge, [q + Vector((0, -.022, -.0008)) for q in ridge],
             Q((1117, 553, .045), (1132, 499, .062), (1168, 445, .078), (1228, 405, .090), (1312, 390, .094), (1408, 396, .090), (1528, 436, .07)),
             Q((1116, 562, .078), (1136, 512, .102), (1182, 465, .124), (1245, 435, .142), (1322, 420, .150), (1405, 422, .145), (1515, 455, .115)),
             Q((1119, 578, .090), (1148, 545, .116), (1200, 515, .140), (1258, 490, .158), (1330, 475, .166), (1405, 470, .158), (1500, 485, .13)),
             Q((1130, 595, .098), (1160, 583, .118), (1205, 562, .140), (1262, 545, .160), (1330, 535, .170), (1405, 530, .165), (1490, 520, .14))], "paint", 5, 5, 0, out=up, relax=4)
    at = laid(t.tree())
    lay = lambda q, m, lift=.0026: t.panel(at, q, m, thick=0, lift=lift, r=2, step=10)
    lay([(1181, 436), (1206, 416), (1256, 407), (1302, 407), (1312, 414), (1262, 420), (1216, 442), (1206, 440)], "navy")
    lay([(1216, 442), (1262, 420), (1312, 414), (1342, 424), (1292, 440), (1246, 451)], "red")
    lay([(1130, 520), (1144, 488), (1160, 467), (1176, 463), (1152, 526)], "sky")
    lay([(1152, 526), (1176, 463), (1192, 466), (1166, 532)], "navy")
    t.word(t.tree(), "JR", 1212, 507, 50, .10, "face", .0014)
    flank = Skin((1128, 597, .107), (1180, 577, .134), (1226, 547, .157), (1248, 510, .162), (1262, 485, .165), (1292, 456, .167), (1346, 427, .160), (1420, 432, .152), (1456, 452, .146), (1500, 490, .142), (1470, 520, .158), (1380, 590, .174), (1335, 620, .174), (1300, 612, .170), (1190, 600, .150), (1105, 622, .130), (1062, 640, .124), (1300, 530, .180), (1400, 480, .170))
    t.panel(flank, [(1128, 597), (1180, 578), (1226, 549), (1248, 512), (1262, 486), (1292, 457), (1346, 427), (1372, 424), (1420, 432), (1457, 452), (1480, 474), (1502, 490), (1470, 520), (1440, 546), (1380, 590), (1335, 621), (1300, 613), (1190, 601), (1105, 623), (1062, 642), (1048, 630), (1090, 613)], "carbon", lift=.003)
    t.pipe([P(1262, 487, .172), P(1300, 502, .186), P(1360, 508, .186), P(1440, 500, .170)], .003, "carbon", 6, 4, True)
    ridge = [q + Vector((0, 0, .006)) for q in Q((1296, 382, 0), (1370, 381, 0), (1450, 393, 0), (1538, 425, 0))]
    t.sheet([ridge, [q + Vector((0, -.022, -.0008)) for q in ridge], *[[q + Vector((0, 0, .006)) for q in w] for w in (Q((1296, 389, .070), (1370, 390, .078), (1450, 402, .076), (1532, 433, .062)), Q((1295, 401, .110), (1350, 418, .142), (1420, 422, .144), (1490, 450, .120)))]], "paint", 5, 4, .006, out=up)
    at = laid(t.tree())
    lay([(1318, 402), (1350, 398), (1400, 395), (1440, 402), (1475, 418), (1420, 410), (1365, 407), (1335, 410)], "navy")
    lay([(1350, 412), (1395, 410), (1440, 414), (1478, 426), (1500, 436), (1488, 446), (1450, 431), (1418, 420)], "red")
    t.bolt(P(1374, 428, .158), (0, -.7, .7), .010)
    side = Skin((1072, 682, .142), (1130, 625, .144), (1175, 602, .156), (1335, 622, .184), (1270, 670, .182), (1200, 665, .172), (1145, 708, .156), (1130, 702, .152), (1190, 635, .176))
    t.panel(side, [(1070, 681), (1100, 650), (1130, 626), (1175, 602), (1200, 601), (1336, 621), (1302, 655), (1272, 670), (1255, 673), (1200, 664), (1168, 680), (1146, 709), (1130, 703)], "paint", thick=.008, r=5, bevel=.002)
    t.panel(side, [(1076, 681), (1130, 649), (1168, 656), (1190, 662), (1162, 678), (1140, 702), (1130, 698)], "sky", thick=0, lift=.0008, r=2)
    t.panel(side, [(1168, 655), (1196, 643), (1254, 670), (1200, 660), (1190, 662)], "navy", thick=0, lift=.0008, r=2)
    t.panel(Skin((1150, 705, .150), (1205, 668, .160), (1255, 676, .165), (1165, 706, .155)), [(1148, 706), (1168, 680), (1204, 665), (1258, 674), (1215, 692), (1165, 708)], "carbon", thick=.004, r=2)
    t.turn(P(1440, 391, 0) + Vector((0, 0, -.002)), (-.2, 0, 1), [(0, .040), (.010, .040), (.013, .036), (.013, .026), (.010, .024), (.010, .001)], "metal", 32)
    t.done(root, 30)

    # ---- frame, swingarm, subframe
    f = Part("Frame", M)
    beam = Skin((1085, 700, .150), (1200, 760, .172), (1120, 850, .172), (1060, 900, .165), (1055, 1000, .160), (1140, 1000, .165), (1090, 1050, .155), (1100, 780, .162))
    f.panel(beam, [(1084, 698), (1125, 703), (1152, 724), (1205, 764), (1190, 784), (1142, 792), (1122, 850), (1121, 920), (1142, 962), (1148, 1012), (1132, 1042), (1090, 1052), (1060, 1032), (1053, 960), (1061, 900), (1084, 830), (1090, 760)], "matte", [[(1108, 790), (1118, 782), (1128, 788), (1124, 802), (1112, 806)]], .03, r=9, bevel=.004)
    f.panel(beam, [(1066, 904), (1112, 898), (1116, 960), (1090, 962), (1070, 948)], "alloy", thick=.006, lift=.006, r=6)
    f.turn(P(1088, 926, .172), (0, -1, 0), [(-.01, .021), (.006, .020), (.006, .013), (-.004, .012), (-.004, .001)], "alloy", 22, True)
    for q in ((1108, 711, .162), (1115, 1008, .166), (1055, 830, .160)):
        f.turn(P(*q), (0, -1, 0), [(-.01, .015), (.004, .015), (.006, .012), (.002, .010), (.002, .001)], "alloy", 18, True)
    upper = Skin((1265, 697, .176), (1345, 640, .180), (1440, 560, .172), (1580, 505, .110), (1300, 690, .180), (1480, 555, .172))
    f.panel(upper, [(1248, 682), (1282, 664), (1330, 624), (1400, 584), (1480, 548), (1585, 500), (1595, 520), (1560, 535), (1445, 572), (1350, 642), (1300, 692), (1264, 700)], "matte", thick=.02, r=4)
    arm = Skin((640, 972, .128), (745, 965, .130), (975, 1090, .130), (720, 1042, .128), (880, 1108, .130), (800, 965, .132), (830, 1060, .138))
    f.panel(arm, [(637, 971), (715, 972), (745, 964), (800, 966), (860, 985), (930, 1020), (985, 1080), (975, 1098), (942, 1109), (880, 1109), (820, 1090), (750, 1060), (722, 1042), (640, 1038), (644, 1026), (655, 1024), (655, 988), (640, 984)], "cast", [[(764, 1022), (795, 1005), (872, 1012), (918, 1042), (905, 1076), (882, 1076), (800, 1050)]], .032, r=8, bevel=.003)
    f.panel(arm, [(716, 988), (764, 990), (745, 1026), (728, 1026)], "face", thick=0, lift=.0012, r=3)
    f.slab(L(.127, (656, 984), (704, 986), (706, 1028), (656, 1026)), .03, "black", .002)
    f.turn(P(677, 1006, .130), (0, -1, 0), [(-.01, .019), (.006, .018), (.006, .012), (-.01, .011), (-.01, .001)], "metal", 22, True)
    f.bolt(P(712, 1026, .131), (0, -1, 0), .009)
    chain(f)
    f.slab(L(.104, (660, 1068), (692, 1064), (736, 1060), (741, 1082), (726, 1110), (700, 1116), (670, 1112), (664, 1090)), .055, "brake", .007, two=False)
    for q in ((676, 1100, .105), (720, 1072, .105), (722, 1104, .105), (688, 1086, .105)):
        f.bolt(P(*q), (0, -1, 0), .009, two=False)
    f.pipe([P(702, 1080, .110), P(740, 1096, .112), P(772, 1078, .114), P(782, 1060, .116)], .004, "steel", 7, 4)
    for way, r in ((((902, 609), (960, 634), (1040, 668), (1112, 700)), .0095), (((902, 662), (960, 690), (1005, 725), (1064, 806)), .0105), (((995, 716), (1045, 698), (1085, 694)), .0085), (((955, 636), (962, 690)), .0085)):
        f.pipe([P(x, y, .118 + .00016 * (x - 900)) for x, y in way], r, "metal", 9, 3, True)
    f.turn(P(996, 716, .132), (0, -1, 0), [(0, .009), (.008, .008), (.008, .001)], "alloy", 12, True)
    f.panel(Skin((915, 640, .100), (1055, 690, .115), (990, 735, .105), (870, 665, .090)), [(866, 660), (905, 650), (955, 640), (1060, 690), (1040, 708), (1000, 735), (960, 734), (910, 724), (888, 690)], "matte", thick=.01, r=8)
    # shock: gold ring, reservoirs, red spring
    c = P(980, 760, .120)
    f.turn(c, (0, -1, 0), [(-.05, .017), (-.004, .017), (-.004, .021), (.004, .021), (.004, .017)], "gold", 24)
    f.turn(c, (0, -1, 0), [(.003, .017), (.004, .007), (.006, .006), (.006, .001)], "alloy", 20)
    f.pipe([P(1032, 770, .115), P(1030, 845, .110)], .0165, "alloy", 14, 1, caps=True)
    f.turn(P(1060, 790, .125), (0, 0, 1), [(0, .001), (0, .018), (.030, .019), (.032, .022), (.058, .022), (.060, .001)], "black", 18, two=False)
    f.pipe([P(1035, 840, .090), P(1030, 900, .085)], .030, "red", 14, 1, caps=True)
    f.pipe([P(1096, 720, .140), P(1100, 750, .145), P(1088, 805, .150)], .0050, "black", 7, 4)
    # rearset in blue and silver, carbon heel guard
    heel = Skin((905, 825, .160), (950, 828, .165), (1010, 880, .172), (975, 915, .176), (915, 870, .168))
    f.panel(heel, [(903, 824), (950, 827), (985, 850), (1012, 882), (1006, 902), (978, 916), (946, 906), (914, 872)], "carbon", thick=.005, r=5)
    f.stud(f.tree(), 972, 908, .0065)
    f.panel(flat(.172), [(980, 930), (1050, 888), (1056, 900), (1000, 942), (1010, 968), (1030, 992), (1020, 1000), (990, 975), (975, 950)], "face", thick=.012, r=4)
    f.panel(flat(.174), [(992, 955), (1002, 950), (1036, 1012), (1052, 1048), (1042, 1058), (1018, 1030)], "brake", thick=.009, r=4)
    f.turn(P(975, 945, .176), (0, -1, 0), [(-.012, .022), (.006, .021), (.009, .017), (.009, .011)], "brake", 22, True)
    f.turn(P(975, 945, .176), (0, -1, 0), [(.009, .011), (.012, .010), (.012, .005), (.008, .004), (.008, .001)], "alloy", 16, True)
    for a, d, r in ((P(958, 950, .180), P(897, 956, .250), .0105), (P(1022, 1022, .176), P(1046, 1026, .204), .0070), (P(1030, 985, .172), P(1052, 990, .200), .0060)):
        f.pipe([a, d], r, "alloy", 10, 1, True, True)
        for k in range(6):
            f.turn(a.lerp(d, .3 + k * .12), d - a, [(-.002, r), (0, r + .0024), (.002, r)], "alloy", 10, True)
    f.pipe([P(1553, 440, .0), P(1590, 610, .0)], .034, "metal", 14, 1)
    f.panel(flat(.055), [(1500, 500), (1690, 440), (1700, 545), (1690, 600), (1510, 590)], "black", thick=0, step=60)
    f.done(root, 38)

    # ---- engine
    e = Part("Engine", M)
    core = ((-.20, .30), (-.22, .52), (-.12, .74), (.16, .78), (.30, .62), (.24, .32), (.06, .235), (-.12, .25))
    e.net([[Vector((x, y, z)) for x, z in core] for y in (-.112, .112)], "black", closed=True)
    for y in (-.112, .112):
        e.face([e.bm.verts.new((x, y, z)) for x, z in core], "black")
    e.panel(Skin((1140, 960, .172), (1255, 890, .172), (1313, 950, .172), (1250, 1030, .168), (1150, 1050, .165), (1200, 980, .176)), [(1138, 950), (1230, 890), (1262, 880), (1294, 905), (1315, 950), (1300, 988), (1252, 1032), (1205, 1062), (1152, 1052), (1146, 1010)], "cover", thick=.05, r=8, bevel=.004)
    c = P(1188, 870, .205)
    e.turn(c, (0, -1, 0), [(-.05, .092), (-.010, .091), (-.002, .086), (.002, .078)], "cover", 44, True)
    e.turn(c, (0, -1, 0), [(.002, .078), (.004, .070), (.001, .066), (.003, .040), (.005, .001)], "cover", 40, True)
    out = Vector((0, -.004, 0))
    for a, wide, r1 in ((math.radians(108), .017, .080), (math.radians(-6), .012, .076), (math.radians(228), .014, .080)):
        d, q = Vector((math.cos(a), 0, math.sin(a))), Vector((-math.sin(a), 0, math.cos(a)))
        e.slab([c + out * 3.2 + d * .012 - q * wide * .5, c + out * 2.6 + d * r1 - q * wide, c + out * 2.6 + d * r1 + q * wide, c + out * 3.2 + d * .012 + q * wide * .5], .014, "cover", .002)
    e.panel(flat(.2185), [(1196, 866), (1228, 866), (1228, 876), (1196, 876)], "metal", thick=0, r=2)
    e.word(e.tree(), "JUNOON", 1212, 871, 6, 0, "face", .0006)
    for k in range(9):
        a = k * 2 * PI / 9 + .25
        e.bolt(c + Vector((.095 * math.cos(a), .020, .095 * math.sin(a))), (0, -1, 0), .0072)
    c = P(1252, 955, .184)
    e.turn(c, (0, -1, 0), [(-.02, .041), (.002, .040), (.005, .036), (.005, .026)], "cover", 30, True)
    e.turn(c, (0, -1, 0), [(.005, .026), (.011, .024), (.012, .018), (.012, .001)], "black", 26, True)
    for k in range(4):
        a = k * PI / 2 + .5
        e.bolt(c + Vector((.036 * math.cos(a), -.004, .036 * math.sin(a))), (0, -1, 0), .0065)
    e.turn(P(1262, 910, .178), (0, -1, 0), [(-.01, .014), (.004, .013), (.004, .007), (.001, .006), (.001, .001)], "alloy", 16, True)
    e.turn(P(1207, 1034, .176), (0, -1, 0), [(-.02, .021), (.008, .020), (.008, .015), (-.02, .014), (-.02, .001)], "cover", 22, True)
    for k in range(4):
        e.pipe([P(1160 + k * 13, 962, .178), P(1160 + k * 13, 1018, .176)], .0032, "cover", 6, 1, True)
    e.panel(Skin((1105, 1055, .175), (1180, 1010, .195), (1210, 1060, .180), (1165, 1035, .196)), [(1103, 1056), (1150, 1016), (1180, 1011), (1192, 1040), (1212, 1062)], "matte", thick=.02, r=5, bevel=.003)
    e.stud(e.tree(), 1165, 1032, .008)
    # ribs of the air duct, seen through the opening of the fairing
    for q in ([(1290, 780), (1375, 752), (1420, 752), (1480, 778), (1484, 790), (1450, 785), (1412, 768), (1380, 768), (1300, 798)], [(1325, 805), (1390, 782), (1430, 782), (1462, 800), (1440, 806), (1415, 798), (1392, 798), (1340, 818), (1356, 852), (1340, 852)]):
        e.panel(flat(.168), q, "matte", thick=.03, r=5, bevel=.003)
    e.panel(flat(.140), [(1240, 760), (1480, 750), (1490, 850), (1420, 925), (1330, 925), (1250, 850)], "black", thick=0, step=60)
    e.pipe([P(1295, 800, .150), P(1330, 850, .150), P(1342, 885, .155)], .012, "cast", 9, 3, True)
    e.turn(P(1344, 884, .170), (0, -1, 0), [(-.03, .018), (.004, .018), (.006, .014), (.002, .012), (.002, .001)], "metal", 20, True)
    e.bolt(P(1344, 884, .173), (0, -1, 0), .009)
    e.turn(P(1400, 815, .160), (0, -1, 0), [(-.02, .026), (.002, .025), (.004, .020), (.004, .001)], "cast", 20, True)
    radiator(e, P(1562, 965, .150), P(1676, 800, .165), .150, .160, 20, "cast")
    radiator(e, P(1548, 1112, .110), P(1566, 1008, .150), .120, .150, 14, "cast")
    e.done(root, 36)

    # ---- exhaust: box under the engine, one big silencer
    x = Part("Exhaust", M)
    x.slab(L(.150, (960, 1132), (1002, 1110), (1040, 1090), (1062, 1064), (1112, 1062), (1136, 1108), (1152, 1122), (1156, 1180), (1122, 1190), (980, 1176), (958, 1150)), .24, "bronze", .012, two=False)
    x.pipe([P(1140, 1146, .118), P(1230, 1150, .112), P(1330, 1155, .105), P(1420, 1135, .095), P(1520, 1090, .08)], [.036, .036, .036, .032, .028], "titan", 16, 4, uv=(.95, .40))
    for px in (1165, 1215, 1290):
        x.turn(P(px, 1148, .115), (1, 0, 0), [(-.005, .036), (-.003, .0395), (.003, .0395), (.005, .036)], "brushed", 20)
    x.pipe([P(1110, 1128, .080), P(1068, 1104, .125), P(1020, 1076, .156), P(960, 1038, .172), P(915, 1012, .180), P(872, 985, .185)], [.034, .034, .034, .033, .033, .033], "titan", 18, 5, uv=(.86, .33))
    for (px, py, w), (qx, qy, qw) in (((1008, 1070, .161), (996, 1062, .163)), ((1024, 1081, .157), (1012, 1073, .160)), ((888, 995, .183), (876, 988, .185))):
        a, d = P(px, py, w), P(qx, qy, qw)
        x.turn(a, d - a, [(-.005, .034), (-.003, .037), (.003, .037), (.005, .034)], "brushed", 20)
    a, d = P(872, 985, .185), P(622, 776, .222)
    ax = (d - a).normalized()
    u = ax.cross(Vector((0, 1, 0))).normalized()
    v = ax.cross(u)
    ln = (d - a).length
    pw = lambda q: math.copysign(abs(q) ** .72, q)
    s = 1 if u.z > 0 else -1

    def ring(at, h, w, cut=0):
        return [a + ax * (at + s * cut * math.cos(2 * PI * k / 32)) + u * h * pw(math.cos(2 * PI * k / 32)) + v * w * pw(math.sin(2 * PI * k / 32)) for k in range(32)]
    x.net([ring(0, .033, .033), ring(.012, .036, .034), ring(.075, .054, .046), ring(.082, .0555, .047)], "brushed", closed=True)
    x.net([ring(.080, .057, .049), ring(ln * .96, .057, .049, .012), ring(ln * .965, .0555, .047, .012)], "brushed", closed=True)
    x.net([ring(ln * .955, .058, .050, .012), ring(ln * 1.05, .054, .047, .022), ring(ln * 1.13, .044, .040, .030), ring(ln * 1.135, .040, .036, .030), ring(ln * 1.0, .036, .033, .012)], "carbon", closed=True)
    x.face(x.net([ring(ln * 1.0, .036, .033, .012), ring(ln * .8, .028, .026)], "black", closed=True)[-1], "black")
    tr = x.tree()
    for q in ((640, 748), (607, 781), (597, 815), (787, 915), (776, 936)):
        x.stud(tr, *q, .006, False)
    x.word(tr, "JUNOON", 655, 828, 24, 0, "metal", .0008, math.radians(-42), False)
    x.panel(flat(.196), [(776, 838), (800, 830), (860, 854), (904, 868), (912, 885), (904, 904), (888, 908), (872, 890), (800, 880), (778, 852)], "face", [[(802, 846), (826, 850), (850, 868), (830, 868)]], .006, r=6, two=False)
    x.turn(P(888, 889, .200), (0, -1, 0), [(-.03, .018), (.004, .018), (.006, .014), (.002, .012), (.002, .001)], "alloy", 20)
    x.done(root, 36)

    # ---- seat and tail
    s = Part("Seat", M)
    s.sheet([Q((862, 545, 0), (890, 527, 0), (950, 531, 0), (1020, 551, 0), (1070, 561, 0), (1120, 549, 0)), Q((862, 549, .07), (892, 531, .088), (952, 536, .092), (1022, 556, .084), (1072, 565, .076), (1120, 555, .066)), Q((864, 562, .102), (896, 562, .122), (955, 578, .126), (1022, 592, .118), (1072, 592, .108), (1118, 574, .092)),
             Q((872, 578, .106), (905, 590, .122), (960, 612, .126), (1022, 627, .120), (1064, 620, .112), (1112, 597, .098)), Q((876, 582, .09), (908, 595, .10), (962, 617, .10), (1022, 632, .09), (1066, 624, .085), (1112, 601, .08))], "seat", 5, 4, 0, out=up)
    s.panel(Skin((900, 595, .112), (1000, 628, .118), (1090, 625, .124), (1080, 670, .130), (1000, 640, .124)), [(884, 588), (960, 616), (1022, 631), (1064, 624), (1100, 612), (1096, 640), (1072, 672), (1040, 664), (960, 630), (900, 602)], "carbon", thick=.006, r=4)
    mid = Skin((828, 460, .092), (905, 468, .068), (945, 520, .074), (880, 527, .085), (862, 560, .104), (835, 520, .112), (880, 495, .080))
    s.panel(mid, [(826, 458), (906, 467), (928, 490), (948, 520), (964, 532), (884, 527), (866, 536), (862, 560), (850, 562), (838, 522)], "metal", thick=.006, r=4)
    s.sheet([Q((826, 455, 0), (906, 463, 0), (950, 522, 0)), Q((826, 457, .094), (906, 467, .070), (950, 522, .076))], "metal", 4, 2, 0, out=up)
    s.panel(mid, [(862, 476), (902, 478), (936, 520), (884, 522), (866, 526)], "matte", thick=0, lift=.0012, r=5)
    s.turn(P(884, 488, .084), (0, -1, .3), [(-.004, .010), (.004, .010), (.005, .006), (.002, .005), (.002, .001)], "alloy", 16, True)
    s.sheet([Q((828, 762, .070), (848, 736, .080), (905, 762, .100), (965, 800, .108), (1012, 868, .110)), Q((830, 775, .094), (850, 770, .106), (905, 805, .118), (955, 850, .122), (1000, 893, .118)), Q((850, 802, .100), (880, 842, .112), (908, 875, .118), (940, 895, .120), (985, 905, .116))], "carbon", 4, 4, .005)
    s.sheet([[P(x0, y0, w) for x0, y0 in ((828, 762), (848, 735), (905, 760), (965, 797), (1012, 865))] for w in (0, .04, .080)], "carbon", 4, 2, 0, out=(0, 0, 1))
    s.done(root, 30)

    c = Part("Tail", M)
    hump = [Q((682, 413, 0), (740, 408, 0), (810, 408, 0), (865, 420, 0), (912, 464, 0)), Q((684, 413, .035), (742, 409, .050), (812, 410, .056), (864, 422, .054), (911, 465, .048)), Q((698, 419, .054), (760, 440, .086), (806, 456, .096), (860, 463, .090), (908, 468, .072))]
    c.sheet(hump, "paint", 5, 5, .006, out=up)
    tr = c.tree()
    c.panel(laid(tr), [(735, 415), (816, 414), (803, 445), (786, 440), (777, 425)], "navy", thick=0, lift=.0014, r=2, step=14)
    tail = Skin((662, 417, .045), (680, 422, .056), (800, 458, .108), (826, 461, .112), (783, 510, .124), (835, 540, .124), (840, 565, .118), (750, 505, .100), (695, 445, .068), (740, 470, .098))
    c.panel(tail, [(662, 416), (682, 421), (740, 441), (800, 458), (826, 460), (830, 470), (800, 472), (788, 480), (782, 510), (836, 541), (842, 566), (800, 541), (750, 506), (705, 470), (694, 445)], "paint", thick=.005, r=4)
    c.panel(tail, [(673, 420), (702, 428), (792, 457), (778, 480), (722, 456), (702, 442)], "sky", thick=0, lift=.0008, r=2)
    c.panel(tail, [(786, 478), (800, 470), (826, 468), (832, 500), (838, 540), (782, 512)], "mesh", thick=0, lift=-.006, r=2)
    c.panel(Skin((663, 420, .040), (695, 446, .064), (750, 507, .096), (842, 566, .114), (900, 592, .116), (922, 655, .108), (860, 632, .085), (750, 530, .070), (690, 462, .052)), [(663, 419), (694, 446), (705, 471), (750, 507), (800, 542), (842, 566), (886, 586), (900, 592), (922, 655), (905, 657), (880, 645), (858, 632), (750, 532), (690, 464)], "carbon", thick=.004, r=3)
    c.stud(c.tree(), 890, 620, .008)
    c.sheet([Q((664, 421, 0), (690, 464, 0), (750, 532, 0), (858, 632, 0), (925, 700, 0)), Q((664, 421, .038), (690, 464, .050), (750, 532, .068), (858, 632, .083), (925, 700, .090))], "matte", 4, 2, .003, out=(-1, 0, -1))
    c.sheet([Q((682, 413, 0), (683, 413, .034), (697, 419, .052)), Q((660, 417, 0), (661, 417, .024), (664, 418, .042))], "tail", 3, 2, .003, out=(-1, 0, .3))
    c.done(root, 30)

    # ---- fairing: white blade with its colours, black belly
    b = Part("Fairings", M)
    body = Skin((1150, 722, .187), (1212, 765, .188), (1265, 698, .197), (1350, 690, .216), (1350, 728, .214), (1450, 665, .236), (1410, 738, .226), (1482, 790, .226), (1375, 858, .206), (1440, 822, .218), (1480, 905, .206), (1520, 900, .206), (1590, 852, .206), (1550, 750, .250), (1550, 680, .250), (1600, 645, .246), (1668, 634, .234), (1640, 582, .222), (1730, 590, .205), (1800, 640, .170),
                (1850, 656, .140), (1930, 670, .085), (1938, 682, .080), (1845, 692, .150), (1750, 755, .186), (1640, 815, .200), (1700, 690, .228), (1640, 740, .238))
    b.panel(body, [(1640, 582), (1660, 576), (1730, 589), (1752, 601), (1800, 640), (1850, 656), (1930, 670), (1938, 682), (1900, 688), (1845, 692), (1800, 715), (1750, 758), (1640, 815), (1590, 852), (1520, 900), (1490, 910), (1478, 904), (1375, 858), (1400, 843), (1440, 822), (1474, 804), (1482, 790), (1470, 774), (1446, 754), (1410, 738), (1350, 728), (1300, 736), (1212, 765), (1150, 722), (1160, 710), (1225, 691), (1265, 698), (1350, 690), (1450, 666), (1500, 656), (1600, 645), (1668, 635), (1645, 597)], "paint", thick=.008, r=6, bevel=.0024)
    paint = lambda q, m: b.panel(body, q, m, thick=0, lift=.0008, r=2)
    paint([(1270, 701), (1360, 691), (1412, 694), (1505, 722), (1592, 757), (1550, 790), (1478, 821), (1520, 800), (1546, 782), (1547, 768), (1530, 750), (1480, 728), (1440, 719), (1350, 717), (1240, 743), (1206, 756), (1262, 728), (1281, 712)], "navy")
    paint([(1157, 721), (1190, 707), (1227, 698), (1270, 701), (1281, 712), (1262, 728), (1206, 756)], "sky")
    paint([(1384, 857), (1440, 827), (1478, 822), (1550, 790), (1592, 757), (1640, 772), (1738, 758), (1700, 776), (1662, 796), (1640, 807), (1612, 809), (1590, 820), (1535, 860), (1515, 888), (1502, 900), (1482, 900), (1475, 892)], "red")
    paint([(1640, 695), (1700, 690), (1720, 668), (1726, 682), (1716, 700), (1690, 722), (1628, 707)], "red")
    tr = b.tree()
    b.word(tr, "JUNOON", 1535, 716, 50, .16, "black", .0020)
    b.word(tr, "JUNOON", 1532, 712, 50, .16, "face", .0032)
    hit, nor = body(1672, 667), (body(1674, 667) - body(1670, 667)).cross(body(1672, 669) - body(1672, 665)).normalized()
    nor = nor if nor.y < 0 else -nor
    b.turn(hit, nor, [(0, .034), (.004, .033), (.005, .031)], "alloy", 30, True)
    b.turn(hit, nor, [(.005, .031), (.005, .001)], "black", 30, True)
    b.word(b.tree(), "JR", 1672, 667, 26, .10, "face", .001)
    # carbon side above the blade
    top = Skin((1265, 697, .192), (1310, 690, .200), (1350, 688, .211), (1480, 658, .235), (1600, 643, .242), (1665, 630, .230), (1640, 580, .218), (1645, 548, .210), (1580, 560, .195), (1530, 562, .186), (1470, 575, .184), (1400, 615, .188), (1345, 655, .194), (1550, 600, .224))
    b.panel(top, [(1265, 699), (1310, 688), (1345, 654), (1400, 614), (1470, 574), (1530, 561), (1580, 559), (1640, 546), (1650, 566), (1642, 582), (1668, 632), (1600, 646), (1480, 661), (1350, 691)], "carbon", thick=.005, r=5)
    b.pipe([top(x0, y0) + Vector((0, -.002, .001)) for x0, y0 in ((1330, 680), (1400, 638), (1480, 605), (1560, 588), (1636, 572))], .003, "carbon", 6, 4, True)
    belly = Skin((1200, 765, .180), (1310, 930, .200), (1370, 928, .204), (1480, 908, .216), (1590, 855, .208), (1535, 1040, .188), (1610, 1215, .128), (1430, 1207, .148), (1270, 1110, .168), (1105, 1055, .164), (1400, 1050, .200), (1250, 820, .188), (1545, 1080, .180), (1250, 1030, .185), (1240, 758, .186))
    b.panel(belly, [(1198, 764), (1240, 757), (1236, 785), (1252, 820), (1310, 880), (1345, 920), (1370, 929), (1400, 921), (1440, 906), (1480, 909), (1520, 902), (1592, 853), (1560, 900), (1532, 958), (1525, 985), (1535, 1040), (1545, 1080), (1570, 1130), (1602, 1190), (1612, 1215), (1600, 1220), (1430, 1208), (1400, 1180), (1330, 1146), (1270, 1111), (1150, 1091), (1103, 1056), (1150, 1062), (1205, 1064), (1250, 1031), (1300, 982), (1314, 952), (1310, 930), (1260, 870), (1216, 802)], "matte",
            [[(1300, 1096), (1346, 1076), (1492, 1170), (1470, 1166), (1420, 1158)], [(1456, 1046), (1482, 1051), (1516, 1106), (1514, 1120), (1498, 1114)]], .005, r=6, bevel=.0022)
    low = lambda q, m, lift=.0008: b.panel(belly, q, m, thick=0, lift=lift, r=2)
    low([(1263, 1052), (1313, 1021), (1356, 1072), (1346, 1072)], "sky")
    low([(1313, 1021), (1356, 1022), (1384, 1064), (1450, 1124), (1356, 1072)], "navy")
    low([(1356, 1022), (1430, 1046), (1554, 1171), (1500, 1171), (1450, 1124), (1384, 1064)], "red")
    b.word(b.tree(), "JUNOON", 1444, 1094, 30, 0, "white", .001, math.radians(-46))
    tr = b.tree()
    for q in ((1481, 922), (1334, 990), (1537, 1190)):
        b.stud(tr, *q, .008)
    b.panel(Skin((1650, 812, .190), (1750, 756, .180), (1845, 690, .143), (1938, 681, .075), (1978, 664, .024), (2004, 660, 0), (2012, 690, 0), (1960, 740, .040), (1860, 780, .085), (1740, 790, .150)), [(1648, 812), (1750, 757), (1845, 690), (1934, 680), (1955, 660), (1978, 663), (2004, 660), (2012, 690), (1965, 735), (1860, 780), (1740, 790), (1660, 832)], "matte", thick=.004, r=4)
    # wing: springs from the cheek, bends down at its tip
    b.sheet([Q((1717, 659, .226), (1782, 672, .212), (1848, 685, .165)), Q((1728, 684, .262), (1780, 694, .258), (1830, 700, .225)), Q((1694, 722, .312), (1755, 732, .312), (1800, 724, .285)), Q((1640, 752, .335), (1702, 760, .338), (1762, 758, .312))], "carbon", 5, 4, .008, out=(0, -.3, 1))
    b.sheet([Q((1640, 752, .335), (1702, 760, .338), (1762, 758, .312)), Q((1584, 768, .345), (1645, 786, .350), (1716, 772, .335))], "carbon", 5, 3, .006, out=(0, -1, .2))
    b.sheet([Q((1790, 690, .215), (1846, 694, .165), (1905, 690, .110)), Q((1792, 704, .225), (1846, 706, .185), (1900, 698, .125))], "cast", 4, 2, .004, out=(0, -.3, 1))
    mudguard(b, "carbon", "carbon")
    leg = Skin((1778, 845, .100), (1830, 810, .100), (1935, 808, .082), (1915, 870, .100), (1905, 935, .102), (1898, 1050, .104), (1845, 1030, .114), (1812, 920, .118), (1786, 870, .114), (1855, 930, .119))
    b.panel(leg, [(1777, 846), (1790, 826), (1830, 811), (1880, 800), (1938, 808), (1965, 812), (1918, 876), (1905, 935), (1899, 1052), (1870, 1042), (1846, 1030), (1840, 1000), (1812, 920), (1785, 870)], "carbon", [[(1822, 830), (1868, 808), (1904, 813), (1852, 850), (1828, 876), (1818, 846)]], .005, r=6)
    b.panel(leg, [(1838, 895), (1872, 893), (1876, 953), (1842, 955)], "amber", thick=.003, lift=.003, r=3)
    tr = b.tree()
    for q in ((1810, 894), (1846, 984)):
        b.stud(tr, *q, .008)
    fork(b, P(1570, 372, .104), "black", "cast", .235)
    b.slab(L(.118, (1772, 992), (1822, 966), (1838, 1030), (1858, 1062), (1846, 1104), (1816, 1112), (1806, 1060)), .030, "cast", .006)
    b.pipe([P(1738, 1000, .104), P(1765, 1005, .106), P(1812, 1055, .108)], .0110, "cast", 10, 3, True, True)
    b.pipe([P(1715, 1100, .102), P(1765, 1100, .106), P(1820, 1092, .108)], .0115, "cast", 10, 3, True, True)
    b.slab(L(.124, (1712, 976), (1742, 972), (1756, 990), (1752, 1012), (1740, 1030), (1744, 1050), (1738, 1068), (1728, 1100), (1694, 1098), (1690, 1070), (1702, 1040), (1706, 1004)), .050, "brake", .010)
    b.word(b.tree(), "JUNOON", 1722, 1036, 12, 0, "white", .001, math.radians(78))
    for q in ((1708, 985, .112), (1688, 1084, .112)):
        b.turn(P(*q), (0, -1, 0), [(-.02, .010), (.004, .010), (.006, .008), (.006, .001)], "alloy", 12, True)
    b.pipe([P(1654, 820, .12), P(1672, 860, .115), P(1706, 910, .108), P(1716, 955, .104), P(1728, 980, .104)], .0045, "metal", 7, 4, True)
    mirror(b, P(1592, 326, .206), "carbon")
    b.done(root, 30)

    # ---- nose
    n = Part("Cowl", M)
    nose = Skin((1570, 328, .206), (1600, 320, .200), (1650, 320, .192), (1687, 322, .182), (1745, 370, .156), (1790, 410, .132), (1830, 447, .106), (1860, 485, .088), (1920, 525, .050), (1950, 570, .038), (1965, 620, .032), (1977, 665, .027), (1930, 625, .080), (1880, 598, .120), (1830, 575, .152), (1800, 560, .168), (1735, 580, .198), (1645, 552, .216), (1690, 490, .217), (1697, 410, .210), (1610, 350, .210),
                (1780, 500, .174), (1850, 540, .126), (1720, 450, .200), (1950, 505, 0), (1978, 560, 0), (1993, 610, 0), (2001, 660, 0))
    n.panel(nose, [(1570, 328), (1600, 320), (1650, 320), (1687, 322), (1705, 335), (1745, 370), (1790, 410), (1830, 447), (1852, 477), (1880, 498), (1920, 525), (1950, 570), (1965, 620), (1977, 665), (1958, 654), (1930, 625), (1880, 598), (1830, 575), (1800, 560), (1775, 560), (1735, 580), (1645, 552), (1670, 525), (1690, 490), (1698, 460), (1697, 410), (1690, 391), (1670, 378), (1610, 350)], "paint", thick=.006, r=5, bevel=.0022)
    paint = lambda q, m, lift=.0008: n.panel(nose, q, m, thick=0, lift=lift, r=2)
    paint([(1692, 376), (1706, 374), (1760, 405), (1800, 446), (1820, 475), (1850, 505), (1905, 548), (1944, 582), (1962, 622), (1973, 658), (1946, 640), (1930, 606), (1900, 562), (1870, 532), (1804, 488), (1780, 460), (1722, 400)], "red")
    paint([(1722, 400), (1780, 460), (1804, 488), (1870, 532), (1900, 562), (1918, 590), (1880, 575), (1843, 547), (1797, 520), (1790, 500), (1760, 465), (1744, 440)], "navy")
    paint([(1736, 545), (1797, 520), (1843, 547), (1880, 575), (1918, 590), (1930, 606), (1938, 624), (1870, 584), (1802, 556), (1772, 557)], "sky")
    paint([(1701, 357), (1712, 355), (1760, 386), (1768, 397), (1754, 399), (1714, 380)], "black")
    n.word(n.tree(), "JUNOON", 1893, 545, 13, .72, "white", .0012)
    n.panel(nose, [(1828, 445), (1852, 477), (1880, 498), (1920, 525), (1950, 570), (1965, 620), (1977, 665), (2001, 661), (1993, 610), (1978, 560), (1950, 505), (1905, 490), (1860, 462)], "black", thick=.004, lift=-.004, r=2)
    for k in (0, 1):  # ribs of the black middle
        n.pipe([nose(x0 + k * 14, y0 - k * 5) + Vector((.001, 0, .001)) for x0, y0 in ((1880, 492), (1936, 533), (1962, 575), (1975, 620), (1985, 662))], .0025, "matte", 6, 4, True)
    lamp = Skin((1755, 575, .180), (1800, 562, .160), (1830, 577, .145), (1880, 600, .112), (1930, 628, .072), (1958, 652, .040), (1930, 668, .070), (1850, 656, .126), (1790, 615, .160))
    n.panel(lamp, [(1735, 578), (1775, 558), (1802, 558), (1832, 574), (1880, 597), (1932, 624), (1962, 652), (1935, 672), (1850, 660), (1800, 642), (1752, 602)], "black", thick=0, lift=-.004, r=3)
    n.panel(lamp, [(1787, 594), (1796, 594), (1809, 624), (1823, 639), (1870, 651), (1896, 653), (1921, 637), (1926, 642), (1898, 661), (1868, 659), (1818, 647), (1801, 628)], "drl", thick=.003, r=2)
    n.turn(lamp(1836, 614), (.55, -.8, 0), [(-.02, .001), (-.002, .021), (.003, .021), (.003, .018), (.000, .016), (.004, .010), (.006, .001)], "lens", 24, True)
    n.sheet([Q((1560, 335, .185), (1615, 345, .176), (1705, 380, .155), (1795, 430, .115)), Q((1580, 420, .180), (1640, 440, .180), (1720, 470, .170), (1810, 490, .120))], "black", 4, 3, .003)
    tr = n.tree()
    for q in ((1649, 327), (1746, 375)):
        n.stud(tr, *q, .0070)
    n.done(root, 30)

    v = Part("Windscreen", M)
    v.sheet([Q((1708, 190, 0), (1800, 292, 0), (1880, 397, 0), (1950, 500, 0)), Q((1684, 192, .045), (1775, 292, .043), (1858, 397, .036), (1935, 495, .024)), Q((1630, 230, .105), (1730, 305, .100), (1815, 400, .085), (1905, 487, .050)), Q((1592, 280, .166), (1688, 319, .168), (1762, 386, .146), (1850, 455, .094))], "acrylic", 6, 5, 0, out=(.5, -.3, 1))
    v.sheet([Q((1592, 280, .166), (1640, 300, .168), (1688, 319, .168)), Q((1516, 298, .225), (1562, 312, .222), (1615, 320, .206))], "acrylic", 5, 3, 0, out=up)
    v.sheet([Q((1516, 298, .225), (1562, 312, .222), (1612, 321, .208)), Q((1490, 317, .250), (1535, 347, .248), (1572, 329, .226))], "acrylic", 4, 2, 0, out=up)
    v.pipe(curve(Q((1708, 190, 0), (1684, 192, .045), (1630, 230, .105), (1592, 280, .166), (1516, 298, .225), (1490, 317, .250), (1535, 347, .248), (1572, 329, .226)), 5), .002, "black", 6, 1, True)
    v.done(root, 60)


# ---------------- Hayabusa ----------------
def hayabusa(M, root):
    def L(w, *px):
        return [P(x, y, w) for x, y in px]

    def Q(*pts):
        return [P(*p) for p in pts]
    hc.texture(M["paint"], "hayabusa_sheen", fine_weave(.34))
    for front in (True, False):
        wheel(M, root, front, "seven", "black", ((.25, 2.75, "trim"), (3.40, 2.75, "trim")), -1)
    up = (0, -.4, 1)

    # ---- tank: the pad behind the seam, the big shell and its hollow flank
    t = Part("FuelTank", M)
    ridge = Q((1097, 566, 0), (1118, 512, 0), (1165, 458, 0), (1222, 423, 0), (1305, 402, 0), (1385, 408, 0), (1535, 455, 0))
    t.sheet([ridge, [q + Vector((0, -.022, -.0008)) for q in ridge],
             Q((1097, 570, .045), (1120, 516, .060), (1168, 464, .075), (1226, 432, .088), (1308, 413, .094), (1388, 419, .090), (1525, 466, .07)),
             Q((1098, 580, .080), (1122, 535, .100), (1172, 492, .125), (1236, 468, .145), (1320, 452, .155), (1398, 456, .148), (1500, 488, .12)),
             Q((1101, 598, .094), (1126, 575, .112), (1176, 545, .135), (1243, 520, .152), (1320, 505, .156), (1395, 500, .150), (1490, 505, .135)),
             Q((1108, 622, .100), (1140, 634, .118), (1190, 627, .138), (1250, 613, .156), (1310, 580, .168), (1390, 556, .166), (1490, 545, .150))], "paint", 5, 5, 0, out=up, relax=4)
    t.sheet([Q((1262, 598, .160), (1292, 570, .165), (1340, 535, .167), (1395, 505, .164), (1450, 483, .158), (1500, 474, .146)), Q((1268, 603, .170), (1302, 574, .178), (1348, 546, .181), (1400, 528, .178), (1450, 514, .170), (1500, 505, .154)),
             Q((1275, 606, .174), (1310, 577, .183), (1350, 556, .186), (1400, 548, .184), (1450, 544, .176), (1500, 540, .160))], "paint", 5, 3, .004)
    at = laid(t.tree())
    lay = lambda q, m, lift=.0014: t.panel(at, q, m, thick=0, lift=lift, r=2, step=10)
    t.pipe([at(x, y) for x, y in ((1214, 447), (1221, 480), (1227, 530), (1231, 580), (1234, 612))], .0016, "black", 5, 4, True)
    t.pipe([at(x, y) for x, y in ((1236, 468), (1262, 458), (1320, 453), (1398, 457), (1440, 466))], .0013, "matte", 5, 4, True)
    lay([(1180, 461), (1194, 456), (1206, 464), (1211, 482), (1206, 500), (1197, 509), (1186, 500), (1178, 480)], "trim")
    lay([(1183, 466), (1194, 461), (1203, 468), (1206, 482), (1202, 495), (1196, 500), (1188, 494), (1182, 479)], "black", .0022)
    t.word(t.tree(), "JUNOON", 1338, 428, 28, .13, "cast", .0032)
    t.turn(P(1384, 408, 0) + Vector((0, 0, -.006)), (.10, 0, 1), [(0, .040), (.010, .040), (.013, .036), (.013, .026), (.010, .024), (.010, .001)], "metal", 32)
    t.done(root, 30)

    # ---- side cover with its quilted knee pad, frame, swingarm
    f = Part("Frame", M)
    cover = Skin((957, 664, .118), (1000, 652, .123), (1110, 637, .132), (1200, 622, .146), (1275, 606, .165), (1342, 617, .186), (1260, 692, .182), (1195, 765, .176), (1135, 850, .172), (1112, 935, .168), (1010, 870, .160), (1000, 790, .150), (1060, 900, .166), (1160, 690, .174), (1090, 720, .164), (1055, 1085, .160), (1120, 1075, .165))
    f.panel(cover, [(957, 664), (1000, 652), (1050, 643), (1110, 637), (1180, 625), (1275, 605), (1312, 606), (1343, 617), (1300, 655), (1250, 700), (1200, 755), (1165, 800), (1138, 850), (1122, 895), (1112, 935), (1085, 960), (1082, 1000), (1095, 1040), (1122, 1075), (1105, 1088), (1058, 1086), (1036, 1060), (1012, 1000), (1012, 900), (1010, 850), (1002, 800), (985, 730)], "matte", [[(1014, 787), (1020, 776), (1034, 776), (1040, 787), (1034, 798), (1020, 798)]], .012, r=9, bevel=.004, step=30)
    f.panel(cover, [(1030, 648), (1120, 633), (1232, 618), (1272, 620), (1250, 668), (1212, 712), (1190, 720), (1168, 722), (1132, 750), (1098, 778), (1062, 782), (1034, 750), (1020, 702), (1020, 670)], "black", thick=0, lift=.0006, r=8)
    pad = [(1036, 654), (1120, 640), (1232, 626), (1260, 628), (1240, 665), (1205, 706), (1186, 713), (1164, 715), (1128, 742), (1094, 769), (1065, 773), (1042, 746), (1028, 700), (1027, 676)]
    f.panel(cover, pad, "matte", thick=.004, lift=.0045, r=8, bevel=.002, step=30)
    quilt = [(1040, 664), (1120, 648), (1226, 634), (1244, 640), (1205, 692), (1160, 706), (1122, 732), (1094, 752), (1040, 700)]
    for (x0, y0), (dx, dy), n, (sx, sy) in (((1010, 690), (260, -58), 6, (4, 21)), ((1020, 640), (110, 110), 9, (31, -7))):
        for k in range(n):
            run = []
            for i in range(25):
                q = (x0 + sx * k + dx * i / 24, y0 + sy * k + dy * i / 24)
                if inside(q, quilt):
                    run.append(cover(*q) + Vector((0, -.0052, 0)))
            if len(run) > 3:
                f.pipe([run[0], run[len(run) // 2], run[-1]], .0017, "matte", 4, 2, True)
    f.panel(cover, [(1116, 768), (1180, 722), (1194, 734), (1164, 790), (1132, 850), (1122, 800)], "metal", thick=0, lift=.0012, r=4)
    f.pipe([cover(x, y) + Vector((0, -.002, 0)) for x, y in ((1117, 770), (1124, 805), (1134, 845))], .0032, "alloy", 6, 3, True)
    for q, r in (((1107, 840), .0125), ((1071, 1048), .0115), ((1003, 656), .009)):
        c = cover(*q)
        f.turn(c, (0, -1, 0), [(-.002, r * 1.6), (.0014, r * 1.6), (.0014, r)], "black", 20, True)
        f.turn(c, (0, -1, 0), [(0, r), (.007, r * .95), (.008, r * .55), (.003, r * .5), (.003, .001)], "alloy", 16, True)
    c = cover(1054, 940)
    f.turn(c, (0, -1, 0), [(-.004, .030), (.004, .029), (.005, .023)], "black", 26, True)
    f.turn(c, (0, -1, 0), [(.003, .022), (.009, .021), (.009, .0145), (-.004, .013), (-.004, .001)], "alloy", 24, True)
    # swingarm: a braced black beam on both sides, chain on the left
    arm = Skin((640, 985, .128), (700, 975, .128), (830, 950, .130), (990, 920, .134), (1010, 965, .134), (900, 1012, .132), (780, 1032, .130), (645, 1036, .128), (850, 870, .130), (940, 850, .132))
    f.panel(arm, [(640, 984), (700, 974), (830, 950), (990, 920), (1012, 940), (1008, 975), (900, 1014), (780, 1034), (700, 1042), (645, 1036)], "matte", thick=.032, r=8, bevel=.003, step=32)
    f.panel(arm, [(790, 958), (796, 900), (846, 864), (905, 842), (950, 842), (1000, 880), (998, 922), (960, 928), (930, 880), (880, 880), (836, 906), (822, 952)], "metal", thick=.026, r=7, bevel=.003, step=28)
    f.slab(L(.127, (650, 984), (700, 984), (702, 1030), (650, 1030)), .03, "cast", .002)
    f.turn(P(674, 1006, .130), (0, -1, 0), [(-.01, .020), (.010, .019), (.010, .012), (-.01, .011), (-.01, .001)], "alloy", 22, True)
    f.bolt(P(710, 1026, .131), (0, -1, 0), .009)
    chain(f)
    f.slab(L(.104, (742, 890), (790, 900), (806, 930), (792, 962), (756, 958), (736, 926)), .055, "black", .007, two=False)
    # subframe, struts of the passenger pegs
    f.panel(Skin((900, 640, .095), (1040, 660, .112), (1000, 800, .118), (960, 790, .112), (880, 680, .090)), [(866, 650), (930, 640), (1040, 655), (1020, 780), (1000, 810), (960, 795), (930, 745), (890, 690)], "black", thick=.01, r=8)
    for way, r in ((((900, 748), (850, 772), (800, 806), (768, 820)), .0105), (((822, 728), (806, 770), (795, 806)), .0085), (((1000, 780), (985, 812), (975, 850)), .010), (((768, 824), (764, 800), (742, 762), (728, 742)), .0095)):
        f.pipe([P(x, y, .128) for x, y in way], r, "matte", 9, 4, True, True)
    f.slab(L(.140, (748, 806), (790, 802), (796, 816), (778, 842), (756, 838)), .024, "matte", .003)
    f.bolt(P(770, 817, .142), (0, -1, 0), .008)
    f.slab(L(.146, (700, 738), (708, 734), (734, 752), (728, 764), (706, 756)), .020, "metal", .003)
    f.turn(P(706, 782, .150), (.5, -.8, -.2), [(-.016, .010), (.004, .010), (.006, .007), (.006, .001)], "alloy", 14, True)
    # rearset
    f.panel(flat(.164), [(903, 836), (915, 830), (945, 834), (985, 852), (1000, 874), (1002, 900), (978, 922), (962, 946), (950, 926), (926, 882), (912, 862)], "matte", [[(932, 890), (948, 896), (956, 914), (944, 912)]], .012, r=6, bevel=.003)
    f.pipe([P(932, 856, .167), P(966, 878, .167)], .006, "black", 8, 1, True, True)
    for q in ((924, 851, .166), (972, 880, .166)):
        f.bolt(P(*q), (0, -1, 0), .0085)
    f.panel(flat(.168), [(975, 918), (1004, 912), (1012, 940), (1022, 985), (1012, 1004), (994, 1000), (980, 972), (948, 975), (946, 960), (972, 950)], "metal", thick=.014, r=6, bevel=.003)
    for q in ((994, 924), (988, 962), (1008, 989), (966, 969)):
        f.turn(P(*q, .170), (0, -1, 0), [(-.002, .0145), (.004, .014), (.007, .010), (.007, .006), (.003, .005), (.003, .001)], "alloy", 16, True)
    for a, d, r, m in ((P(966, 970, .176), P(906, 973, .250), .0115, "matte"), (P(1020, 1030, .180), P(1050, 1028, .208), .0070, "alloy")):
        f.pipe([a, d], r, m, 10, 1, True, True)
        for k in range(6):
            f.turn(a.lerp(d, .3 + k * .12), d - a, [(-.002, r), (0, r + .0024), (.002, r)], m, 10, True)
    f.panel(flat(.176), [(975, 992), (990, 996), (1032, 1022), (1030, 1034), (1010, 1030), (976, 1010)], "face", thick=.009, r=4)
    f.pipe([P(905, 975, .250), P(897, 1000, .250), P(890, 1022, .250)], .0032, "alloy", 6, 2, True, True)
    f.pipe([P(1585, 440, .0), P(1610, 610, .0)], .034, "metal", 14, 1)
    f.panel(flat(.055), [(1500, 500), (1690, 440), (1700, 545), (1690, 600), (1510, 590)], "black", thick=0, step=60)
    f.done(root, 38)

    # ---- engine: what shows behind the fairing
    e = Part("Engine", M)
    core = ((-.20, .30), (-.22, .52), (-.12, .74), (.16, .78), (.30, .62), (.24, .32), (.06, .235), (-.12, .25))
    e.net([[Vector((x, y, z)) for x, z in core] for y in (-.112, .112)], "black", closed=True)
    for y in (-.112, .112):
        e.face([e.bm.verts.new((x, y, z)) for x, z in core], "black")
    c = P(1160, 940, .176)
    e.turn(c, (0, -1, 0), [(-.07, .092), (-.010, .091), (-.002, .086), (.002, .078)], "cover", 44, True)
    e.turn(c, (0, -1, 0), [(.002, .078), (.004, .070), (.001, .066), (.003, .040), (.005, .001)], "cover", 40, True)
    for a in (140, 172, 204, 236, 268):
        d = Vector((math.cos(math.radians(a)), 0, math.sin(math.radians(a))))
        e.pipe([c + d * .026 + Vector((0, -.004, 0)), c + d * .064 + Vector((0, -.003, 0))], .0045, "cover", 7, 1, True, True)
    for q in ((1099, 1030), (1125, 1048), (1122, 866), (1083, 905)):
        p = P(*q, .178)
        e.turn(p, (0, -1, 0), [(-.03, .016), (.002, .015), (.003, .010)], "cover", 16, True)
        e.turn(p, (0, -1, 0), [(.002, .010), (.008, .0095), (.009, .006), (.004, .005), (.004, .001)], "alloy", 14, True)
    e.panel(Skin((1012, 1030, .168), (1085, 1036, .174), (1125, 1075, .178), (1020, 1084, .166)), [(1012, 1030), (1050, 1032), (1085, 1036), (1100, 1060), (1126, 1074), (1106, 1092), (1055, 1086), (1020, 1084)], "carbon", thick=.006, r=5)
    radiator(e, P(1562, 965, .150), P(1676, 800, .165), .150, .160, 20, "cast")
    radiator(e, P(1548, 1112, .110), P(1566, 1008, .150), .120, .150, 14, "cast")
    e.done(root, 36)

    # ---- exhaust: collector, blued shield, long silencer with a carbon end
    x = Part("Exhaust", M)
    x.pipe([P(1060, 1112, .150), P(1130, 1138, .135), P(1230, 1150, .120), P(1330, 1160, .108), P(1430, 1168, .098), P(1530, 1130, .08)], [.034, .032, .031, .030, .029, .026], "bronze", 16, 4)
    for px, py, w in ((1185, 1146, .126), (1212, 1149, .122), (1292, 1157, .113), (1336, 1161, .108)):
        x.turn(P(px, py, w), (1, 0, -.12), [(-.006, .031), (-.004, .0345), (.004, .0345), (.006, .031)], "bronze", 20)
    x.pipe([P(1066, 1108, .152), P(1010, 1084, .166), P(955, 1058, .176), P(905, 1032, .184), P(850, 1000, .190), P(782, 960, .196)], [.030, .031, .032, .033, .037, .041], "titan", 20, 6, uv=(.60, .06))
    a, d = P(912, 1036, .183), P(898, 1028, .185)
    x.turn(a, d - a, [(-.006, .034), (-.004, .0375), (.004, .0375), (.006, .034)], "brushed", 22)
    x.panel(Skin((1062, 1096, .186), (1180, 1148, .164), (1100, 1146, .176), (1046, 1126, .184)), [(1062, 1095), (1100, 1112), (1182, 1149), (1140, 1150), (1100, 1146), (1046, 1127)], "brushed", thick=.004, r=3, two=False)
    a, d = P(792, 966, .196), P(540, 808, .226)
    ax = (d - a).normalized()
    u = ax.cross(Vector((0, 1, 0))).normalized()
    v = ax.cross(u)
    ln = (d - a).length
    pw = lambda q: math.copysign(abs(q) ** .72, q)
    s = 1 if u.z > 0 else -1

    def ring(at, h, w, cut=0):
        return [a + ax * (at + s * cut * math.cos(2 * PI * k / 32)) + u * h * pw(math.cos(2 * PI * k / 32)) + v * w * pw(math.sin(2 * PI * k / 32)) for k in range(32)]
    x.net([ring(0, .040, .038), ring(.012, .044, .041), ring(.045, .060, .052), ring(.078, .0625, .054)], "brushed", closed=True)
    x.net([ring(.074, .064, .055), ring(.092, .064, .055), ring(.093, .0625, .054), ring(ln * .93, .0625, .054, .012), ring(ln * .931, .064, .055, .012), ring(ln * .99, .064, .055, .012), ring(ln * .991, .062, .053, .012)], "brushed", closed=True)
    x.net([ring(ln * .985, .0645, .0555, .012), ring(ln * 1.08, .060, .052, .020), ring(ln * 1.16, .049, .044, .028), ring(ln * 1.165, .044, .040, .028), ring(ln * 1.02, .038, .034, .012)], "carbon", closed=True)
    x.face(x.net([ring(ln * 1.02, .038, .034, .012), ring(ln * .8, .028, .026)], "black", closed=True)[-1], "black")
    tr = x.tree()
    for q in ((553, 766), (523, 810), (516, 854), (742, 890), (722, 930), (714, 976)):
        x.stud(tr, *q, .0055, False)
    for q in ((800, 953), (862, 994)):
        x.stud(tr, *q, .010, False)
    on = laid(tr)
    x.panel(on, [(546, 804), (560, 802), (628, 846), (612, 888), (532, 838)], "black", thick=0, lift=.0010, r=2, step=12, two=False)
    x.word(x.tree(), "JUNOON", 581, 842, 20, 0, "amber", .0010, math.radians(-32), False)
    x.panel(flat(.178), [(660, 818), (668, 814), (700, 792), (716, 794), (726, 808), (728, 844), (712, 851)], "face", thick=.005, r=5, two=False)
    x.turn(P(708, 808, .181), (0, -1, 0), [(-.02, .014), (.004, .014), (.006, .010), (.002, .008), (.002, .001)], "alloy", 18)
    x.done(root, 36)

    # ---- seat, its copper surround and the hump
    s = Part("Seat", M)
    s.sheet([Q((820, 545, 0), (868, 536, 0), (940, 541, 0), (1000, 558, 0), (1050, 564, 0), (1112, 563, 0)), Q((820, 549, .070), (868, 539, .084), (942, 545, .088), (1002, 561, .080), (1050, 566, .072), (1112, 566, .060)), Q((814, 562, .108), (850, 572, .124), (930, 585, .128), (1000, 592, .118), (1052, 592, .106), (1112, 590, .092)),
             Q((822, 585, .116), (858, 614, .128), (925, 638, .130), (1000, 637, .122), (1054, 628, .114), (1110, 616, .100)), Q((828, 592, .10), (866, 624, .11), (930, 652, .112), (1000, 645, .105), (1056, 636, .098), (1110, 624, .088))], "seat", 5, 5, 0, out=up, relax=1)
    copper = Skin((722, 545, .116), (740, 528, .110), (800, 532, .110), (855, 538, .108), (812, 570, .124), (840, 605, .130), (890, 640, .133), (950, 655, .130), (1000, 800, .130), (955, 783, .129), (905, 700, .133), (790, 610, .130))
    s.panel(copper, [(721, 543), (741, 527), (800, 531), (860, 537), (828, 545), (813, 562), (814, 582), (840, 606), (890, 641), (920, 652), (952, 656), (962, 690), (1000, 800), (986, 798), (956, 784), (926, 742), (905, 700), (880, 676), (840, 651), (790, 612), (740, 577), (725, 558)], "trim", [[(917, 683), (930, 688), (941, 710), (938, 722), (927, 712)]], .010, r=6, bevel=.003)
    s.panel(copper, [(912, 678), (936, 686), (948, 716), (936, 728), (922, 716)], "black", thick=0, lift=-.011, r=3)
    s.panel(copper, [(742, 556), (762, 541), (778, 540), (788, 552), (784, 566), (772, 574), (752, 573)], "copper2", thick=0, lift=.0008, r=6, step=9)
    s.turn(copper(775, 555), (0, -1, .1), [(-.004, .011), (.006, .011), (.008, .008), (.004, .006), (.004, .001)], "alloy", 18, True)
    hoop = Skin((742, 525, .104), (762, 508, .102), (812, 468, .086), (822, 431, .050), (836, 425, .036), (835, 461, .078), (852, 535, .092), (800, 500, .096))
    s.panel(hoop, [(742, 525), (762, 508), (812, 468), (821, 452), (822, 431), (836, 425), (850, 434), (844, 456), (842, 484), (850, 510), (862, 538), (850, 537), (800, 529), (752, 530)], "trim", [[(792, 508), (832, 482), (838, 502), (843, 522), (838, 529), (802, 517)]], .014, r=4, bevel=.003, step=14)
    s.sheet([Q((816, 424, 0), (845, 422, 0), (876, 434, 0)), Q((822, 429, .050), (838, 424, .038), (851, 435, .043))], "trim", 4, 3, .004, out=up)
    s.sheet([Q((868, 437, 0), (875, 470, 0), (880, 502, 0), (886, 543, 0)), Q((856, 438, .030), (850, 470, .050), (856, 505, .050), (873, 543, .028)), Q((849, 443, .043), (836, 480, .073), (848, 510, .062), (866, 540, .042))], "seat", 5, 4, .035, out=(1, 0, .4))
    s.panel(flat(.050), [(780, 505), (828, 474), (834, 500), (842, 530), (790, 530)], "black", thick=0, step=40)
    s.word(s.tree(), "JR", 874, 486, 26, .05, "metal", .0012, two=False)
    s.done(root, 30)

    c = Part("Tail", M)
    c.sheet([Q((553, 551, 0), (610, 513, 0), (672, 477, 0), (745, 446, 0), (822, 424, 0)), Q((554, 553, .030), (612, 519, .045), (676, 486, .055), (750, 457, .060), (824, 432, .060)), Q((556, 558, .050), (620, 534, .078), (686, 508, .098), (750, 492, .104), (820, 456, .086))], "paint", 5, 5, .004, out=up)
    hump = laid(c.tree())
    c.pipe([hump(x0, y0) for x0, y0 in ((671, 482), (680, 494), (692, 503))], .0016, "black", 5, 4, True)
    tail = Skin((556, 558, .050), (620, 534, .079), (690, 509, .101), (735, 520, .112), (702, 545, .121), (760, 590, .128), (850, 640, .132), (890, 680, .132), (925, 740, .130), (955, 782, .127), (900, 755, .121), (820, 720, .110), (770, 690, .101), (720, 660, .090), (650, 620, .073), (600, 590, .058), (740, 630, .122), (752, 494, .106), (815, 462, .090))
    c.panel(tail, [(555, 557), (590, 545), (620, 533), (686, 507), (750, 491), (818, 457), (814, 468), (764, 507), (737, 526), (718, 536), (708, 546), (720, 562), (760, 593), (850, 645), (885, 680), (925, 744), (956, 783), (900, 757), (820, 722), (770, 692), (720, 662), (650, 622), (600, 590), (572, 568)], "paint", thick=.005, r=4, bevel=.002, step=26)
    c.pipe([tail(x0, y0) + Vector((0, -.001, 0)) for x0, y0 in ((736, 522), (706, 538), (706, 548), (760, 594), (850, 647), (888, 684), (926, 745))], .0028, "metal", 6, 4, True)
    c.word(c.tree(), "JUNOON", 624, 546, 18, -.10, "trim", .0012)
    low = Skin((572, 568, .046), (600, 590, .056), (650, 620, .070), (720, 660, .087), (770, 690, .098), (820, 722, .106), (780, 700, .090), (700, 668, .074), (640, 640, .060), (600, 612, .050))
    c.panel(low, [(585, 578), (600, 589), (650, 621), (720, 661), (770, 691), (826, 726), (806, 722), (782, 712), (762, 692), (712, 664), (650, 640), (632, 634), (602, 608)], "black", thick=.004, r=3)
    c.sheet([Q((600, 612, 0), (650, 640, 0), (712, 664, 0), (782, 712, 0), (860, 740, 0), (955, 785, 0)), Q((600, 612, .050), (650, 640, .062), (712, 664, .076), (782, 712, .092), (860, 742, .110), (955, 785, .122))], "black", 3, 2, .003, out=(-1, 0, -1))
    # lamp between the two shells, copper lip under it
    c.sheet([Q((551, 561, 0), (557, 578, 0)), Q((552, 562, .028), (558, 579, .030)), Q((556, 566, .046), (563, 583, .049))], "tail", 4, 3, .004, out=(-1, 0, 0))
    c.sheet([Q((557, 578, 0), (560, 594, 0)), Q((563, 583, .049), (572, 606, .052))], "black", 3, 2, .004, out=(-1, 0, 0))
    lamp = Skin((556, 566, .047), (587, 579, .058), (603, 606, .058), (578, 613, .053))
    c.panel(lamp, [(555, 566), (572, 571), (588, 580), (586, 584), (570, 583), (561, 580)], "tail", thick=.004, lift=.001, r=2)
    c.panel(lamp, [(562, 583), (587, 586), (604, 607), (578, 613), (570, 604)], "lens", thick=.004, lift=.002, r=2)
    lip = Skin((559, 594, .044), (597, 612, .058), (635, 636, .062), (621, 647, .054), (560, 620, .040))
    c.panel(lip, [(560, 594), (566, 604), (577, 616), (597, 612), (635, 636), (621, 648), (590, 644), (560, 621), (558, 608)], "trim", thick=.006, r=3)
    c.sheet([Q((556, 592, 0), (557, 620, 0), (590, 645, 0)), Q((559, 594, .044), (560, 620, .040), (590, 644, .050))], "trim", 3, 2, .004, out=(-1, 0, 0))
    # plate holder with its little lamps
    c.sheet([Q((590, 640, 0), (575, 700, 0), (560, 750, 0)), Q((590, 640, .034), (575, 700, .030), (560, 750, .026))], "matte", 4, 2, .010, out=(-1, 0, .3))
    c.sheet([Q((690, 655, 0), (640, 690, 0), (605, 760, 0)), Q((690, 655, .050), (640, 690, .040), (605, 760, .030))], "matte", 4, 2, .008, out=(1, 0, -.6))
    c.panel(Skin((590, 645, .040), (700, 655, .058), (640, 695, .046), (560, 750, .030), (600, 762, .032)), [(588, 642), (640, 640), (712, 660), (660, 680), (640, 700), (605, 764), (556, 752), (572, 700)], "matte", thick=.006, r=5)
    c.sheet([Q((524, 690, 0), (506, 745, 0)), Q((524, 690, .092), (506, 745, .092))], "black", 2, 2, .004, out=(-1, 0, 0))
    c.pipe([P(588, 640, .040), P(562, 638, .085), P(545, 640, .105)], [.007, .009, .011], "matte", 9, 3, True, True)
    c.turn(P(545, 640, .105), (-1, 0, 0), [(0, .011), (.010, .011), (.012, .008), (.012, .001)], "metal", 12, True)
    c.turn(P(572, 660, 0), (-1, 0, 0), [(-.02, .014), (.012, .014), (.014, .012), (.014, .001)], "matte", 14)
    c.done(root, 30)

    # ---- fairing
    b = Part("Fairings", M)
    body = Skin((1165, 1020, .180), (1250, 960, .195), (1330, 905, .211), (1400, 850, .224), (1450, 800, .235), (1500, 750, .245), (1530, 710, .250), (1533, 690, .250), (1500, 655, .243), (1450, 635, .230), (1400, 622, .214), (1340, 612, .196), (1400, 594, .203), (1470, 575, .204), (1525, 562, .200), (1600, 532, .200), (1660, 497, .199), (1700, 455, .197), (1760, 500, .196), (1800, 570, .186), (1860, 625, .152),
                (1922, 680, .104), (1925, 695, .100), (1880, 700, .132), (1830, 705, .160), (1790, 725, .180), (1740, 770, .196), (1700, 830, .202), (1640, 900, .206), (1580, 960, .205), (1480, 988, .208), (1400, 1000, .206), (1300, 1030, .196), (1245, 1060, .184), (1600, 650, .258), (1700, 660, .238), (1650, 760, .240), (1550, 850, .231), (1450, 920, .220), (1600, 585, .232), (1700, 560, .226), (1800, 650, .188))
    b.panel(body, [(1340, 614), (1400, 594), (1470, 575), (1525, 562), (1600, 532), (1660, 497), (1702, 455), (1762, 500), (1772, 530), (1800, 566), (1860, 622), (1924, 680), (1928, 694), (1880, 700), (1832, 706), (1790, 726), (1740, 771), (1700, 830), (1640, 900), (1580, 960), (1560, 978), (1480, 988), (1400, 1000), (1340, 1014), (1300, 1030), (1245, 1060), (1165, 1033), (1168, 1016), (1250, 961), (1330, 906), (1400, 851), (1450, 801), (1500, 751), (1530, 712), (1534, 690), (1525, 671), (1500, 654), (1450, 634), (1400, 621)], "paint", thick=.007, r=6, bevel=.0024, step=28)
    b.panel(body, [(1275, 604), (1335, 580), (1400, 562), (1480, 552), (1530, 543), (1523, 557), (1470, 572), (1400, 591), (1340, 611), (1320, 607)], "paint", thick=.006, lift=-.002, r=4)
    rim = Skin((1523, 552, .197), (1600, 525, .197), (1660, 490, .196), (1696, 440, .197), (1694, 400, .203), (1686, 384, .206))
    b.panel(rim, [(1522, 557), (1532, 544), (1590, 522), (1640, 495), (1675, 463), (1691, 436), (1692, 412), (1684, 386), (1691, 386), (1702, 412), (1703, 440), (1690, 468), (1655, 501), (1600, 532), (1540, 556)], "matte", thick=.018, lift=.002, r=3, bevel=.002)
    # the hook of polished metal, the copper gills in it, the panel behind them
    outer = [(1337, 615), (1400, 621), (1450, 634), (1500, 654), (1526, 672), (1535, 690), (1530, 712), (1500, 751), (1450, 801), (1400, 851), (1330, 906), (1250, 961), (1170, 1018)]
    inner = [(1339, 619), (1392, 633), (1432, 645), (1480, 664), (1497, 678), (1502, 695), (1497, 712), (1474, 746), (1420, 803), (1360, 862), (1300, 908), (1240, 955), (1164, 1009)]
    wide = [-body(*q).y for q in outer]
    b.sheet([[P(*q, w + d) for q, w in zip(line, wide)] for line, d in ((outer, .000), (outer, .005), ([((x0 + x1) / 2, (y0 + y1) / 2) for (x0, y0), (x1, y1) in zip(outer, inner)], .008), (inner, .002), (inner, -.022))], "hook", 4, 3, 0)
    rear = Skin((1340, 620, .194), (1400, 636, .208), (1440, 650, .212), (1410, 710, .208), (1370, 775, .203), (1305, 885, .194), (1245, 950, .190), (1172, 1005, .186), (1140, 960, .186), (1108, 905, .186), (1135, 845, .184), (1165, 800, .184), (1260, 695, .188), (1300, 760, .202), (1220, 850, .195))
    b.panel(rear, [(1340, 620), (1398, 635), (1441, 650), (1410, 712), (1370, 777), (1320, 862), (1305, 886), (1304, 906), (1245, 951), (1172, 1006), (1140, 962), (1112, 928), (1108, 905), (1135, 845), (1165, 800), (1200, 758), (1260, 695), (1300, 655)], "paint", thick=.006, r=6, bevel=.0024, step=28)
    b.turn(rear(1342, 777), (.1, -1, 0), [(-.002, .017), (.001, .0165), (.001, .010)], "black", 20, True)
    b.turn(rear(1342, 777), (.1, -1, 0), [(0, .010), (.007, .0095), (.008, .006), (.004, .005), (.004, .001)], "alloy", 16, True)
    gill = Skin((1440, 650, .210), (1484, 664, .200), (1430, 760, .192), (1390, 820, .188), (1308, 907, .186), (1303, 885, .193), (1370, 775, .202), (1410, 710, .207))
    b.panel(gill, [(1440, 650), (1484, 664), (1466, 700), (1430, 762), (1390, 822), (1350, 872), (1322, 898), (1308, 908), (1302, 900), (1303, 885), (1320, 862), (1370, 776), (1410, 711)], "trim", thick=.008, r=5, bevel=.003)
    b.panel(flat(.176), [(1400, 640), (1520, 660), (1520, 720), (1440, 810), (1320, 910), (1290, 900)], "black", thick=0, step=40)
    for (ax_, ay), (bx, by), (cx, cy), (dx, dy) in (((1427, 694), (1482, 699), (1494, 722), (1480, 742)), ((1392, 758), (1436, 760), (1452, 777), (1434, 795)), ((1353, 822), (1386, 823), (1398, 838), (1378, 853))):
        b.sheet([Q((ax_, ay, .207), (bx, by, .222), (cx, cy, .236)), Q((ax_ + 8, ay + 4, .200), ((ax_ + dx) / 2 + 8, (ay + dy) / 2, .196), (dx, dy, .206))], "trim", 4, 2, .003, out=(0, -.4, 1))
    # belly
    belly = Skin((1165, 1032, .180), (1245, 1058, .184), (1325, 1085, .186), (1400, 1022, .200), (1440, 1002, .204), (1562, 985, .203), (1532, 1040, .196), (1535, 1110, .186), (1585, 1205, .140), (1465, 1210, .125), (1390, 1170, .138), (1300, 1155, .146), (1200, 1148, .155), (1130, 1120, .165), (1055, 1090, .166), (1450, 1090, .190), (1250, 1100, .176))
    b.panel(belly, [(1160, 1034), (1200, 1043), (1245, 1057), (1298, 1068), (1326, 1086), (1365, 1052), (1400, 1024), (1440, 1003), (1500, 994), (1562, 985), (1536, 1030), (1530, 1070), (1535, 1110), (1560, 1160), (1586, 1205), (1560, 1210), (1465, 1210), (1440, 1196), (1390, 1171), (1300, 1156), (1200, 1149), (1130, 1121), (1054, 1091), (1100, 1086), (1136, 1070), (1154, 1048)], "satin", thick=.006, r=6, bevel=.0022, step=28)
    b.panel(belly, [(1285, 1080), (1298, 1070), (1326, 1086), (1308, 1106), (1290, 1106)], "carbon", thick=0, lift=.001, r=3)
    b.panel(flat(.165), [(1240, 1050), (1400, 995), (1450, 995), (1330, 1095)], "black", thick=0, step=40)
    b.pipe([belly(x0, y0) + Vector((0, -.0005, 0)) for x0, y0 in ((1440, 1016), (1420, 1060), (1424, 1110), (1440, 1150))], .0012, "black", 5, 4, True)
    grille = Skin((1562, 980, .203), (1626, 973, .190), (1611, 1100, .180), (1535, 1110, .186), (1530, 1050, .195))
    b.panel(grille, [(1562, 982), (1590, 975), (1627, 973), (1621, 990), (1613, 1040), (1612, 1101), (1535, 1111), (1530, 1068), (1535, 1031)], "mesh", thick=0, lift=-.003, r=3)
    b.pipe([grille(x0, y0) for x0, y0 in ((1562, 982), (1535, 1031), (1530, 1068), (1535, 1111))], .003, "matte", 6, 3, True)
    b.panel(Skin((1536, 1112, .186), (1612, 1102, .178), (1630, 1196, .120), (1585, 1205, .138)), [(1536, 1112), (1612, 1102), (1616, 1142), (1631, 1196), (1586, 1206), (1560, 1160)], "matte", thick=.005, r=3)
    b.sheet([Q((1200, 1149, .153), (1300, 1156, .144), (1390, 1171, .136), (1465, 1210, .123), (1586, 1206, .136)), Q((1200, 1149, 0), (1300, 1156, 0), (1390, 1171, 0), (1465, 1210, 0), (1586, 1206, 0))], "satin", 3, 3, .004, out=(0, 0, -1))
    # own falcon, brushed in copper where the reference has its maker's sign
    mark = lambda q: b.panel(body, q, "crest", thick=0, lift=.0009, r=1.5, step=14)
    mark([(1742, 748), (1728, 731), (1704, 722), (1678, 726), (1656, 742), (1632, 772), (1594, 812), (1548, 850), (1494, 886), (1434, 920), (1500, 906), (1562, 882), (1618, 846), (1662, 803), (1690, 772), (1706, 757), (1726, 756)])
    mark([(1668, 726), (1660, 696), (1640, 664), (1610, 636), (1572, 616), (1604, 652), (1624, 688), (1634, 722), (1640, 748)])
    mark([(1630, 762), (1620, 726), (1600, 692), (1574, 664), (1546, 648), (1572, 684), (1588, 720), (1596, 760), (1600, 792)])
    mark([(1590, 802), (1584, 768), (1568, 738), (1546, 714), (1552, 752), (1552, 790), (1546, 838)])
    mark([(1536, 846), (1536, 812), (1524, 782), (1508, 768), (1508, 806), (1496, 846), (1476, 884)])
    mark([(1674, 806), (1690, 822), (1682, 842), (1656, 868), (1662, 842), (1654, 826)])
    mark([(1640, 838), (1650, 858), (1636, 882), (1602, 908), (1614, 880), (1610, 860)])
    # front mudguard: long beak, deep sides that run down to the axle
    back_ = [(F + .324 * math.sin(k), RF + .324 * math.cos(k)) for k in (-.50, -.12)]
    b.sheet([[Vector((X, 0, Z)) for X, Z in back_] + Q((1965, 762, 0), (2010, 780, 0), (2055, 809, 0), (2100, 855, 0), (2140, 900, 0), (2166, 930, 0)),
             [Vector((X, -.048, Z - .004)) for X, Z in back_] + Q((1946, 775, .048), (1992, 791, .050), (2038, 819, .050), (2084, 863, .044), (2130, 904, .030), (2165, 931, .006)),
             [Vector((X, -.082, Z - .030)) for X, Z in back_] + Q((1930, 815, .080), (1974, 822, .081), (2020, 846, .078), (2070, 882, .066), (2120, 914, .044), (2163, 932, .010)),
             [Vector((X, -.090, Z - .070)) for X, Z in back_] + Q((1905, 890, .092), (1955, 895, .091), (2005, 901, .086), (2062, 905, .072), (2118, 924, .046), (2161, 933, .011))], "paint", 4, 4, .004, back="black", out=up)
    leg = Skin((1790, 832, .104), (1845, 803, .102), (1930, 826, .092), (1960, 852, .092), (2000, 903, .090), (1925, 962, .102), (1896, 1062, .106), (1840, 1048, .116), (1805, 1040, .118), (1780, 970, .118), (1812, 930, .120), (1860, 930, .121))
    b.panel(leg, [(1789, 833), (1845, 803), (1888, 807), (1932, 828), (1960, 852), (2002, 903), (1955, 926), (1925, 962), (1908, 1002), (1896, 1063), (1842, 1049), (1806, 1040), (1801, 1002), (1779, 970), (1804, 962), (1812, 930), (1796, 872)], "paint", thick=.006, r=6, bevel=.0022)
    b.panel(leg, [(1868, 912), (1884, 876), (1905, 862), (1949, 854), (1942, 868), (1904, 890)], "black", thick=0, lift=.0008, r=3)
    b.pipe([leg(x0, y0) + Vector((0, -.001, 0)) for x0, y0 in ((1846, 931), (1868, 914), (1905, 892), (1950, 866))], .0022, "metal", 6, 4, True)
    b.pipe([leg(x0, y0) + Vector((0, -.001, 0)) for x0, y0 in ((1842, 962), (1870, 970), (1908, 1002))], .0020, "metal", 6, 4, True)
    b.word(b.tree(), "JUNOON", 1822, 892, 9, 0, "metal", .001, math.radians(-72))
    for q in ((1833, 954), (1852, 1012)):
        c = leg(*q)
        b.turn(c, (0, -1, 0), [(0, .014), (.0015, .0135), (.0015, .008)], "black", 18, True)
        b.turn(c, (0, -1, 0), [(.001, .008), (.006, .0075), (.006, .004), (.002, .003), (.002, .001)], "alloy", 14, True)
    fork(b, P(1570, 372, .104), "gold", "matte", .225)
    b.slab(L(.118, (1772, 992), (1822, 966), (1838, 1030), (1858, 1062), (1846, 1104), (1816, 1112), (1806, 1060)), .030, "matte", .006)
    b.pipe([P(1738, 1000, .104), P(1765, 1005, .106), P(1812, 1055, .108)], .0110, "matte", 10, 3, True, True)
    b.pipe([P(1715, 1100, .102), P(1765, 1100, .106), P(1820, 1092, .108)], .0115, "matte", 10, 3, True, True)
    b.slab(L(.124, (1712, 976), (1742, 972), (1756, 990), (1752, 1012), (1740, 1030), (1744, 1050), (1738, 1068), (1728, 1100), (1694, 1098), (1690, 1070), (1702, 1040), (1706, 1004)), .050, "black", .010)
    b.word(b.tree(), "JUNOON", 1722, 1036, 12, 0, "white", .001, math.radians(78))
    b.slab(L(.134, (1714, 962), (1746, 951), (1766, 1014), (1742, 1027)), .007, "amber", .002)
    for q in ((1684, 1000, .112), (1688, 1094, .112)):
        b.turn(P(*q), (0, -1, 0), [(-.02, .010), (.004, .010), (.006, .008), (.006, .001)], "alloy", 12, True)
    b.pipe([P(1676, 850, .12), P(1692, 890, .115), P(1698, 940, .110), P(1690, 985, .110)], .0045, "metal", 7, 4, True)
    # mirrors: big pods on a stalk
    glass = P(1588, 345, .42)
    tip = P(1726, 362, .365)
    outline = ((-1, -.10), (-.86, .62), (-.45, .98), (.25, 1), (.85, .78), (1, .10), (.80, -.74), (.1, -1), (-.62, -.92), (-.93, -.55))
    rings = []
    for k, size in ((0, 1.0), (.05, 1.05), (.25, 1.02), (.50, .80), (.75, .48), (.95, .16), (1, .03)):
        q = glass.lerp(tip, k)
        rings.append([q + Vector((-.018 * max(0, yy) * (k < .1), yy * .062 * size, zz * .040 * size)) for yy, zz in outline])
    b.both([r + r[:1] for r in rings], "paint")
    b.both([[glass + Vector((.0015 - .018 * max(0, yy), yy * .057, zz * .036)) for yy, zz in outline[:6]], [glass + Vector((.0015 - .018 * max(0, yy), yy * .057, zz * .036)) for yy, zz in (outline[0], *outline[:5:-1], outline[5])]], "mirror")
    b.pipe([P(1700, 366, .372), P(1742, 384, .310), P(1778, 406, .240), P(1808, 430, .180)], [.011, .013, .016, .020], "paint", 10, 5, True, flat=.6)
    b.panel(Skin((1753, 390, .182), (1805, 400, .160), (1827, 436, .150), (1800, 440, .168), (1765, 420, .185)), [(1752, 388), (1766, 398), (1802, 400), (1828, 434), (1822, 440), (1786, 438), (1762, 416)], "matte", thick=.004, lift=.005, r=4)
    b.done(root, 30)

    # ---- nose: stacked lamp under glass, copper cheeks, intake
    n = Part("Cowl", M)
    nose = Skin((1580, 330, .215), (1620, 303, .194), (1700, 342, .172), (1780, 386, .150), (1850, 430, .120), (1897, 463, .092), (1930, 520, .088), (1950, 556, .083), (1977, 593, .075), (1900, 551, .135), (1840, 527, .168), (1800, 503, .183), (1745, 480, .195), (1701, 455, .197), (1700, 410, .203), (1685, 385, .207), (1610, 347, .215), (1755, 425, .182), (1850, 482, .138))
    n.panel(nose, [(1578, 329), (1600, 314), (1622, 303), (1700, 341), (1780, 386), (1850, 430), (1897, 463), (1930, 520), (1950, 556), (1977, 593), (1950, 580), (1900, 550), (1840, 526), (1800, 502), (1745, 480), (1701, 456), (1704, 440), (1702, 411), (1690, 386), (1660, 366), (1610, 347)], "paint", thick=.006, r=4, bevel=.0022, step=26)
    face = Skin((1897, 463, .092), (1940, 476, .052), (2000, 487, 0), (1930, 520, .088), (2030, 550, 0), (1950, 556, .083), (1977, 593, .075), (2055, 610, 0), (2012, 645, .044), (2036, 665, .020), (2066, 670, 0), (2058, 677, 0), (1980, 540, .050), (2010, 600, .044))
    unit = [(1897, 463), (1940, 476), (2000, 487), (2030, 550), (2055, 610), (2066, 660), (2058, 677), (2036, 666), (2012, 646), (1977, 593), (1950, 556), (1930, 520)]
    n.panel(face, unit, "black", thick=0, lift=-.016, r=2)
    for q, m in (([(1903, 471), (1936, 481), (1932, 514), (1918, 500)], "glow"), ([(1950, 484), (1980, 490), (2003, 529), (1994, 531), (1958, 518)], "glow"), ([(1929, 520), (1996, 533), (2010, 550), (1986, 543), (1938, 533)], "face"), ([(1944, 545), (1976, 545), (1980, 576), (1966, 577)], "glow"),
                 ([(1976, 583), (2028, 591), (2031, 597), (1984, 593)], "face"), ([(2004, 632), (2034, 640), (2044, 664), (2030, 658)], "glow")):
        n.panel(face, q, m, thick=.004, lift=-.004, r=2, step=14)
    for q, rad in (((1950, 507), .021), ((1991, 562), .016), ((2014, 620), .021)):
        n.turn(face(*q) + Vector((-.006, 0, 0)), (.75, -.62, .2), [(-.02, .001), (-.002, rad), (.004, rad), (.004, rad * .86), (.001, rad * .76), (.006, rad * .5), (.008, .001)], "lens", 20, True)
    n.pipe([face(x0, y0) for x0, y0 in ((1897, 463), (1930, 520), (1950, 556), (1977, 593), (2012, 646), (2036, 666), (2057, 677))], .0022, "face", 6, 4, True)
    n.pipe([face(x0, y0) + Vector((-.004, -.012, 0)) for x0, y0 in ((2030, 572), (2046, 612), (2054, 652))], .0025, "drl", 6, 4, True)
    cheek = Skin((1838, 527, .170), (1825, 545, .168), (1900, 550, .137), (1977, 593, .078), (1927, 636, .106), (1990, 671, .062), (2050, 702, .008), (2068, 680, 0), (2036, 665, .022), (1870, 572, .152), (1900, 602, .128), (2066, 655, 0), (2062, 697, 0), (2012, 646, .046))
    n.panel(cheek, [(1840, 527), (1900, 551), (1977, 594), (2012, 646), (2036, 666), (2057, 678), (2065, 655), (2069, 680), (2063, 697), (2050, 703), (1990, 672), (1927, 637), (1900, 603), (1870, 573), (1826, 546)], "trim", thick=.012, lift=.003, r=3, bevel=.0026)
    inlet = Skin((1822, 547, .170), (1870, 573, .150), (1900, 603, .126), (1927, 637, .104), (1886, 636, .137))
    n.panel(inlet, [(1818, 542), (1840, 548), (1870, 570), (1902, 600), (1930, 638), (1890, 646), (1882, 632)], "black", thick=0, lift=-.012, r=2)
    winker = Skin((1748, 484, .196), (1800, 503, .184), (1840, 527, .170), (1825, 546, .170), (1886, 634, .138), (1788, 555, .188), (1770, 520, .194))
    n.panel(winker, [(1749, 484), (1800, 503), (1840, 527), (1826, 546), (1808, 530)], "glow", thick=.005, lift=.002, r=2, step=12)
    n.panel(winker, [(1749, 484), (1808, 530), (1826, 546), (1852, 586), (1887, 635), (1880, 637), (1832, 594), (1788, 556), (1770, 522)], "acrylic", thick=.005, lift=.002, r=2, step=14)
    n.pipe([winker(x0, y0) + Vector((0, -.004, 0)) for x0, y0 in ((1800, 516), (1840, 570), (1887, 635))], .0018, "face", 6, 4, True)
    under = Skin((1886, 640, .138), (1927, 637, .110), (1990, 672, .066), (2050, 703, 0), (2012, 713, 0), (1985, 713, .036), (1925, 696, .104), (1950, 675, .098))
    n.panel(under, [(1888, 641), (1927, 637), (1990, 672), (2050, 703), (2035, 709), (2012, 714), (1985, 713), (1926, 696), (1922, 680)], "paint", thick=.005, r=3)
    n.panel(Skin((1790, 724, .180), (1880, 700, .134), (1925, 695, .102), (1985, 712, .036), (2015, 713, 0), (1965, 768, 0), (1900, 772, .06), (1800, 765, .13)), [(1788, 726), (1832, 706), (1880, 700), (1926, 695), (1985, 712), (2015, 713), (1990, 742), (1965, 768), (1900, 772), (1800, 768), (1760, 756)], "black", thick=.004, r=3)
    visor = Skin((1800, 360, .040), (1930, 412, .012), (2000, 487, 0), (1940, 476, .052), (1897, 463, .092), (1860, 432, .114), (1805, 385, .125), (1850, 390, .070), (1940, 425, 0))
    n.panel(visor, [(1838, 400), (1880, 400), (1938, 422), (1970, 454), (2000, 487), (1940, 476), (1897, 463), (1862, 434)], "black", thick=0, lift=-.004, r=3)
    n.word(n.tree(), "JUNOON", 1938, 452, 11, .30, "white", .0060)
    n.sheet([Q((1560, 335, .185), (1615, 345, .176), (1705, 380, .155), (1795, 430, .115)), Q((1580, 420, .180), (1640, 440, .180), (1720, 470, .170), (1810, 490, .120))], "black", 4, 3, .003)
    n.done(root, 30)

    v = Part("Windscreen", M)
    edge = Q((1585, 257, .150), (1690, 308, .150), (1790, 368, .135), (1896, 461, .090))
    v.sheet([Q((1655, 202, 0), (1755, 250, 0), (1880, 356, 0), (2000, 487, 0)), Q((1642, 205, .045), (1738, 254, .044), (1862, 360, .036), (1982, 484, .020)), Q((1610, 228, .105), (1710, 276, .105), (1825, 362, .090), (1938, 473, .056)), edge], "acrylic", 6, 5, 0, out=(.5, -.3, 1))
    v.sheet([edge, Q((1622, 303, .194), (1705, 342, .172), (1800, 397, .144), (1897, 463, .092))], "acrylic", 6, 2, 0, out=up)
    v.sheet([Q((1585, 257, .150), (1600, 280, .172), (1622, 303, .194)), Q((1540, 268, .205), (1546, 292, .220), (1578, 329, .216))], "acrylic", 5, 3, 0, out=up)
    v.pipe(curve(Q((1655, 202, 0), (1642, 205, .045), (1610, 228, .105), (1585, 257, .150), (1540, 268, .205), (1546, 292, .220), (1578, 329, .216)), 5), .002, "black", 6, 1, True)
    v.done(root, 60)


BIKES = {"h2r": (h2r, {}),
         "panigale": (panigale, dict(paint=("Mat_Paint", (.44, .004, .006), .16, .10), tank=("Tank alloy", (.52, .53, .54), .34, .95), trim=("Race trim", (.55, .012, .01), .3, .2)), .75, .5),
         "s1000rr": (s1000rr, dict(paint=("Mat_Paint", (.76, .76, .76), .17, .0), trim=("Race trim", (.02, .20, .60), .25, .3), sky=("Sky blue", (.035, .27, .62), .2), navy=("Navy", (.012, .028, .17), .2), red=("Red", (.56, .015, .012), .2, .05),
                                   brake=("Caliper blue", (.012, .085, .42), .25, .7), bronze=("Titanium box", (.30, .255, .205), .34, .9), cover=("Engine cover", (.33, .33, .32), .42, .65)), .75, .3),
         "hayabusa": (hayabusa, dict(paint=("Mat_Paint", (.034, .036, .043), .19, .45), satin=("Mat_PaintBelly", (.022, .024, .029), .34, .35), acrylic=("Optical acrylic", (.20, .23, .26), .05), matte=("Satin black", (.024, .026, .030), .42, .20), trim=("Race trim", (.56, .235, .065), .27, .45), copper2=("Copper shade", (.30, .115, .03), .35, .45), crest=("Crest", (.36, .185, .062), .42, .35),
                                     hook=("Polished", (.68, .69, .71), .26, .80), glow=("Reflector", (.70, .74, .78), .16, .55), gold=("Fork gold", (.46, .30, .055), .22, .9), bronze=("Collector", (.27, .19, .125), .34, .9), amber=("Amber", (.66, .22, .02), .2), cover=("Engine cover", (.115, .115, .115), .45, .6)), .8, 0)}


def build(code, root):
    make, *look = BIKES[code]
    make(materials(code, *look), root)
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
