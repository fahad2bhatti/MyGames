# SEHRABAD, the walled town of the desert map. Used by desert.py only, which hands over its helpers with use().
# Streets, plots and lamps are worked out first (the ground needs them), then everything is built in game space.
# "Adobe" vertices carry UV = (light, smooth): light > 0 a window or bulb that shines at night, < 0 lamp light that falls
# on the wall; smooth 1 = wood or metal, without the plaster's patches.
import math
import numpy as np
from mathutils import Matrix

G = {}                       # desert.py's names
Y = 9.0                      # height of the town
MID = (-640.0, 100.0, 212.0, 180.0)  # the wall: middle and half sizes
CHOWK = (-600.0, 90.0, 25.0)
FORT = (-345.0, 92.0, 36.0, 5.0)     # x, z, radius of its wall, height of its mound
HUTS = (-600.0, -138.0, 38.0)
MOSQUE = (-649.0, 50.0, 40.0, 36.0)  # x, z, wide, deep: faces the bazaar
PAVED, LANE = 4.5, 3.2       # half widths
LIFT = 0.06                  # the town's floor over the heightfield, the paving is as much again higher

MUD = np.array([0.47, 0.27, 0.135])
WALLS = [MUD, MUD * 1.15, np.array([0.60, 0.40, 0.235]), np.array([0.68, 0.55, 0.39]), np.array([0.74, 0.68, 0.57]), np.array([0.60, 0.29, 0.18]),
         np.array([0.62, 0.38, 0.13]), np.array([0.27, 0.42, 0.52]), MUD * 0.9, np.array([0.56, 0.36, 0.21])]
TRIMS = [np.array(c) for c in ((0.04, 0.27, 0.29), (0.05, 0.13, 0.36), (0.06, 0.22, 0.09), (0.17, 0.075, 0.03), (0.38, 0.06, 0.03), (0.13, 0.06, 0.03))]
CLOTHS = [np.array(c) for c in ((0.62, 0.10, 0.05), (0.70, 0.36, 0.05), (0.05, 0.32, 0.34), (0.66, 0.55, 0.38), (0.45, 0.06, 0.20), (0.10, 0.18, 0.42))]
WOOD = np.array([0.15, 0.07, 0.03])
LIME = np.array([0.76, 0.70, 0.60])
DARK = np.array([0.018, 0.013, 0.010])
rng = np.random.default_rng(77)

STREETS = []  # [half width, points (x, z), heights or None = on the town's floor]
BOXES = []    # what a car cannot pass: x, foot, z, yaw, wide, high, deep
LAMPS = []    # x, y, z: light falls from here
GLOW = []     # those of them that are lanterns
SIGNS = []    # text, x, y, z, yaw, height of the letters
FOLK = []     # who stands or sits: kind, x, y, z, yaw, size
WALKS = []    # ways of those who walk: points 4 m apart
deco = np.random.default_rng(11)  # for the details, so that they never move a house
OUT = {}      # (layer, square) -> Bits


def use(names):
    global G
    G = names


def smooth(a, b, x):
    return G["smooth"](a, b, x)


# ---------------- Plan ----------------
def curve(points, step=2.0):  # through all points, evenly spaced
    p = np.array(points, float)
    p = np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(p) - 2):
        a, b, c, d = p[i - 1:i + 3]
        for t in np.linspace(0, 1, 60, endpoint=False):
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    q = np.vstack([out, p[-2]])
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(q, axis=0).T))])
    at = np.linspace(0, s[-1], int(round(s[-1] / step)) + 1)
    return np.stack([np.interp(at, s, q[:, 0]), np.interp(at, s, q[:, 1])], 1)


def tangents(p):
    t = np.gradient(p, axis=0)
    return t / np.hypot(*t.T)[:, None]


def plan():
    line, ring_y = G["LINE"], G["ROAD_Y"]
    kx, kz, kr = CHOWK

    def junction(x, z, towards):  # the ring's sample next to a point, and a point off its edge on the town's side
        i = int(np.hypot(line[:, 0] - x, line[:, 1] - z).argmin())
        side = G["LEFT"][i] * np.sign(G["LEFT"][i] @ (np.array(towards) - line[i]))
        return i, line[i] + side * 5.7, line[i] + side * 34

    i, a, b = junction(-985, 60, MID[:2])
    west = curve([a, b, (-905, 74), (-852, 78), (-780, 80), (-700, 72), (kx - kr + 3, 86)])
    j, c, d = junction(-690, 831, MID[:2])
    south = curve([c, d, (-672, 690), (-650, 540), (-612, 400), (-602, 320), (-598, 262), (-608, 185), (kx - 2, kz + kr - 3)])
    for p, k in ((west, i), (south, j)):  # from the ring's height to the town's
        out = np.cumsum(np.concatenate([[0], np.hypot(*np.diff(p, axis=0).T)]))
        end = out[int(np.argmax(town(p[:, 0], p[:, 1]) > 0.98))]
        STREETS.append([PAVED, p, ring_y[k] + (Y - ring_y[k]) * smooth(0, end, out)])
    STREETS.append([PAVED, curve([(kx + kr - 3, 88), (-520, 96), (-450, 86), (-405, 90), (FORT[0] - 8, FORT[1])]), None])
    for pts in ([(-786, 80), (-785, 15), (-735, -28), (-640, -42), (-560, -36), (-496, -22), (-456, 24), (-446, 86)],
                [(-780, 80), (-786, 155), (-754, 218), (-686, 246), (-600, 246), (-520, 236), (-462, 200), (-444, 150), (-446, 86)],
                [(kx, kz - kr + 3), (-606, 10), (-600, -40), (-598, -98)],
                [(-700, 72), (-694, 20), (-690, -36)], [(-694, 73), (-698, 150), (-684, 245)],
                [(-522, 95), (-526, 30), (-520, -32)], [(-520, 96), (-512, 170), (-524, 237)],
                [(-694, 18), (-606, 10), (-526, 30)], [(-742, 77), (-740, 150), (-722, 230)], [(-742, 77), (-744, 25), (-737, -27)], [(-482, 91), (-484, 160), (-492, 220)], [(-698, 150), (-607, 164), (-512, 170)]):
        STREETS.append([LANE, curve(pts), None])


def shell(x, z):  # 1 on the town's wall, less inside
    return ((np.abs(x - MID[0]) / MID[2]) ** 2.4 + (np.abs(z - MID[1]) / MID[3]) ** 2.4) ** (1 / 2.4)


def town(x, z):  # 1 where the land is the town's, 0 in the desert
    a = 1 - smooth(1.06, 1.34, shell(x, z))
    b = 1 - smooth(98, 165, np.hypot(x - FORT[0], z - FORT[1]))
    c = 1 - smooth(HUTS[2] + 6, HUTS[2] + 70, np.hypot(x - HUTS[0], z - HUTS[1]))
    return np.maximum(np.maximum(a, b), c)


def street(x, z, only=None):  # m to the edge of the nearest street (< 0 on it), and that street's height
    x, z = np.ravel(x).astype(float), np.ravel(z).astype(float)
    best, high = np.full(len(x), 1e9), np.full(len(x), Y)
    for half, p, y in STREETS:
        if only and y is None:
            continue
        for k in range(0, len(x), 4000):
            q = (x[k:k + 4000, None] - p[None, :, 0]) ** 2 + (z[k:k + 4000, None] - p[None, :, 1]) ** 2
            i = q.argmin(1)
            d = np.sqrt(q[np.arange(len(i)), i]) - half
            near = d < best[k:k + 4000]
            best[k:k + 4000] = np.where(near, d, best[k:k + 4000])
            if y is not None:
                high[k:k + 4000] = np.where(near, y[i], high[k:k + 4000])
    if not only:
        d = np.hypot(x - CHOWK[0], z - CHOWK[1]) - CHOWK[2]
        best = np.minimum(best, d)
    return best, high


def cut(x, z, h, d):  # the ground with the town's plain and its two roads; d = m to the ring road
    t = town(x, z) * smooth(24, 52, d)
    mound = FORT[3] * (1 - smooth(FORT[2] + 5, 92, np.hypot(x - FORT[0], z - FORT[1])))
    h = h * (1 - t) + (Y + mound) * t
    e, y = street(x, z, True)
    side = np.maximum(smooth(5, 30, e), 1 - smooth(9, 20, d))
    side = np.maximum(side, smooth(0.9, 1.0, t))
    return (y - 0.25) * (1 - side) + h * side


def floor(x, z):
    return G["solid"](x, z) + LIFT


def lamplight(v):
    v = np.asarray(v, float)
    out = np.zeros(len(v))
    for l in LAMPS:
        out += np.exp(-((v - np.array(l)) ** 2).sum(1) / 34.0)
    return np.clip(out, 0, 1)


# ---------------- Pieces ----------------
class Bits:
    def __init__(self):
        self.v, self.f, self.c, self.uv = [], [], [], []

    def add(self, v, f, c, uv=(0, 0)):
        k = len(self.v)
        self.v += [tuple(p) for p in v]
        self.f += [tuple(i + k for i in t) for t in f]
        self.c += [tuple(c)] * len(v) if np.ndim(c) == 1 else [tuple(q) for q in c]
        self.uv += [tuple(uv)] * len(v) if np.ndim(uv) == 1 else [tuple(q) for q in uv]


class At:
    """A place with a direction: +z is the front, x to the side, y up from the floor there."""
    def __init__(self, x, z, yaw, y=None):
        self.x, self.z, self.yaw = float(x), float(z), float(yaw)
        self.y = float(floor(x, z)) if y is None else float(y)
        self.s, self.c = math.sin(yaw), math.cos(yaw)
        self.square = (int((x + 1050) // 105), int((z + 1050) // 105))

    def p(self, x, y, z):
        return (self.x + x * self.c + z * self.s, self.y + y, self.z - x * self.s + z * self.c)

    def on(self, layer):
        return OUT.setdefault((layer,) + self.square, Bits())

    def sheet(self, a, b, c, d, col, nu=1, nv=1, uv=(0, 0), layer="Town", top=None):  # corners anticlockwise from its front, a-b the foot
        a, b, c, d = (np.array(q, float) for q in (a, b, c, d))
        v, k = [], []
        for j in range(nv + 1):
            for i in range(nu + 1):
                s, t = i / nu, j / nv
                v.append(self.p(*((a * (1 - s) + b * s) * (1 - t) + (d * (1 - s) + c * s) * t)))
                k.append(col if top is None else col * (1 - t) + top * t)
        w = nu + 1
        self.on(layer).add(v, [(j * w + i, j * w + i + 1, (j + 1) * w + i + 1, (j + 1) * w + i) for j in range(nv) for i in range(nu)], k, uv)

    def box(self, x, y, z, sx, sy, sz, col, uv=(0, 1), layer="Bits", lean=0.0, skip="b", step=99.0):
        """x, z: middle, y: foot. lean: m that each side draws in towards the top. skip: faces nobody sees (b bottom, k back, t top)."""
        a, b, h, l = sx / 2, sz / 2, y + sy, lean
        nx, ny, nz = (max(1, math.ceil(s / step)) for s in (sx, sy, sz))
        self.sheet((x - a, y, z + b), (x + a, y, z + b), (x + a - l, h, z + b - l), (x - a + l, h, z + b - l), col, nx, ny, uv, layer)
        if "k" not in skip:
            self.sheet((x + a, y, z - b), (x - a, y, z - b), (x - a + l, h, z - b + l), (x + a - l, h, z - b + l), col, nx, ny, uv, layer)
        self.sheet((x + a, y, z + b), (x + a, y, z - b), (x + a - l, h, z - b + l), (x + a - l, h, z + b - l), col, nz, ny, uv, layer)
        self.sheet((x - a, y, z - b), (x - a, y, z + b), (x - a + l, h, z + b - l), (x - a + l, h, z - b + l), col, nz, ny, uv, layer)
        if "t" not in skip:
            self.sheet((x - a + l, h, z + b - l), (x + a - l, h, z + b - l), (x + a - l, h, z - b + l), (x - a + l, h, z - b + l), col, nx, nz, uv, layer)
        if "b" not in skip:
            self.sheet((x - a, y, z - b), (x + a, y, z - b), (x + a, y, z + b), (x - a, y, z + b), col, 1, 1, uv, layer)

    def lathe(self, x, z, profile, col, seg=14, uv=(0, 0), layer="Town"):  # profile: (radius, height) from the foot up
        if layer == "Town" and np.ndim(col) == 1:  # rings close to the ends, or the dark of a corner runs over the whole length
            full = [profile[0]]
            for (r0, y0), (r1, y1) in zip(profile, profile[1:]):
                full += [(r0 + (r1 - r0) * t, y0 + (y1 - y0) * t) for t in ((0.6 / (y1 - y0), 1 - 0.6 / (y1 - y0)) if y1 - y0 > 2 else ())] + [(r1, y1)]
            profile = full
        v = [self.p(x + r * math.sin(2 * math.pi * s / seg), y, z + r * math.cos(2 * math.pi * s / seg)) for r, y in profile for s in range(seg)]
        c = np.repeat(np.asarray(col, float), seg, 0) if np.ndim(col) == 2 else col
        self.on(layer).add(v, [(k * seg + s, k * seg + (s + 1) % seg, (k + 1) * seg + (s + 1) % seg, (k + 1) * seg + s)
                               for k in range(len(profile) - 1) for s in range(seg)], c, uv)

    def arch(self, x, y, z, w, h, col, uv=(0, 1), layer="Bits", point=0.25):  # a flat pointed arch facing the front
        spring = h - w * (0.5 + point)
        side = [(w / 2 * math.cos(a), spring + (h - spring) * math.sin(a) ** 0.85) for a in np.linspace(0, math.pi, 9)]
        ring = [(-w / 2, 0), (w / 2, 0)] + side
        self.on(layer).add([self.p(x + q[0], y + q[1], z) for q in ring], [tuple(range(len(ring)))], col, uv)

    def block(self, x, z, w, h, d, y=-0.5):
        q = self.p(x, y, z)
        BOXES.append((q[0], q[1], q[2], self.yaw, w, h, d))

    def dome(self, x, y, z, r, col, seg=18, tip=0.9, layer="Town"):
        prof = [(r * 0.96, y), (r * 1.03, y + r * 0.18), (r * 1.0, y + r * 0.42), (r * 0.86, y + r * 0.70), (r * 0.60, y + r * 0.95), (r * 0.28, y + r * 1.13), (0.05, y + r * 1.24)]
        self.lathe(x, z, prof, col, seg, layer=layer)
        self.lathe(x, z, [(0.05, y + r * 1.2), (0.10, y + r * 1.24 + 0.2 * tip), (0.03, y + r * 1.24 + 0.4 * tip), (0.01, y + r * 1.24 + tip)], np.array([0.62, 0.42, 0.10]), 6, (0, 1), "Bits")


def prop(kind, x, z, yaw=None, size=1.0, y=None):
    G["PROPS"].append((kind, float(x), float(floor(x, z)) if y is None else y, float(z), float(rng.uniform(0, 6.283)) if yaw is None else float(yaw), float(size)))


# ---------------- Houses ----------------
def window(a, x, y, z, trim, side=0, w=0.8, h=1.1):  # on the front; side: another place, already turned
    lit = float(rng.choice([0, 0, 0.55, 0.8, 1.0]))
    a.box(x, y - 0.12, z + 0.04, w + 0.34, 0.12, 0.22, LIME * 0.9, skip="bk")
    a.box(x, y + h, z + 0.05, w + 0.30, 0.10, 0.26, trim, skip="k")
    a.sheet((x - w / 2, y, z + 0.03), (x + w / 2, y, z + 0.03), (x + w / 2, y + h, z + 0.03), (x - w / 2, y + h, z + 0.03), DARK, 1, 1, (lit, 1), "Town")
    if rng.random() < 0.7:  # shutters stand open
        for s in (-1, 1):
            a.box(x + s * (w / 2 + 0.22), y, z + 0.05, 0.42, h, 0.06, trim, skip="bkt")
    else:
        for k in (-0.2, 0.0, 0.2):
            a.box(x + k, y, z + 0.04, 0.035, h, 0.035, trim, skip="bkt")


def house(a, w, d, floors, shop=False):
    wall = WALLS[rng.integers(len(WALLS))] * rng.uniform(0.88, 1.1)
    trim = TRIMS[rng.integers(len(TRIMS))]
    h = floors * 3.1 + rng.uniform(-0.2, 0.35)
    rim, x0, z0, l = h + rng.uniform(0.45, 0.85), w / 2, d / 2, 0.02 * h
    nu, nd = math.ceil(w / 2.6), math.ceil(d / 2.6)
    belt = 0.0
    if rng.random() < 0.45:  # a painted foot
        belt = 0.75
        a.box(0, 0, 0, w + 0.02, belt, d + 0.02, trim * 0.7 + wall * 0.3, (0, 0), "Town", skip="bt", step=2.6)
    x1, z1 = x0 - l, z0 - l
    c = [((-x0, z0), (x0, z0), (x1, z1), (-x1, z1), nu), ((x0, z0), (x0, -z0), (x1, -z1), (x1, z1), nd),
         ((x0, -z0), (-x0, -z0), (-x1, -z1), (x1, -z1), nu), ((-x0, -z0), (-x0, z0), (-x1, z1), (-x1, -z1), nd)]
    for p, q, r, s, n in c:
        a.sheet((p[0], belt, p[1]), (q[0], belt, q[1]), (r[0], rim, r[1]), (s[0], rim, s[1]), wall, n, floors + 1)
    t = 0.28
    for p, q, r, s, n in c:  # top and inside of the parapet
        k = [(m[0] - math.copysign(t, m[0]), m[1] - math.copysign(t, m[1])) for m in (r, s)]
        a.sheet((s[0], rim, s[1]), (r[0], rim, r[1]), (k[0][0], rim, k[0][1]), (k[1][0], rim, k[1][1]), wall * 1.06)
        a.sheet((k[0][0], h, k[0][1]), (k[1][0], h, k[1][1]), (k[1][0], rim, k[1][1]), (k[0][0], rim, k[0][1]), wall)
    a.sheet((-x1, h, z1), (x1, h, z1), (x1, h, -z1), (-x1, h, -z1), wall * 0.85 + MUD * 0.15, nu, nd)
    if rng.random() < 0.6:  # horns on the corners
        for sx in (-1, 1):
            for sz in (-1, 1):
                a.box(sx * (x1 - 0.2), rim, sz * (z1 - 0.2), 0.4, 0.45, 0.4, wall, (0, 0), "Bits", lean=0.13, skip="b")
    face = z0 - 0.02 * 1.2
    if rng.random() < 0.65:  # the ends of the roof beams
        for x in np.arange(-x0 + 0.7, x0 - 0.5, 1.15):
            a.box(x, h - 0.45, z1 + 0.12, 0.16, 0.16, 0.5, WOOD, skip="kt")
    if rng.random() < 0.5:  # painted teeth under the parapet
        paint = LIME if wall[2] < 0.35 else trim
        n = int(w / 0.55)
        for k in range(n):
            x = -x1 + (k + 0.5) * 2 * x1 / n
            a.on("Bits").add([a.p(x - 0.2, rim - 0.12, z1 + 0.04), a.p(x, rim - 0.45, z1 + 0.045), a.p(x + 0.2, rim - 0.12, z1 + 0.04)], [(0, 1, 2)], paint, (0, 1))
    if shop:
        o = w - 1.3
        a.box(0, 0, z0 + 0.45, w - 0.3, 0.34, 0.9, wall * 0.9, (0, 0), "Town", skip="bk", step=2.6)
        a.sheet((-o / 2, 0.34, face + 0.02), (o / 2, 0.34, face + 0.02), (o / 2, 2.6, face + 0.02), (-o / 2, 2.6, face + 0.02), DARK * 1.4, 1, 1, (0.7, 1))
        for x in np.linspace(-o / 2, o / 2, max(2, int(o / 2.6) + 1)):
            a.box(x, 0.34, face + 0.08, 0.16, 2.3, 0.16, trim, skip="bk")
        a.box(0, 2.6, face + 0.12, w - 0.6, 0.75, 0.12, trim * 1.2, skip="k")
        for x in np.arange(-o / 2 + 0.5, o / 2 - 0.3, 0.75):  # what is for sale
            kind, col = rng.integers(4), CLOTHS[rng.integers(6)] * rng.uniform(0.7, 1.2)
            if kind == 0:
                a.box(x, 0.34, z0 + 0.5, 0.55, 0.4, 0.5, WOOD * 2, skip="b")
                a.lathe(x, z0 + 0.5, [(0.24, 0.74), (0.18, 0.88), (0.02, 0.95)], col, 7, (0, 1), "Bits")
            elif kind == 1:
                for k in range(4):
                    a.box(x, 0.34 + 0.13 * k, z0 + 0.5, 0.55, 0.12, 0.42, CLOTHS[(k + rng.integers(6)) % 6], skip="b")
            elif kind == 2:
                a.lathe(x, z0 + 0.5, [(0.13, 0.34), (0.25, 0.52), (0.24, 0.66), (0.10, 0.80), (0.14, 0.88)], np.array([0.42, 0.16, 0.07]), 8, (0, 1), "Bits")
            else:
                a.lathe(x, z0 + 0.5, [(0.22, 0.34), (0.27, 0.55), (0.24, 0.80), (0.05, 0.84)], np.array([0.5, 0.40, 0.26]), 7, (0, 1), "Bits")
        shelves(a, o, face)
        if deco.random() < 0.6:  # the shopkeeper behind his goods
            q = a.p(deco.uniform(-0.3, 0.3) * o, 0.34, face + 0.32)
            FOLK.append(("Man", *q, a.yaw + deco.uniform(-0.4, 0.4), 0.97))
        n, cl = 8, CLOTHS[rng.integers(6)]
        wide = min(w - 0.4, 8.5)
        v = [a.p(-wide / 2 + wide * i / n, 2.60 - 0.55 * j / 2 - 0.10 * math.sin(math.pi * i / n) * j / 2, z0 + 0.1 + 0.95 * j) for j in range(3) for i in range(n + 1)]
        stripe = [cl if i % 2 else LIME for j in range(3) for i in range(n + 1)]
        a.on("Cloth").add(v, [(j * (n + 1) + i, (j + 1) * (n + 1) + i, (j + 1) * (n + 1) + i + 1, j * (n + 1) + i + 1) for j in range(2) for i in range(n)], stripe)
    else:
        x = rng.uniform(-0.25, 0.25) * w
        a.box(x, 0, z0 + 0.35, 1.7, 0.18, 0.7, wall * 0.85, (0, 0), "Bits")
        a.arch(x, 0.1, face + 0.03, 1.75, 2.75, LIME if wall[2] < 0.4 else trim * 0.8 + 0.1, layer="Bits")
        a.arch(x, 0.1, face + 0.06, 1.25, 2.4, trim, layer="Town")
        a.box(x, 0.15, face + 0.07, 0.05, 2.0, 0.03, trim * 0.4, skip="bk")
        for k in np.arange(-x0 + 1.1, x0 - 0.9, 2.1):
            if abs(k - x) > 1.7 and rng.random() < 0.75:
                window(a, k, 1.15, face - 0.02, trim)
        if rng.random() < 0.3:
            prop("Pots", *np.array(a.p(x + 1.7 * rng.choice([-1, 1]), 0, z0 + 0.55))[[0, 2]])
        elif rng.random() < 0.18:
            q = a.p(x + 2.4 * rng.choice([-1, 1]), 0, z0 + 0.75)
            prop("Charpai", q[0], q[2], a.yaw + math.pi / 2)
        elif deco.random() < 0.4:  # a painted band
            n = int(w / 0.5)
            for k in range(n):
                u, m = -x0 + (k + 0.5) * w / n, face + 0.035
                a.on("Bits").add([a.p(u - 0.2, 0.86, m), a.p(u, 0.72, m), a.p(u + 0.2, 0.86, m), a.p(u, 1.0, m)], [(0, 1, 2, 3)], (LIME, trim)[k % 2] if wall[2] < 0.35 else (trim, MUD)[k % 2], (0, 1))
    for f in range(1, floors):
        y = f * 3.1 + 0.95
        zf = z0 - 0.02 * y + 0.0
        for k in np.arange(-x0 + 1.2, x0 - 0.9, 2.3):
            if rng.random() < 0.8:
                window(a, k, y, zf - 0.005, trim)
        if rng.random() < 0.45 and w > 8:  # a closed wooden balcony
            k = rng.uniform(-0.2, 0.2) * w
            a.box(k, f * 3.1 + 0.2, zf + 0.5, 2.6, 0.14, 1.1, WOOD, skip="")
            a.box(k, f * 3.1 + 0.34, zf + 0.45, 2.4, 1.0, 0.95, trim, layer="Town")
            a.box(k, f * 3.1 + 1.34, zf + 0.42, 2.2, 0.85, 0.85, DARK * 2, (0.8, 1), "Town")
            for s in (-1.12, -0.37, 0.37, 1.12):
                a.box(k + s, f * 3.1 + 1.34, zf + 0.86, 0.09, 0.85, 0.09, trim, skip="bt")
            a.box(k, f * 3.1 + 2.19, zf + 0.5, 2.8, 0.13, 1.2, trim * 0.8, skip="")
    back = At(*np.array(a.p(0, 0, 0))[[0, 2]], a.yaw + math.pi, a.y)
    back.square = a.square
    for k in np.arange(-x0 + 1.6, x0 - 1.2, 3.1):
        if rng.random() < 0.5:
            window(back, k, 1.3 + 3.1 * rng.integers(floors), z0 - 0.05, trim)
    # on the roof
    r = rng.random()
    if r < 0.30 and d > 8:
        a.box(-x1 + 1.6, h, -z1 + 1.7, 2.4, 2.2, 2.6, wall, (0, 0), "Town", skip="b")
        a.sheet((-x1 + 1.2, h, -z1 + 3.03), (-x1 + 2.1, h, -z1 + 3.03), (-x1 + 2.1, h + 1.8, -z1 + 3.03), (-x1 + 1.2, h + 1.8, -z1 + 3.03), trim, uv=(0, 1), layer="Bits")
    elif r < 0.45:  # wind tower
        k = rng.choice([-1, 1]) * (x1 - 1.3)
        a.box(k, h, -z1 + 1.4, 1.7, 3.4, 1.7, wall, (0, 0), "Town", skip="b", lean=0.05)
        for s in (-0.45, 0.0, 0.45):
            a.box(k + s, h + 2.0, -z1 + 1.4, 0.2, 1.1, 1.72, DARK * 2, layer="Bits", skip="bt")
        a.box(k, h + 3.4, -z1 + 1.4, 1.95, 0.18, 1.95, wall * 0.8, (0, 0), "Town", skip="")
    elif r < 0.56:
        a.dome(0, h, -0.5, min(w, d) * 0.27, wall * 1.08, 14, 0.6)
    elif r < 0.70:  # water tank
        a.lathe(x1 - 1.3, -z1 + 1.4, [(0.6, h), (0.6, h + 1.2), (0.45, h + 1.35), (0.2, h + 1.42), (0.01, h + 1.42)], np.array([0.05, 0.16, 0.34]), 10, (0, 1), "Bits")
    if rng.random() < 0.3:
        q = a.p(rng.uniform(-0.2, 0.2) * w, h, z1 * 0.35)
        prop("Charpai", q[0], q[2], a.yaw + 0.3, 1.0, q[1])
    if rng.random() < 0.3:  # washing
        for sx in (-1, 1):
            a.box(sx * (x1 - 0.6), h, 0.4, 0.06, 1.9, 0.06, WOOD)
        x = -x1 + 1.0
        while x < x1 - 1.6:
            s = rng.uniform(0.6, 1.1)
            v = [a.p(x, h + 1.85, 0.4), a.p(x + s, h + 1.85, 0.4), a.p(x + s, h + 0.75, 0.4), a.p(x, h + 0.75, 0.4)]
            a.on("Cloth").add(v, [(0, 3, 2, 1)], CLOTHS[rng.integers(6)] if rng.random() < 0.6 else LIME)
            x += s + 0.12
    dressed(a, w, d, h, trim)
    a.block(0, 0.45 if shop else 0, w, rim + 0.5, d + (0.9 if shop else 0))
    return h


def shelves(a, wide, z):  # what one sees behind the counter: planks full of goods, flat against the dark
    b = a.on("Goods")
    for y in (1.12, 1.60, 2.08):
        a.box(0, y, z + 0.07, wide - 0.2, 0.04, 0.10, WOOD * 1.6, layer="Goods", skip="bk")
        x = -wide / 2 + 0.25
        while x < wide / 2 - 0.4:
            s, h = deco.uniform(0.14, 0.34), deco.uniform(0.16, 0.36)
            if deco.random() < 0.85:
                c = CLOTHS[deco.integers(6)] * deco.uniform(0.6, 1.3) if deco.random() < 0.7 else LIME * deco.uniform(0.5, 1.0)
                m, t = z + 0.11, s * deco.choice([0.5, 0.32])  # boxes and jars
                b.add([a.p(x, y + 0.04, m), a.p(x + s, y + 0.04, m), a.p(x + s, y + 0.04 + h * 0.75, m), a.p(x + s / 2 + t, y + 0.04 + h, m), a.p(x + s / 2 - t, y + 0.04 + h, m), a.p(x, y + 0.04 + h * 0.75, m)], [(0, 1, 2, 3, 4, 5)], c, (0, 1))
            x += s + 0.05


def carpet(a, x, y, z, w, h):  # hangs on a wall: border, field, a row of medallions, fringe
    b = a.on("Bits")
    c = [CLOTHS[k] for k in deco.permutation(6)[:3]]
    for k, (inset, col) in enumerate(((0, c[0]), (0.10, LIME * 0.9), (0.14, c[1] * 0.8))):
        m = z + 0.01 * k
        b.add([a.p(x - w / 2 + inset, y + inset, m), a.p(x + w / 2 - inset, y + inset, m), a.p(x + w / 2 - inset, y + h - inset, m), a.p(x - w / 2 + inset, y + h - inset, m)], [(0, 1, 2, 3)], col, (0, 1))
    n = max(1, int((h - 0.4) / 0.6))
    for k in range(n):
        v, r, m = y + 0.2 + (k + 0.5) * (h - 0.4) / n, min(w / 2 - 0.22, 0.36), z + 0.03
        for q, col, e in ((r, c[2], 0), (r * 0.55, LIME, 0.01)):
            b.add([a.p(x - q, v, m + e), a.p(x, v - q * 0.8, m + e), a.p(x + q, v, m + e), a.p(x, v + q * 0.8, m + e)], [(0, 1, 2, 3)], col, (0, 1))


def dressed(a, w, d, h, trim):  # what people hang on their houses and keep on their roofs
    for turn, wide, deep in ((math.pi / 2, d, w), (-math.pi / 2, d, w)):  # the two sides
        r = deco.random()
        q = a.p(0, 0, 0)
        s = At(q[0], q[2], a.yaw + turn, a.y)
        s.square = a.square
        z = deep / 2 + 0.01
        if r < 0.22:
            for x in np.arange(-wide / 2 + 1.3, wide / 2 - 0.9, 1.9):
                carpet(s, x, 0.75, z, 1.35, 1.9)
        elif r < 0.36:  # a ladder to the roof
            x = deco.uniform(-0.2, 0.2) * wide
            for e in (-0.22, 0.22):
                s.sheet((x + e - 0.03, 0, z + 0.75), (x + e + 0.03, 0, z + 0.75), (x + e + 0.03, h + 0.9, z), (x + e - 0.03, h + 0.9, z), WOOD * 2.2, uv=(0, 1), layer="Bits")
            for y in np.arange(0.35, h + 0.7, 0.36):
                s.box(x, y, z + 0.75 * (1 - y / (h + 0.9)), 0.46, 0.05, 0.05, WOOD * 2.4, skip="bk")
        elif r < 0.50:  # firewood under a small roof
            s.box(0, 0, z + 0.35, 2.4, 0.95, 0.7, WOOD * 1.3, skip="bk")
            for k in range(18):
                s.box(-1.05 + 0.26 * (k % 9), 0.12 + 0.42 * (k // 9), z + 0.72, 0.17, 0.17, 0.06, WOOD * deco.uniform(2.0, 3.4), skip="bk")
            s.box(0, 1.35, z + 0.45, 2.9, 0.09, 1.1, (0.42, 0.30, 0.13), skip="k")
    x1, z1 = w / 2 - 0.6, d / 2 - 0.6
    r = deco.random()
    if r < 0.16:  # dish
        x, z = -x1 + 0.4, z1 - 0.5
        a.box(x, h, z, 0.07, 1.1, 0.07, DARK * 6, skip="b")
        c, u, v = np.array([x, h + 1.25, z + 0.1]), np.array([1.0, 0, 0]), np.array([0, 0.8, -0.6])
        ring = [a.p(*(c + (u * math.cos(k * math.pi / 5) + v * math.sin(k * math.pi / 5)) * 0.62 + np.array([0, 0.09, 0.12]))) for k in range(10)]
        a.on("Bits").add([a.p(*c)] + ring, [(0, k + 1, (k + 1) % 10 + 1) for k in range(10)] + [(0, (k + 1) % 10 + 1, k + 1) for k in range(10)], LIME * 0.8, (0, 1))
    elif r < 0.30:  # sun panels
        for k in range(2):
            x = -0.7 + 1.35 * k
            a.sheet((x, h + 0.25, z1 - 0.6), (x + 1.2, h + 0.25, z1 - 0.6), (x + 1.2, h + 1.25, z1 - 2.0), (x, h + 1.25, z1 - 2.0), np.array([0.02, 0.05, 0.14]), 1, 1, (0, 1), "Bits")
            a.sheet((x + 1.2, h + 0.25, z1 - 0.62), (x, h + 0.25, z1 - 0.62), (x, h + 1.25, z1 - 2.02), (x + 1.2, h + 1.25, z1 - 2.02), DARK * 5, 1, 1, (0, 1), "Bits")
    elif r < 0.44:  # chillies and dates dry on sheets
        for k, c in enumerate(((0.50, 0.03, 0.015), (0.22, 0.09, 0.03))):
            x = -1.3 + 2.4 * k
            a.sheet((x - 0.95, h + 0.04, 1.0), (x + 0.95, h + 0.04, 1.0), (x + 0.95, h + 0.04, -1.0), (x - 0.95, h + 0.04, -1.0), LIME * 0.9, 1, 1, (0, 1), "Bits")
            a.box(x, h + 0.04, 0, 1.6, 0.07, 1.7, np.array(c), lean=0.12)
    elif r < 0.52:  # pigeon loft
        a.box(x1 - 1.2, h, 0, 1.7, 1.5, 1.2, trim, skip="b")
        for k in range(12):
            a.box(x1 - 1.2 - 0.6 + 0.4 * (k % 4), h + 0.15 + 0.45 * (k // 4), 0.61, 0.26, 0.28, 0.03, DARK, skip="bk")
        a.box(x1 - 1.2, h + 1.5, 0.1, 2.0, 0.08, 1.7, WOOD * 1.8, skip="")


class Free:
    """Half-metre squares of the town that are still empty."""
    X, Z, N, M = -880.0, -240.0, 1260, 1200

    def __init__(self):
        x, z = self.X + (np.arange(self.N) + 0.5) / 2, self.Z + (np.arange(self.M) + 0.5) / 2
        gx, gz = np.meshgrid(x, z)
        e = street(gx.ravel(), gz.ravel())[0].reshape(gx.shape)
        self.edge = e
        self.ok = (e > 0.35) & (shell(gx, gz) < 0.955)
        self.ok &= ~((np.abs(gx - MOSQUE[0]) < MOSQUE[2] / 2 + 1.5) & (np.abs(gz - MOSQUE[1]) < MOSQUE[3] / 2 + 1.5))

    def spots(self, a, w, d, grow=0.0):
        u, v = np.meshgrid(np.arange(-w / 2 - grow, w / 2 + grow + 0.01, 0.4), np.arange(-d / 2 - grow, d / 2 + grow + 0.01, 0.4))
        x, z = a.x + u * a.c + v * a.s, a.z - u * a.s + v * a.c
        return ((z - self.Z) * 2).astype(int).clip(0, self.M - 1), ((x - self.X) * 2).astype(int).clip(0, self.N - 1)

    def take(self, a, w, d, grow=0.0):
        s = self.spots(a, w, d)
        if not self.ok[s].all():
            return False
        self.ok[self.spots(a, w, d, grow)] = False
        return True


def houses(free):
    count = 0
    names = ["CHAI KHANA", "KAPRA HOUSE", "MITTI KE BARTAN", "SEHRA HOTEL", "TYRE PUNCTURE", "KHAJOOR SHOP", "DARZI", "SABZI MANDI", "HAKEEM SAHAB", "GENERAL STORE"]
    for n, (half, p, _) in enumerate(STREETS):
        t = tangents(p)
        for side in (1, -1):
            s = 1.0
            while s < 2.0 * len(p) - 6:
                w, d = rng.uniform(7.5, 13.5), rng.uniform(7.5, 11.5)
                i = min(int((s + w / 2) / 2), len(p) - 1)
                nrm = np.array([t[i][1], -t[i][0]]) * side
                shop = half == PAVED and shell(*p[i]) < 0.95 and (n != 1 or p[i][1] < 205)
                back = half + (2.6 if shop else rng.uniform(0.7, 1.5)) + d / 2
                q = p[i] + nrm * back
                yaw = math.atan2(-nrm[0], -nrm[1])
                a = At(q[0], q[1], yaw)
                if free.take(a, w, d, 0.0):
                    near = math.hypot(q[0] - CHOWK[0], q[1] - CHOWK[1])
                    floors = 1 + (rng.random() < (0.75 if near < 110 else 0.33)) + (rng.random() < 0.18 and near < 90)
                    house(a, w, d, int(floors), shop)
                    if shop and names:
                        m = a.p(0, 2.98, d / 2 + 0.19)
                        SIGNS.append((names.pop(0), m[0], m[1], m[2], yaw, 0.5))
                    count += 1
                    s += w + (0.25 if rng.random() < 0.75 else rng.uniform(1.5, 3.5))
                else:
                    s += 1.5
    return count


# ---------------- Walls, gates, landmarks ----------------
def wall_ring(p, high, thick, col, tower, keep, far):  # p: closed line, ~4 m steps; keep(x, z): False leaves a gap
    n = len(p)
    since = 1e9
    t = tangents(np.vstack([p[-1:], p, p[:1]]))[1:-1]
    for i in range(n):
        q = p[(i + 1) % n]
        m = (p[i] + q) / 2
        if not keep(*m):
            since = 1e9
            continue
        run = q - p[i]
        long = math.hypot(*run)
        a = At(m[0], m[1], math.atan2(run[1], -run[0]) + math.pi / 2 + math.pi / 2)
        a.y = float(min(floor(*p[i]), floor(*q)))
        a.box(0, -0.3, 0, long + 0.25, high + 0.3 + 0.12 * math.sin(i * 2.1), thick, col * (0.94 + 0.1 * (i % 3) / 2), (0, 0), "Town", lean=thick * 0.14, step=4.4)
        for k in (-0.25, 0.25):
            a.box(k * long, high, 0, long * 0.27, 0.75, thick * 0.55, col, (0, 0), "Town", lean=0.08)
        a.block(0, 0, long + 0.2, high + 1.2, thick)
        since += long
        if since > far:
            since = 0
            out = np.array([t[i][1], -t[i][0]])
            tower_at(p[i][0], p[i][1], *tower, col)


def tower_at(x, z, r, h, col):
    a = At(x, z, 0.0)
    a.lathe(0, 0, [(r * 1.12, -0.5), (r * 1.06, h * 0.3), (r * 0.97, h * 0.7), (r * 0.92, h)], col, 14)
    a.lathe(0, 0, [(r * 0.92, h - 0.35), (r * 1.04, h - 0.1), (r * 1.04, h + 0.35), (r * 0.8, h + 0.35), (r * 0.8, h - 0.1), (0.01, h - 0.1)], col * 1.05, 14)
    for k in range(9):
        b = At(x + math.sin(k * 0.698) * r * 0.93, z + math.cos(k * 0.698) * r * 0.93, k * 0.698, a.y)
        b.square = a.square
        b.box(0, h + 0.35, 0, r * 0.38, 0.6, 0.3, col, (0, 0), "Town", lean=0.06)
    a.block(0, 0, r * 1.75, h + 1.0, r * 1.75)
    BOXES.append((a.x, a.y - 0.5, a.z, math.pi / 4, r * 1.75, h + 1.0, r * 1.75))


def gate(x, z, yaw, inner, high, col, name=None):  # two towers and a pointed arch between them, `inner` m clear
    a = At(x, z, yaw)
    side, w, deep = inner / 2 + 2.3, 4.6, 5.0
    for s in (-1, 1):
        a.box(s * side, -0.5, 0, w, high + 1.8, deep, col, (0, 0), "Town", lean=0.32, step=2.4)
        for u in (-1.35, 0, 1.35):
            for v in (-1.75, 1.75):
                a.box(s * side + u, high + 1.3, v, 0.75, 0.75, 0.5, col, (0, 0), "Town", lean=0.06)
        a.block(s * side, 0, w, high + 2, deep)
        for front in (1, -1):  # niches and a painted band
            b = At(*np.array(a.p(0, 0, 0))[[0, 2]], yaw + (0 if front > 0 else math.pi), a.y)
            b.square = a.square
            b.arch(s * side, 1.0, deep / 2 - 0.02, 1.7, 3.2, LIME)
            b.arch(s * side, 1.1, deep / 2 + 0.02, 1.35, 2.8, col * 0.45)
            b.box(s * side, high - 1.1, deep / 2 - 0.22, w - 0.55, 0.45, 0.12, TRIMS[0], skip="bk")
    spring, th = high - inner * 0.42, 1.5
    curve_ = [(inner / 2 * math.cos(q), spring + (high - 1.4 - spring) * math.sin(q) ** 0.8) for q in np.linspace(math.pi, 0, 17)]
    for (x0, y0), (x1, y1) in zip(curve_, curve_[1:]):
        for z0, flip in ((th, False), (-th, True)):
            q = [(x0, y0, z0), (x1, y1, z0), (x1, high + 0.6, z0), (x0, high + 0.6, z0)]
            a.sheet(*(q if not flip else [q[1], q[0], q[3], q[2]]), col)
        a.sheet((x0, y0, -th), (x1, y1, -th), (x1, y1, th), (x0, y0, th), col * 0.9)
        a.sheet((x0, high + 0.6, th), (x1, high + 0.6, th), (x1, high + 0.6, -th), (x0, high + 0.6, -th), col)
    for k in np.arange(-inner / 2 + 0.6, inner / 2, 1.3):
        a.box(k, high + 0.6, 0, 0.75, 0.7, 1.1, col, (0, 0), "Town", lean=0.06)
    for s in (-1, 1):
        q = a.p(s * (inner / 2 + 0.25), 3.4, deep / 2 + 0.25)
        lantern(q)
    if name:
        for turn, s in ((0.0, 1), (math.pi, -1)):
            q = a.p(0, high - 0.35, s * (th + 0.06))
            SIGNS.append((name, *q, yaw + turn, 1.0))


def lantern(q):  # hangs on a wall or a wire
    a = At(q[0], q[2], 0.4, q[1])
    a.lathe(0, 0, [(0.05, -0.05), (0.15, 0.0), (0.17, 0.3), (0.05, 0.42), (0.01, 0.55)], np.array([0.75, 0.42, 0.14]), 6, (1, 1), "Bits")
    LAMPS.append(tuple(q))
    GLOW.append(tuple(q))


def mosque():
    x, z, w, d = MOSQUE
    a = At(x, z, 0.0)
    white, tile = np.array([0.76, 0.71, 0.62]), np.array([0.04, 0.33, 0.33])
    # hall at the back
    a.box(0, 0, -10, 27, 7.2, 13, white, (0, 0), "Town", step=2.4)
    a.box(0, 7.2, -10, 27.6, 0.5, 13.6, white * 1.03, (0, 0), "Town", step=4)
    a.box(0, 0, -3.3, 9.4, 9.4, 1.6, white, (0, 0), "Town", step=2.4)
    a.box(0, 9.4, -3.3, 9.9, 0.4, 2.0, tile, layer="Town")
    a.arch(0, 0.3, -2.47, 6.4, 8.2, tile, layer="Town")
    a.arch(0, 0.3, -2.44, 5.4, 7.4, white * 0.9, layer="Town")
    a.arch(0, 0.3, -2.41, 3.4, 5.2, DARK * 2, (0.75, 1), "Town")
    for s in (-1, 1):
        for k in (6.6, 10.6):
            a.arch(s * k, 0.3, -3.47, 3.0, 5.4, tile, layer="Town")
            a.arch(s * k, 0.3, -3.44, 2.4, 4.9, DARK * 2, (0.6, 1), "Town")
        a.lathe(s * 8.6, -10, [(3.1, 7.6), (3.1, 8.9)], white, 16)
        a.dome(s * 8.6, 8.9, -10, 3.1, tile * 1.1 + 0.02, 18, 1.0)
        # minarets
        m = s * 14.6
        a.box(m, 0, -4.2, 3.2, 5.0, 3.2, white, (0, 0), "Town", step=2.4)
        a.lathe(m, -4.2, [(1.35, 5.0), (1.2, 13.0)], white, 14)
        a.lathe(m, -4.2, [(1.2, 12.6), (1.9, 13.2), (1.9, 14.0), (1.7, 14.0), (1.7, 13.3), (0.9, 13.3)], white * 1.03, 14)
        a.lathe(m, -4.2, [(1.24, 9.0), (1.24, 9.6)], tile, 14, (0, 1))
        a.lathe(m, -4.2, [(1.0, 13.3), (0.95, 18.0)], white, 14)
        a.lathe(m, -4.2, [(0.95, 17.6), (1.45, 18.1), (1.45, 18.6), (0.9, 18.6)], white * 1.03, 14)
        a.dome(m, 18.6, -4.2, 1.15, tile * 1.1 + 0.02, 14, 1.2)
        q = a.p(m, 14.6, -4.2 + 2.0)
        lantern(q)
        a.block(m, -4.2, 3.2, 20, 3.2)
    a.lathe(0, -10, [(5.0, 7.6), (5.0, 10.2)], white, 22)
    a.lathe(0, -10, [(5.04, 9.2), (5.04, 9.8)], tile, 22, (0, 1))
    a.dome(0, 10.2, -10, 5.1, tile * 1.1 + 0.02, 24, 1.8)
    a.block(0, -10, 27, 12, 13)
    # court: a low wall with a gate to the bazaar
    a.sheet((-w / 2, 0.08, d / 2), (w / 2, 0.08, d / 2), (w / 2, 0.08, -d / 2), (-w / 2, 0.08, -d / 2), white * 0.85, 12, 10)
    for bx, bz, sx, sz in ((0, -d / 2, w, 0.6), (-w / 2, 0, 0.6, d), (w / 2, 0, 0.6, d), (-w / 4 - 1.4, d / 2, w / 2 - 2.8, 0.6), (w / 4 + 1.4, d / 2, w / 2 - 2.8, 0.6)):
        a.box(bx, 0, bz, sx, 2.7, sz, white, (0, 0), "Town", step=2.4)
        a.box(bx, 2.7, bz, sx + 0.2, 0.2, sz + 0.2, tile, layer="Bits")
        a.block(bx, bz, sx, 3.4, sz)
    a.block(0, d / 2, 6, 3.4, 0.5)  # nobody drives into the court
    for s in (-1, 1):
        a.box(s * 3.3, 0, d / 2, 1.3, 5.4, 1.3, white, (0, 0), "Town")
        a.dome(s * 3.3, 5.4, d / 2, 0.75, tile, 10, 0.6)
        lantern(a.p(s * 3.3, 3.2, d / 2 + 0.8))
        for k in (-6.0, 4.0):
            q = a.p(s * 13.0, 0, 6.0 + k)
            prop("Palm%d" % (s > 0), q[0], q[2], None, 0.8)
    a.box(0, 4.2, d / 2, 5.4, 0.9, 0.9, white, (0, 0), "Town", skip="")
    for k in (-1, 0, 1):
        a.arch(k * 1.7, 0.1, d / 2 - 0.05, 1.7, 3.6, TRIMS[2], layer="Bits")
    a.box(0, 0.08, 7.0, 7.0, 0.5, 5.0, tile, layer="Town")  # pool
    a.sheet((-3.1, 0.6, 9.1), (3.1, 0.6, 9.1), (3.1, 0.6, 4.9), (-3.1, 0.6, 4.9), np.array([0.03, 0.12, 0.13]), uv=(0, 1))


def fort():
    fx, fz, r, _ = FORT
    col = np.array([0.55, 0.31, 0.155])
    n = int(2 * math.pi * r / 4)
    p = np.array([(fx + r * math.cos(k * 2 * math.pi / n), fz + r * math.sin(k * 2 * math.pi / n)) for k in range(n)])
    wall_ring(p, 7.2, 2.2, col, (3.4, 10.0), lambda x, z: not (x < fx and abs(z - fz) < 9.5), 27)
    gate(fx - r, fz, -math.pi / 2, 8.6, 9.5, col, "QILA")
    a = At(fx + 16, fz, -math.pi / 2)  # the keep, facing the gate
    a.box(0, -0.5, 0, 24, 10, 13, col * 1.06, (0, 0), "Town", lean=0.5, step=2.4)
    a.box(0, 9.5, 0, 23.6, 0.6, 12.6, LIME * 0.9, (0, 0), "Town", step=5)
    a.box(0, 10.1, -1.5, 13, 5.5, 8, col * 1.1, (0, 0), "Town", lean=0.2, step=2.4)
    a.box(0, 15.6, -1.5, 13.4, 0.5, 8.4, LIME * 0.9, (0, 0), "Town")
    a.arch(0, 0.1, 6.35, 4.6, 6.2, LIME, layer="Town")
    a.arch(0, 0.1, 6.40, 3.6, 5.4, TRIMS[3], layer="Town")
    for s in (-1, 1):
        for k in (4.6, 8.4):
            a.arch(s * k, 1.2, 6.30, 2.0, 3.2, LIME)
            a.arch(s * k, 1.3, 6.36, 1.5, 2.7, DARK * 2, (0.8, 1), "Town")
            a.arch(s * k, 5.8, 6.12, 1.7, 2.6, LIME)
            a.arch(s * k, 5.9, 6.18, 1.25, 2.1, DARK * 2, (0.6, 1), "Town")
        for k in (1.6, 4.4):
            a.arch(s * k, 11.0, 2.47, 1.8, 3.4, LIME)
            a.arch(s * k, 11.1, 2.52, 1.3, 2.8, DARK * 2, (0.9, 1), "Town")
        for q in (4.6, -4.6):  # open pavilions on the corners
            for u, v in ((-1.2, -1.2), (1.2, -1.2), (1.2, 1.2), (-1.2, 1.2)):
                a.box(s * 9.6 + u, 10.1, q + v, 0.32, 2.6, 0.32, LIME * 0.9, (0, 0), "Town", skip="bt")
            a.box(s * 9.6, 12.7, q, 3.5, 0.3, 3.5, LIME * 0.9, (0, 0), "Town", skip="")
            a.dome(s * 9.6, 13.0, q, 1.45, col * 1.15, 14, 0.8)
        lantern(a.p(s * 2.9, 3.6, 6.7))
    a.dome(0, 16.1, -1.5, 2.6, LIME * 0.95, 18, 1.6)
    a.block(0, 0, 24, 17, 13)
    for k in range(5):
        q = a.p(-9 + 4.5 * k, 0, 9.0)
        if abs(k - 2) > 0:
            prop("Pots", q[0], q[2])
    for u, v in ((-20, 14), (20, 14), (-22, 4)):
        q = a.p(u, 0, v)
        prop("Neem" if u < 0 else "Palm0", q[0], q[2], None, 0.8)


def chowk():
    x, z, r = CHOWK
    a = At(x, z, 0.0)
    a.lathe(0, 0, [(5.2, -0.2), (5.1, 0.75), (4.7, 0.85), (0.01, 0.85)], MUD * 1.25, 20)  # the seat round the old tree
    a.lathe(0, 0, [(5.17, 0.3), (5.15, 0.5)], LIME, 20, (0, 1), "Bits")
    prop("Neem", x, z, 0.6, 1.9, a.y + 0.6)
    for k in range(3):
        BOXES.append((x, a.y - 0.3, z, k * math.pi / 3, 5.9, 1.3, 10.2))
    BOXES.append((x, a.y, z, 0, 1.4, 6, 1.4))
    for k in range(4):
        q = a.p(3.4 * math.sin(k * 1.57 + 0.5), 0.85, 3.4 * math.cos(k * 1.57 + 0.5))
        prop("Pots" if k % 2 else "Charpai", q[0], q[2], k * 1.57 + 0.5, 0.9, q[1])
    b = At(x + 16.5, z - 13.5, 0.8)  # the well
    b.lathe(0, 0, [(1.9, 0), (1.85, 1.0), (1.45, 1.0), (1.45, 0.2), (0.01, 0.2)], MUD * 1.3, 16)
    for s in (-1, 1):
        b.box(s * 1.65, 0, 0, 0.4, 3.0, 0.4, MUD * 1.3, (0, 0), "Town")
    b.box(0, 2.75, 0, 3.7, 0.16, 0.16, WOOD, skip="")
    b.box(0, 1.2, 0, 0.03, 1.55, 0.03, WOOD * 2)
    b.box(0, 3.0, 0, 4.4, 0.2, 2.2, WOOD * 1.5, layer="Town", skip="", lean=0.1)
    b.block(0, 0, 3.8, 3, 3.8)
    prop("Pots", *(np.array(b.p(2.6, 0, 1.2))[[0, 2]]))
    for ang, kind, rad in ((0.75, "Stall", 19), (1.05, "Stall", 19.5), (2.35, "Stall", 19), (3.95, "Cart", 19), (5.5, "Stall", 19), (5.8, "Cart", 20)):
        if kind == "Stall" and abs(ang - 2.35) < 0.1:
            continue
        prop(kind, x + rad * math.sin(ang), z + rad * math.cos(ang), ang + math.pi)
    prop("Camel", x + 8, z - 17.5, 2.2)
    for k in range(8):
        ang = 0.39 + k * math.pi / 4
        lamp_post(x + 21.5 * math.sin(ang), z + 21.5 * math.cos(ang), ang + math.pi)


def lamp_post(x, z, yaw):
    prop("Lamp", x, z, yaw)
    a = At(x, z, yaw)
    LAMPS.append(a.p(0, 3.25, 0.75))
    GLOW.append(LAMPS[-1])


def bazaar():
    for n, (half, p, _) in enumerate(STREETS[:3]):
        t = tangents(p)
        s, k = 0, 0
        last = None
        while s < len(p):
            if shell(*p[s]) < 0.93 and math.hypot(p[s][0] - CHOWK[0], p[s][1] - CHOWK[1]) > CHOWK[2] + 6:
                a = At(p[s][0], p[s][1], math.atan2(t[s][0], t[s][1]))
                if k % 3 == 1 and (n != 1 or p[s][1] < 200):  # cloth from house to house against the sun
                    c0, c1 = CLOTHS[rng.integers(6)], LIME
                    long, nx, nz = rng.uniform(4.5, 7), 10, 6
                    v, c = [], []
                    for j in range(nz + 1):
                        for i in range(nx + 1):
                            u, w = i / nx, j / nz
                            v.append(a.p(-7.0 + 14 * u, 5.3 + 0.5 * math.sin(k) * (2 * u - 1) - 1.0 * math.sin(math.pi * u) - 0.25 * math.sin(math.pi * w), (w - 0.5) * long))
                            c.append(c0 if j % 3 else c1)
                    a.on("Cloth").add(v, [(j * (nx + 1) + i, (j + 1) * (nx + 1) + i, (j + 1) * (nx + 1) + i + 1, j * (nx + 1) + i + 1) for j in range(nz) for i in range(nx)], c)
                else:  # a wire with bulbs
                    m = 14
                    for i in range(m):
                        u0, u1 = i / m, (i + 1) / m
                        q0, q1 = ((-7 + 14 * u, 5.4 - 0.9 * math.sin(math.pi * u), 0) for u in (u0, u1))
                        a.sheet((q0[0], q0[1], 0), (q1[0], q1[1], 0), (q1[0], q1[1] + 0.03, 0), (q0[0], q0[1] + 0.03, 0), DARK, uv=(0, 1), layer="Bits")
                        a.sheet((q1[0], q1[1], 0), (q0[0], q0[1], 0), (q0[0], q0[1] + 0.03, 0), (q1[0], q1[1] + 0.03, 0), DARK, uv=(0, 1), layer="Bits")
                        if i:
                            a.box(q0[0], q0[1] - 0.16, 0, 0.1, 0.16, 0.1, np.array([0.75, 0.45, 0.16]), (1, 1), "Bits", skip="t")
                    LAMPS.append(a.p(0, 4.2, 0))
                if k % 2 == 0:
                    side = 1 if k % 4 else -1
                    q = p[s] + np.array([t[s][1], -t[s][0]]) * side * (PAVED + 0.9)
                    if float(np.ravel(street(np.array([q[0]]), np.array([q[1]]))[0])[0]) > 0.0:  # not in the mouth of a lane
                        lamp_post(q[0], q[1], math.atan2(t[s][1] * -side, -t[s][0] * -side))
                k += 1
            s += 6 if n < 1 or n > 1 else 7
        # poles with the electric wire: outside the walls too, on one side of the road
        for s in range(9 if n < 2 else 4, len(p) - 3, 17):
            i = s
            e = PAVED + 1.35 if shell(*p[s]) < 1 else PAVED + 3.2
            q = p[i] + np.array([t[i][1], -t[i][0]]) * e
            if n == 2 and math.hypot(q[0] - FORT[0], q[1] - FORT[1]) < 60 or abs(shell(*q) - 1) < 0.045 or math.hypot(q[0] - CHOWK[0], q[1] - CHOWK[1]) < CHOWK[2] + 2:
                last = None
                continue
            a = At(q[0], q[1], math.atan2(t[i][0], t[i][1]))
            prop("Pole2", q[0], q[1], a.yaw)
            top = [np.array(a.p(u, 7.35, 0)) for u in (-0.75, 0.0, 0.75)]
            if last is not None:
                for w0, w1 in zip(last, top):
                    pts = [w0 + (w1 - w0) * u - np.array([0, 0.7 * 4 * u * (1 - u), 0]) for u in np.linspace(0, 1, 7)]
                    for g, h in zip(pts, pts[1:]):
                        a.on("Bits").add([g, h, h + (0, 0.035, 0), g + (0, 0.035, 0)] * 2, [(0, 1, 2, 3), (7, 6, 5, 4)], DARK, (0, 1))
            last = top


def clutter(free):
    kinds = ["Neem", "Hay", "Pots", "Goat", "Goat", "Charpai", "Cart", "Drum", "Sacks", "Palm0", "Palm1", "Pots", "Camel", "Neem"]
    size = {"Neem": 5.0, "Hay": 3.6, "Pots": 1.6, "Goat": 1.6, "Charpai": 2.6, "Cart": 4.2, "Drum": 1.2, "Sacks": 2.0, "Palm0": 3.0, "Palm1": 3.0, "Camel": 4.4}
    want = 150
    for k in range(9000):
        x, z = rng.uniform(-850, -430), rng.uniform(-80, 280)
        kind = kinds[k % len(kinds)]
        a = At(x, z, rng.uniform(0, 6.28))
        if free.take(a, size[kind], size[kind], 0.6):
            prop(kind, x, z, a.yaw, rng.uniform(0.85, 1.15))
            want -= 1
            if not want:
                break
    print("town: things in the yards", 150 - want)


def details(free):  # the things of daily life, near the streets
    size = {"Motorbike": 2.4, "Handpump": 2.4, "Bricks": 2.4, "Trough": 2.6, "Tyres": 1.8, "Wagon0": 5.4, "Wagon1": 5.4, "Pickup": 5.4, "Plot": 9.0, "Tandoor": 2.2, "Table": 3.0}
    kinds = ["Motorbike", "Handpump", "Plot", "Bricks", "Motorbike", "Table", "Trough", "Pickup", "Tyres", "Plot", "Tandoor", "Wagon0", "Motorbike", "Wagon1"]
    n = 0
    for k in range(20000):
        kind = kinds[n % len(kinds)]
        x, z = deco.uniform(-850, -430), deco.uniform(-80, 280)
        e = float(free.edge[int((z - free.Z) * 2), int((x - free.X) * 2)])
        if not (size[kind] / 2 + 0.6 < e < (40 if kind == "Plot" else 9 + size[kind])) or k % 7 and kind == "Plot" and e < 14:
            continue
        a = At(x, z, deco.uniform(0, 6.28))
        if free.take(a, size[kind], size[kind], 0.5):
            prop(kind, x, z, a.yaw, 1.0)
            if kind in ("Handpump", "Tandoor", "Table") or kind == "Plot" and deco.random() < 0.6:
                q = a.p(0.2, 0, size[kind] / 2 - 0.1)
                FOLK.append((("Woman", "Man")[int(deco.integers(2))], *q, a.yaw + math.pi, float(deco.uniform(0.92, 1.03))))
            n += 1
            if n == 110:
                break
    print("town: details", n)
    for x, z in ((-770, 200), (-770, 215), (-640, 205), (-560, 200), (-480, 190), (-660, -10), (-720, 200)):  # the water tower
        a = At(x, z, 0.3)
        if free.take(a, 8.0, 8.0, 0.5):
            tower(a)
            print("town: water tower at", x, z)
            break
    else:
        raise AssertionError("no room for the water tower")


def tower(a):
    grey = np.array([0.50, 0.44, 0.36])
    for sx in (-1, 1):
        for sz in (-1, 1):
            v = np.array([(sx * 2.6, -0.4, sz * 2.6), (sx * 1.9, 13.0, sz * 1.9)])
            for k in range(3):  # legs in three lengths, so that light and dark follow them
                lo, hi = (v[0] * (1 - t) + v[1] * t for t in (k / 3, (k + 1) / 3))
                rim = [(-0.25, 0.25), (0.25, 0.25), (0.25, -0.25), (-0.25, -0.25)]
                for (x0, z0), (x1, z1) in zip(rim, rim[1:] + rim[:1]):
                    a.sheet(lo + (x0, 0, z0), lo + (x1, 0, z1), hi + (x1, 0, z1), hi + (x0, 0, z0), grey)
    for y, r in ((4.2, 2.38), (8.6, 2.15)):
        for s in (-1, 1):
            a.box(0, y, s * r, 2 * r, 0.35, 0.3, grey, (0, 0), "Town", skip="")
            a.box(s * r, y, 0, 0.3, 0.35, 2 * r, grey, (0, 0), "Town", skip="")
    a.lathe(0, 0, [(0.4, 12.6), (3.4, 13.4), (3.6, 13.6), (3.6, 16.6), (3.75, 16.7), (3.75, 17.0), (1.4, 18.1), (0.5, 18.3), (0.01, 18.7)], np.array([0.62, 0.55, 0.44]), 18)
    a.lathe(0, 0, [(3.63, 14.6), (3.63, 15.6)], np.array([0.04, 0.25, 0.28]), 18, (0, 1), "Bits")
    a.box(0, 0, 0, 0.35, 13.2, 0.35, grey * 0.7, (0, 0), "Town", skip="bt")
    for y in np.arange(0.5, 13.4, 0.5):
        a.box(0.5, y, 0, 0.5, 0.05, 0.05, WOOD)
    m = a.p(0, 15.1, 3.72)
    SIGNS.append(("SEHRABAD", *m, a.yaw, 0.62))
    a.block(0, 0, 6.0, 13, 6.0)


def adda():  # the stand of the desert cars, by the road outside the south gate
    x0, z0 = -575.0, 320.0
    a = At(x0, z0, -math.pi / 2)  # looks at the road
    a.y = max(float(G["solid"](*np.array(a.p(u, 0, v))[[0, 2]])) for u in (-9, 0, 9) for v in (-3, 0, 4)) + 0.05
    for u in (-8.5, -2.8, 2.8, 8.5):  # an open shed: posts, tin roof, back wall
        for v in (-3.2, 3.6):
            a.box(u, -1.5, v, 0.2, 4.7 + (0.5 if v > 0 else 0), 0.2, WOOD * 1.8, skip="b", step=1.5)
    a.box(0, -1.2, -3.5, 18.0, 4.3, 0.35, WALLS[2], (0, 0), "Town", skip="b", step=2.4)
    for k in range(30):  # ribs of the roof
        u, c = -9.3 + 18.6 * k / 30, (np.array([0.30, 0.13, 0.07]) if deco.random() < 0.3 else np.array([0.36, 0.33, 0.30])) * (1 if k % 2 else 0.8)
        for up in (0, 1):
            q = [(u, 3.72, 4.4), (u + 0.62, 3.72, 4.4), (u + 0.62, 3.12, -3.9), (u, 3.12, -3.9)]
            a.sheet(*(q if up else [(x, y - 0.05, z) for x, y, z in (q[1], q[0], q[3], q[2])]), c if up else c * 0.5, 1, 3, (0, 1), "Town")
    a.box(0, 3.75, 4.42, 9.0, 0.95, 0.12, np.array([0.04, 0.27, 0.29]), layer="Town", skip="")
    SIGNS.append(("SEHRA 4X4 ADDA", *a.p(0, 4.22, 4.50), a.yaw, 0.6))
    carpet(a, -6, 0.6, -3.31, 1.6, 2.1)
    carpet(a, 6.4, 0.6, -3.31, 1.6, 2.1)
    a.block(0, -3.5, 18, 4, 0.4, -1.5)
    ground = lambda u, v: float(G["solid"](*np.array(a.p(u, 0, v))[[0, 2]]))
    for kind, u, v, turn in (("Wagon0", -5.6, 0.2, 0.0), ("Wagon1", 0.0, 0.0, 0.05), ("Pickup", 12.6, 1.5, -0.5), ("Wagon0", -13.5, 2.5, 0.6), ("Tyres", 4.6, -2.4, 0.4), ("Tyres", 5.9, -2.2, 1.4), ("Tyres", -9.9, 3.0, 2.0),
                             ("Drum", 7.6, -2.5, 0.0), ("Drum", 8.0, -1.8, 1.0), ("Drum", 10.4, 4.0, 2.0), ("Table", 6.4, 1.2, 0.0), ("Fuel", -9.6, 6.6, 0.0), ("Motorbike", 9.9, 5.4, 0.9), ("Flag", 11.2, 7.0, 1.2), ("Flag", -12.0, 7.2, 1.2)):
        q = a.p(u, 0, v)
        prop(kind, q[0], q[2], a.yaw + turn, 1.0, ground(u, v) - 0.02)
    for kind, u, v, turn in (("Man", 2.6, 2.9, -0.9), ("Man", 3.6, 3.6, 2.2), ("Man", -8.6, 5.6, 0.6), ("Man", -2.9, 3.0, -1.2)):
        q = a.p(u, 0, v)
        FOLK.append((kind, q[0], ground(u, v), q[2], a.yaw + turn, float(deco.uniform(0.95, 1.04))))
    for s in (-1, 1):
        sit(a, 6.4 + s * 0.45, 1.2 + s * 0.78, math.pi if s > 0 else 0.0, ground(6.4, 1.2))


def sit(a, x, z, turn, y):
    q = a.p(x, 0, z)
    FOLK.append(("Sitter", q[0], y, q[2], a.yaw + turn, 1.0))


def folk():  # who stands about, and where people walk
    x, z, r = CHOWK
    foot = float(floor(x, z)) + LIFT
    for ang, rad, n in ((0.3, 11.5, 3), (1.9, 13.5, 2), (3.1, 12.0, 4), (4.6, 14.0, 3)):  # talking in small rings
        for k in range(n):
            b = 2 * math.pi * k / n + ang
            FOLK.append((("Man", "Man", "Woman")[int(deco.integers(3))], x + rad * math.sin(ang) + 0.75 * math.sin(b), foot, z + rad * math.cos(ang) + 0.75 * math.cos(b), b + math.pi, float(deco.uniform(0.93, 1.04))))
    for k in range(7):  # on the seat round the tree
        b = k * 0.9 + 0.2
        FOLK.append(("Sitter", x + 4.75 * math.sin(b), foot + 0.30, z + 4.75 * math.cos(b), b, 1.0))
    for ang, rad in ((0.75, 20.6), (1.05, 21.1), (5.5, 20.6)):  # behind the stalls
        FOLK.append(("Man", x + rad * math.sin(ang), foot, z + rad * math.cos(ang), ang + math.pi, 1.0))
        FOLK.append(("Woman", x + (rad - 3.3) * math.sin(ang + 0.04), foot, z + (rad - 3.3) * math.cos(ang + 0.04), ang, 0.95))
    hx, hz, _ = HUTS
    for kind, u, v, yaw in (("Woman", -3, -13, 1.0), ("Woman", 9, 6, 2.0), ("Man", 5, 7, 2.6), ("Man", -11, 6, 0.4), ("Woman", -16, 12, 5.0), ("Man", 17, 0, 4.0)):
        FOLK.append((kind, hx + u, float(floor(hx + u, hz + v)), hz + v, yaw, float(deco.uniform(0.93, 1.03))))
    for half, p, _ in STREETS:
        t = tangents(p)
        side = np.stack([t[:, 1], -t[:, 0]], 1)
        for s in (-1, 1):
            q = p + side * s * (half + (0.45 if half == PAVED else -0.2))
            others = np.array([street(q[:, 0], q[:, 1])[0]])[0]
            good = (shell(q[:, 0], q[:, 1]) < 0.92) & (np.hypot(q[:, 0] - x, q[:, 1] - z) > r + 1.5) & (others > -0.6)
            run = []
            for k in range(0, len(q), 2):
                if good[k]:
                    run.append((q[k, 0], float(floor(*q[k])) + (0.04 if half == PAVED else 0.0), q[k, 1]))
                if (not good[k] or k >= len(q) - 2) and run:
                    if len(run) > 6:
                        WALKS.append(run)
                    run = []
    ring = [(x + 16.5 * math.sin(b), foot, z + 16.5 * math.cos(b)) for b in np.linspace(0, 2 * math.pi, 27)]
    WALKS.append(ring)
    print("town: %d people stand, %d ways to walk" % (len(FOLK), len(WALKS)))


def village():  # round mud huts with thatched roofs in thorn hedges, north of the wall, and the date garden to the west
    x0, z0, r = HUTS
    k = 0
    for ang in np.arange(0.35, 6.2, 0.62):
        rad = 23 + 9 * (k % 2)
        x, z = x0 + rad * math.sin(ang), z0 + rad * math.cos(ang)
        k += 1
        if street(np.array([x]), np.array([z]))[0][0] < 6:
            continue
        prop("Hut", x, z, math.atan2(x0 - x, z0 - z), rng.uniform(1.0, 1.3))
    for kind, x, z in (("Camel", 6, 4), ("Camel", 11, -2), ("Camel", -14, 8), ("Hay", -10, -12), ("Hay", 16, 12), ("Neem", -4, -4), ("Charpai", 2, -14), ("Charpai", -18, -4), ("Goat", 8, 14),
                       ("Goat", 10, 16), ("Goat", 6, 17), ("Goat", -8, 16), ("Pots", -22, 10), ("Pots", 22, -8), ("Cart", 20, 2), ("Sacks", -12, 20)):
        prop(kind, x0 + x, z0 + z)
    for ang in np.arange(0, 6.28, 2.6 / (r + 2)):
        x, z = x0 + (r + 2) * math.sin(ang), z0 + (r + 2) * math.cos(ang)
        if math.cos(ang) < 0.93 and abs(ang - 4.0) > 0.12:  # open towards the town, and to the desert
            prop("Hedge", x, z, ang, rng.uniform(0.9, 1.15))
    lamp_post(x0 + 7, z0 + 14, 0.0)
    for x in np.arange(-948, -872, 10.5):
        for z in (8, 20, 32, 44, 112, 124, 136, 148):
            px, pz = x + rng.uniform(-1.5, 1.5), z + rng.uniform(-1.5, 1.5)
            if rng.random() < 0.55 and G["nearest"](np.array([px]), np.array([pz]))[0][0] > 17 and street(np.array([px]), np.array([pz]))[0][0] > 6 and shell(px, pz) > 1.06:
                G["put"]("Palm%d" % rng.integers(2), px, pz, rng.uniform(0.8, 1.2), None, 0.1)


# ---------------- Ground of the town ----------------
def floors():
    step = 3.0
    xs, zs = np.arange(-856, -255, step), np.arange(-102, 288, step)
    gx, gz = np.meshgrid(xs, zs)
    e = street(gx, gz)[0].reshape(gx.shape)
    inside = np.maximum(1 - smooth(0.985, 1.0, shell(gx, gz)), 1 - smooth(FORT[2] - 1, FORT[2] + 1, np.hypot(gx - FORT[0], gz - FORT[1])))
    inside = np.maximum(inside, (np.abs(gx - HUTS[0]) < 6) & (gz < 0))  # out of the north gate to the huts
    y = floor(gx, gz)
    fbm = G["fbm"]
    col = np.array([0.56, 0.32, 0.155]) * (0.86 + 0.3 * fbm(gx / 26, gz / 26, 3, 301))[..., None]
    col = col * (1 - 0.16 * smooth(1.2, -2.0, e))[..., None]  # trodden down in the lanes
    lamp = lamplight(np.stack([gx, y, gz], -1).reshape(-1, 3)).reshape(gx.shape)
    uv = np.stack([-1 - lamp, 0 * lamp], -1)
    parts = {}
    for j in range(len(zs) - 1):
        for i in range(len(xs) - 1):
            if inside[j:j + 2, i:i + 2].max() > 0.5:
                parts.setdefault((i // 35, j // 35), []).append((j, i))
    w = len(xs)
    V, C, U = np.stack([gx, y, gz], -1).reshape(-1, 3), col.reshape(-1, 3), uv.reshape(-1, 2)
    for (a, b), cells in parts.items():
        f = np.array([(j * w + i, (j + 1) * w + i, (j + 1) * w + i + 1, j * w + i + 1) for j, i in cells])
        used, f = np.unique(f, return_inverse=True)
        G["mesh"]("ShoulderTown_%d_%d" % (a, b), V[used], f.reshape(-1, 4), "Sand", C[used], U[used], np.tile((0.0, 1.0, 0.0), (len(used), 1)) if a < 4 else None)
    # the paved streets; the two that come from the ring road are asphalt until the gate
    offs = np.array([PAVED + 0.7, PAVED, PAVED / 2, 0.0, -PAVED / 2, -PAVED, -PAVED - 0.7])
    for n, (half, p, high) in enumerate(STREETS[:3]):
        t = tangents(p)
        left = np.stack([t[:, 1], -t[:, 0]], 1)
        flare = np.zeros(len(p)) if high is None else 7.0 * np.exp(-np.arange(len(p)) * 2 / 5.0)
        q = p[:, None] + left[:, None] * (offs + np.sign(offs) * flare[:, None])[..., None]
        x, z = q[..., 0], q[..., 1]
        d, i = G["nearest"](x, z)
        y = floor(x, z) + LIFT
        if high is not None:
            t_ = smooth(0.9, 1.0, town(x, z))
            ring = G["along"](G["ROAD_Y"], i).reshape(x.shape)
            near = 1 - smooth(9, 26, d).reshape(x.shape)
            y = (ring * near + high[:, None] * (1 - near)) * (1 - t_) + y * t_ - 0.015 * near
        rim = np.abs(offs) > PAVED
        y = y - rim * np.where(town(x, z) > 0.95, 0.09, 0.30)
        v = np.stack([x, y, z], -1).reshape(-1, 3)
        w = len(offs)
        cut_ = int(np.argmax(shell(p[:, 0], p[:, 1]) < 1.0)) if high is not None else 0
        for name, a, b, mat in (("RoadTown_%da" % n, 0, cut_, "Road"), ("RoadTown_%db" % n, cut_, len(p) - 1, "Pave")):
            if b <= a:
                continue
            f = [(r * w + c, r * w + c + 1, (r + 1) * w + c + 1, (r + 1) * w + c) for r in range(a, b) for c in range(w - 1)]
            used, f = np.unique(np.array(f), return_inverse=True)
            o = 1.0 + 0.92 * np.abs(np.tile(offs, len(p)))
            G["mesh"](name, v[used], f.reshape(-1, 4), mat, (0.125, 0.112, 0.10) if mat == "Road" else (0.36, 0.215, 0.115), np.stack([o, lamplight(v)], 1)[used])
    x, z, r = CHOWK
    rad = [0.0, 6, 12, 18, 23, r, r + 0.7]
    seg = 40
    v = np.array([(x + q * math.sin(s * 2 * math.pi / seg), 0, z + q * math.cos(s * 2 * math.pi / seg)) for q in rad for s in range(seg)])
    v[:, 1] = floor(v[:, 0], v[:, 2]) + LIFT + 0.012 - 0.1 * (np.hypot(v[:, 0] - x, v[:, 2] - z) > r + 0.1)
    f = [(k * seg + s, (k + 1) * seg + s, (k + 1) * seg + (s + 1) % seg, k * seg + (s + 1) % seg) for k in range(len(rad) - 1) for s in range(seg)]
    G["mesh"]("RoadTown_Chowk", v, f, "Pave", (0.40, 0.25, 0.14), np.stack([1 + 0.15 * np.hypot(v[:, 0] - x, v[:, 2] - z), lamplight(v)], 1))


# ---------------- Things that stand in many places ----------------
def library():
    Build = G["Build"]
    b = Build()  # water pots
    clay = np.array([0.40, 0.15, 0.065])
    for x, z, s in ((0, 0, 1.0), (0.55, 0.1, 0.8), (0.2, 0.5, 0.7)):
        b.tube([(x, y * s, z) for y in (0, 0.12, 0.32, 0.5, 0.6, 0.66, 0.72)], [r * s for r in (0.12, 0.25, 0.32, 0.25, 0.12, 0.11, 0.16)], 10, clay * (0.8 + 0.3 * s))
    b.done("Lib_Pots", "Rubber")
    b = Build()  # string bed
    for x in (-0.45, 0.45):
        for z in (-0.95, 0.95):
            b.tube([(x, 0, z), (x, 0.55, z)], [0.04, 0.05], 6, WOOD * 1.6)
        b.box((x, 0.42, 0), (0.07, 0.07, 1.9), WOOD * 1.6)
    for z in (-0.95, 0.95):
        b.box((0, 0.42, z), (0.9, 0.07, 0.07), WOOD * 1.6)
    b.box((0, 0.44, 0), (0.86, 0.03, 1.86), (0.55, 0.42, 0.26))
    b.box((0, 0.50, -0.72), (0.6, 0.12, 0.3), (0.55, 0.08, 0.05))
    b.box((0, 0.47, 0.3), (0.8, 0.05, 1.0), (0.08, 0.25, 0.30))
    b.done("Lib_Charpai", "Rubber")
    b = Build()  # wooden cart, shafts on the ground
    b.box((0, 0.95, 0), (1.5, 0.1, 2.6), WOOD * 2)
    for x in (-0.72, 0.72):
        b.box((x, 1.18, 0), (0.06, 0.35, 2.6), WOOD * 1.6)
        b.tube([(x * 0.7, 0.92, 1.2), (x * 0.6, 0.1, 3.3)], [0.05, 0.04], 6, WOOD * 1.6)
        for k in range(12):
            p, q = (((0.62 * math.cos(u * math.pi / 6), 0.62 * math.sin(u * math.pi / 6))) for u in (k, k + 1))
            b.tube([(x * 1.25, 0.64 + p[1], p[0]), (x * 1.25, 0.64 + q[1], q[0])], [0.045, 0.045], 5, WOOD, cap=False)
            if k % 2:
                b.tube([(x * 1.25, 0.64, 0), (x * 1.25, 0.64 + p[1], p[0])], [0.05, 0.03], 5, WOOD * 1.5, cap=False)
    for k in range(5):
        b.tube([(-0.5 + 0.25 * k, 1.0, -0.6 + 0.2 * (k % 2)), (-0.5 + 0.25 * k, 1.45, -0.6 + 0.2 * (k % 2)), (-0.5 + 0.25 * k, 1.6, -0.6)], [0.22, 0.24, 0.06], 7, (0.5, 0.38, 0.22))
    b.done("Lib_Cart", "Rubber")
    b = Build()  # market stall
    for x in (-1.2, 1.2):
        for z, h in ((-0.8, 2.5), (0.9, 2.2)):
            b.tube([(x, 0, z), (x, h, z)], [0.045, 0.04], 6, WOOD * 1.6)
    b.box((0, 0.8, 0), (2.5, 0.08, 1.5), WOOD * 2)
    b.box((0, 0.4, 0.7), (2.4, 0.7, 0.05), (0.05, 0.27, 0.29))
    fruit = [(0.62, 0.20, 0.02), (0.55, 0.05, 0.03), (0.25, 0.35, 0.05), (0.62, 0.42, 0.06), (0.20, 0.06, 0.03), (0.45, 0.30, 0.12)]
    for k in range(6):
        x, z = -0.85 + 0.85 * (k % 3), -0.35 + 0.7 * (k // 3)
        b.tube([(x, 0.84, z), (x, 0.98, z)], [0.28, 0.34], 9, (0.42, 0.28, 0.13))
        b.tube([(x, 0.96, z), (x, 1.08, z), (x, 1.18, z)], [0.31, 0.22, 0.05], 9, fruit[k])
    n = 8
    v = [(-1.5 + 3.0 * i / n, 2.55 - 0.22 * j - 0.1 * math.sin(math.pi * i / n), -1.0 + 1.1 * j) for j in range(3) for i in range(n + 1)]
    f = [(j * (n + 1) + i, (j + 1) * (n + 1) + i, (j + 1) * (n + 1) + i + 1, j * (n + 1) + i + 1) for j in range(2) for i in range(n)]
    c = [CLOTHS[1] if i % 2 else LIME for j in range(3) for i in range(n + 1)]
    b.add(v, f, np.array(c), [(0, 0)] * len(v))
    b.add([(x, y - 0.03, z) for x, y, z in v], [t[::-1] for t in f], np.array(c) * 0.7, [(0, 0)] * len(v))
    b.done("Lib_Stall", "Rubber")
    b = Build()  # sacks
    for x, z, y in ((0, 0, 0), (0.6, 0.1, 0), (0.3, 0.55, 0), (0.3, 0.2, 0.52)):
        b.tube([(x, y, z), (x, y + 0.2, z), (x, y + 0.45, z), (x + 0.03, y + 0.58, z)], [0.24, 0.31, 0.26, 0.06], 8, (0.50, 0.38, 0.22))
    b.done("Lib_Sacks", "Rubber")
    b = Build()  # haystack
    b.tube([(0, 0, 0), (0, 0.7, 0), (0, 1.5, 0), (0, 2.2, 0), (0, 2.6, 0)], [1.5, 1.7, 1.4, 0.7, 0.05], 12, (0.56, 0.38, 0.13), rib=0.03)
    b.done("Lib_Hay", "Rubber")
    b = Build()  # round hut: mud wall with a painted band, thatch
    b.tube([(0, -0.2, 0), (0, 0.9, 0), (0, 0.901, 0), (0, 1.15, 0), (0, 1.151, 0), (0, 2.1, 0)], [2.65, 2.6, 2.6, 2.58, 2.58, 2.55], 20,
           np.array([0.50, 0.28, 0.14]))
    for k in range(20 * 2, 20 * 4):
        b.c[k] = tuple(LIME)
    b.tube([(0, 1.75, 0), (0, 2.5, 0), (0, 3.6, 0), (0, 4.5, 0), (0, 4.85, 0)], [3.35, 2.55, 1.35, 0.35, 0.08], 20, (0.42, 0.29, 0.12), rib=0.025)
    b.tube([(0, 1.74, 0), (0, 2.1, 0)], [3.35, 2.4], 20, (0.12, 0.08, 0.04), cap=False)
    b.box((0, 0.95, 2.52), (1.25, 1.95, 0.3), LIME * 0.9)
    b.box((0, 0.9, 2.62), (0.9, 1.75, 0.16), (0.03, 0.02, 0.015))
    b.done("Lib_Hut", "Rubber")
    b = Build()  # wooden post with a lantern
    b.tube([(0, -0.3, 0), (0, 3.7, 0)], [0.075, 0.055], 7, WOOD * 1.5)
    b.tube([(0, 3.5, 0), (0, 3.6, 0.8)], [0.035, 0.03], 5, WOOD * 1.5)
    b.tube([(0, 2.95, 0.75), (0, 3.02, 0.75)], [0.10, 0.16], 6, (0.03, 0.025, 0.02), (0, 1))
    b.tube([(0, 3.02, 0.75), (0, 3.34, 0.75)], [0.13, 0.15], 6, (0.75, 0.42, 0.14), (1, 1))
    b.tube([(0, 3.34, 0.75), (0, 3.42, 0.75), (0, 3.6, 0.75)], [0.20, 0.10, 0.015], 6, (0.03, 0.025, 0.02), (0, 1))
    b.done("Lib_Lamp", "Adobe")
    b = Build()  # pole of the electric wire
    b.tube([(0, -0.6, 0), (0, 7.7, 0)], [0.13, 0.09], 8, WOOD * 1.9)
    b.box((0, 7.15, 0), (1.7, 0.12, 0.12), WOOD * 1.6)
    for x in (-0.75, 0.0, 0.75):
        b.tube([(x, 7.2, 0), (x, 7.36, 0)], [0.05, 0.035], 6, (0.62, 0.58, 0.50))
    b.done("Lib_Pole2", "Rubber")
    b = Build()  # dry thorn hedge, 2.6 m
    r = np.random.default_rng(5)
    for k in range(34):
        x, z = r.uniform(-1.4, 1.4), r.uniform(-0.35, 0.35)
        d = r.normal(0, 1, 3)
        b.tube([(x, 0, z), (x + 0.35 * d[0], 0.5 + 0.2 * abs(d[1]), z + 0.25 * d[2]), (x + 0.75 * d[0], 0.75 + 0.4 * abs(d[1]), z + 0.45 * d[2])], [0.03, 0.02, 0.004], 3, np.array([0.30, 0.19, 0.10]) * r.uniform(0.7, 1.2), cap=False)
    b.done("Lib_Hedge", "Rubber")
    camel()
    goat()
    neem()
    daily()
    vehicles()
    people()


def daily():
    Build = G["Build"]
    red, steel, clay = np.array([0.42, 0.03, 0.02]), np.array([0.36, 0.36, 0.37]), np.array([0.44, 0.20, 0.10])

    def wheel(b, x, y, z, r, wide, hub=None):  # turns about x
        b.tube([(x - wide / 2, y, z), (x - wide / 2 + 0.02, y, z), (x + wide / 2 - 0.02, y, z), (x + wide / 2, y, z)], [r * 0.9, r, r, r * 0.9], 14, (0.018, 0.017, 0.016))
        b.tube([(x - wide / 2 - 0.012, y, z), (x + wide / 2 + 0.012, y, z)], [r * 0.55, r * 0.55], 10, steel if hub is None else hub)
    G["wheel_"] = wheel
    b = Build()  # motorbike
    for z in (-0.62, 0.62):
        wheel(b, 0, 0.30, z, 0.30, 0.09)
    b.tube([(0, 0.55, -0.62), (0, 0.42, 0.0), (0, 0.72, 0.42)], [0.03, 0.05, 0.035], 6, DARK * 2)
    b.box((0, 0.42, 0.02), (0.20, 0.26, 0.34), steel)
    b.tube([(0, 0.74, 0.40), (0, 0.80, 0.18), (0, 0.76, -0.04)], [0.06, 0.125, 0.08], 9, red)
    b.box((0, 0.78, -0.36), (0.22, 0.09, 0.62), DARK * 2.5)
    b.box((0, 0.62, -0.72), (0.12, 0.04, 0.42), red)
    b.tube([(0, 0.30, 0.62), (0, 0.72, 0.46), (0, 0.98, 0.38)], [0.03, 0.035, 0.03], 6, steel)
    b.tube([(-0.34, 1.0, 0.28), (-0.12, 1.0, 0.38), (0.12, 1.0, 0.38), (0.34, 1.0, 0.28)], [0.02] * 4, 5, steel)
    b.tube([(0, 0.86, 0.46), (0, 0.86, 0.56)], [0.09, 0.08], 9, (0.72, 0.70, 0.62))
    b.tube([(0.13, 0.36, 0.2), (0.15, 0.26, -0.3), (0.15, 0.32, -0.85)], [0.025, 0.035, 0.04], 6, steel)
    b.done("Lib_Motorbike", "Rubber")
    b = Build()  # hand pump on its slab, a bucket below
    b.tube([(0, 0, 0), (0, 0.12, 0)], [0.95, 0.92], 14, (0.42, 0.38, 0.32))
    b.tube([(0, 0.1, 0), (0, 0.95, 0), (0, 1.0, 0), (0, 1.25, 0)], [0.05, 0.05, 0.10, 0.10], 9, (0.05, 0.16, 0.10))
    b.tube([(0, 1.02, 0.05), (0, 1.0, 0.36), (0, 0.88, 0.42)], [0.035, 0.035, 0.035], 7, (0.05, 0.16, 0.10))
    b.tube([(0, 1.28, 0.16), (0, 1.36, 0.0), (0, 1.15, -0.75)], [0.025, 0.03, 0.022], 6, steel)
    b.tube([(0, 0.12, 0.43), (0, 0.42, 0.43)], [0.13, 0.17], 10, (0.10, 0.25, 0.45))
    b.done("Lib_Handpump", "Rubber")
    b = Build()  # bricks for the next house
    for y in range(5):
        for x in range(4):
            for z in range(2):
                b.box((-0.6 + 0.4 * x, 0.1 + 0.2 * y, -0.3 + 0.62 * z), (0.38, 0.18, 0.58), np.array([0.40, 0.14, 0.06]) * (0.75 + 0.1 * ((x * 7 + y * 3 + z * 5) % 6)))
    b.done("Lib_Bricks", "Rubber")
    b = Build()  # water trough
    b.box((0, 0.3, 0), (2.2, 0.6, 0.9), MUD * 1.2)
    b.box((0, 0.56, 0), (1.95, 0.1, 0.66), (0.03, 0.13, 0.14))
    b.box((0, 0.61, 0), (2.0, 0.01, 0.70), (0.03, 0.13, 0.14))
    b.done("Lib_Trough", "Rubber")
    b = Build()  # old tyres
    for x, z, n in ((0, 0, 4), (0.75, 0.12, 2)):
        for k in range(n):
            e = 0.03 * ((k * 5) % 3 - 1)
            b.tube([(x + e, 0.23 * k, z), (x + e, 0.23 * k + 0.05, z), (x + e, 0.23 * k + 0.18, z), (x + e, 0.23 * k + 0.23, z), (x + e, 0.23 * k + 0.14, z)], [0.33, 0.37, 0.37, 0.33, 0.20], 14, (0.022, 0.020, 0.018))
    b.done("Lib_Tyres", "Rubber")
    b = Build()  # clay oven with bread
    b.tube([(0, 0, 0), (0, 0.5, 0), (0, 0.85, 0), (0, 0.86, 0), (0, 0.6, 0)], [0.62, 0.58, 0.36, 0.27, 0.27], 14, clay)
    b.tube([(0, 0.60, 0), (0, 0.61, 0)], [0.27, 0.01], 12, (0.80, 0.22, 0.03))
    b.box((0.95, 0.3, 0.1), (0.7, 0.6, 0.6), MUD * 1.2)
    for k in range(4):
        b.tube([(0.95, 0.60 + 0.03 * k, 0.1), (0.95, 0.63 + 0.03 * k, 0.1)], [0.21, 0.19], 10, (0.58, 0.40, 0.18))
    b.done("Lib_Tandoor", "Rubber")
    b = Build()  # tea table, two benches
    b.box((0, 0.72, 0), (1.5, 0.06, 0.75), WOOD * 2.2)
    for z in (-0.78, 0.78):
        b.box((0, 0.45, z), (1.6, 0.05, 0.32), WOOD * 1.8)
        for x in (-0.68, 0.68):
            b.box((x, 0.22, z), (0.06, 0.44, 0.28), WOOD * 1.5)
    for x in (-0.65, 0.65):
        b.box((x, 0.36, 0), (0.07, 0.70, 0.6), WOOD * 1.5)
    b.tube([(0, 0.75, 0), (0, 0.84, 0), (0, 0.93, 0), (0, 0.99, 0)], [0.09, 0.11, 0.07, 0.02], 9, (0.10, 0.26, 0.42))
    b.tube([(0.08, 0.82, 0), (0.18, 0.92, 0)], [0.025, 0.015], 5, (0.10, 0.26, 0.42))
    for x, z in ((-0.45, 0.2), (0.4, -0.2), (0.35, 0.22), (-0.4, -0.22)):
        b.tube([(x, 0.75, z), (x, 0.82, z)], [0.03, 0.045], 7, (0.72, 0.66, 0.55))
    b.done("Lib_Table", "Rubber")
    b = Build()  # fuel pump
    b.box((0, 0.1, 0), (1.5, 0.2, 1.0), (0.42, 0.38, 0.32))
    b.box((0, 0.85, 0), (0.72, 1.3, 0.46), red * 1.2)
    b.box((0, 1.68, 0), (0.78, 0.36, 0.50), (0.72, 0.68, 0.58))
    b.box((0, 1.25, 0.235), (0.5, 0.3, 0.02), (0.72, 0.68, 0.58))
    b.box((0, 1.25, 0.25), (0.36, 0.12, 0.01), DARK)
    b.tube([(0.38, 1.2, 0), (0.62, 0.8, 0.05), (0.60, 0.35, 0.1), (0.46, 0.7, 0.15), (0.40, 1.0, 0.12)], [0.022] * 5, 5, DARK * 2)
    b.done("Lib_Fuel", "Rubber")
    b = Build()  # vegetable bed: ridges, rows of green, a mud border
    r = np.random.default_rng(3)
    for s in (-1, 1):
        b.box((s * 3.9, 0.10, 0), (0.35, 0.34, 7.2), MUD * 0.95)
        b.box((0, 0.10, s * 3.6), (8.1, 0.34, 0.35), MUD * 0.95)
    b.box((0, 0.0, 0), (7.6, 0.10, 7.0), MUD * 0.55)
    for k in range(6):
        x = -3.1 + 1.24 * k
        b.tube([(x, 0.0, -3.3), (x, 0.0, 3.3)], [0.30, 0.30], 6, MUD * 0.75)
        for j in range(11):
            z, h, c = -3.1 + 0.62 * j, r.uniform(0.35, 0.6), np.array([0.07, 0.17, 0.03]) * r.uniform(0.7, 1.4)
            for e in range(3):
                g = e * 2.09 + r.uniform(0, 2)
                q = np.array([0.30 * math.sin(g), h, 0.30 * math.cos(g)])
                w = np.array([0.13 * math.cos(g), 0, -0.13 * math.sin(g)])
                at = np.array([x, 0.24, z])
                b.add([at - w * 0.4, at + w * 0.4, at + q * 0.7 + w, at + q, at + q * 0.7 - w], [(0, 1, 2, 3, 4), (4, 3, 2, 1, 0)], c)
    b.done("Lib_Plot", "Rubber")


def vehicles():  # those that stand about: plain copies of the player's desert cars, front at +z
    Build, wheel = G["Build"], G["wheel_"]
    glass, black, tin = np.array([0.025, 0.035, 0.045]), np.array([0.02, 0.019, 0.018]), np.array([0.45, 0.44, 0.42])

    def slab(b, y0, y1, a, c, col):  # a, c: half width, front and back z at the foot and the top
        v = [(s * w, y, z) for y, (w, f, k) in ((y0, a), (y1, c)) for s, z in ((-1, f), (1, f), (1, k), (-1, k))]
        b.add(v, [(0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7), (4, 5, 6, 7), (3, 2, 1, 0)], col)

    def base(b, paint):
        for z in (-1.36, 1.40):
            for s in (-1, 1):
                wheel(b, s * 0.84, 0.41, z, 0.41, 0.28, (0.60, 0.57, 0.50))
                b.box((s * 0.88, 0.93, z), (0.24, 0.10, 1.05), black)
                for e in (-1, 1):
                    b.box((s * 0.88, 0.70, z + e * 0.52), (0.24, 0.42, 0.09), black)
        b.box((0, 0.62, 2.20), (1.8, 0.18, 0.18), black)
        b.box((0, 0.62, -2.12), (1.8, 0.18, 0.18), black)
        b.box((0, 0.88, 2.08), (1.45, 0.28, 0.04), black)
        for s in (-1, 1):
            b.tube([(s * 0.58, 0.89, 2.08), (s * 0.58, 0.89, 2.13)], [0.12, 0.10], 10, (0.72, 0.70, 0.60))
            b.box((s * 0.80, 0.92, -2.05), (0.11, 0.26, 0.04), (0.40, 0.02, 0.01))
            b.tube([(s * 0.42, 0.6, 2.28), (s * 0.42, 1.02, 2.28)], [0.025, 0.025], 5, black)
            b.box((s * 1.0, 1.25, 0.72), (0.12, 0.18, 0.05), black)
        b.tube([(-0.42, 1.02, 2.28), (0.42, 1.02, 2.28)], [0.025, 0.025], 5, black)
        b.tube([(0.9, 1.0, 1.0), (0.87, 1.2, 0.85), (0.80, 1.85, 0.52)], [0.035] * 3, 6, black)
    for k, (paint, roof) in enumerate((((0.50, 0.36, 0.18), (0.66, 0.60, 0.48)), ((0.03, 0.17, 0.18), (0.66, 0.60, 0.48)))):
        b = Build()
        paint = np.array(paint)
        base(b, paint)
        slab(b, 0.52, 1.12, (0.88, 2.04, -2.04), (0.92, 1.98, -2.02), paint)
        slab(b, 1.12, 1.70, (0.87, 0.90, -1.98), (0.76, 0.52, -1.90), glass)
        slab(b, 1.70, 1.76, (0.78, 0.56, -1.94), (0.74, 0.50, -1.90), np.array(roof))
        for z, e in ((0.86, -0.36), (0.02, 0.0), (-0.92, 0.0), (-1.95, 0.05)):  # pillars
            for s in (-1, 1):
                b.tube([(s * 0.875, 1.12, z), (s * 0.77, 1.71, z + e)], [0.055, 0.05], 4, paint)
        b.box((0, 0.88, -0.02), (1.88, 0.06, 1.7), np.array(roof))
        for s in (-1, 1):  # rack and load
            b.box((s * 0.70, 1.95, -0.55), (0.03, 0.03, 2.1), black)
            for z in (0.4, -0.5, -1.55):
                b.box((s * 0.70, 1.86, z), (0.03, 0.2, 0.03), black)
        b.box((0, 1.82, -0.55), (1.4, 0.03, 2.1), black)
        b.box((-0.25, 1.95, -0.2), (0.7, 0.22, 0.8), (0.30, 0.22, 0.11))
        b.box((0.42, 1.95, -0.9), (0.36, 0.24, 0.5), (0.50, 0.14, 0.02))
        b.tube([(0.15, 1.05, -2.10), (0.15, 1.05, -2.36)], [0.40, 0.40], 14, black)
        b.tube([(0.15, 1.05, -2.35), (0.15, 1.05, -2.375)], [0.22, 0.20], 10, (0.60, 0.57, 0.50))
        b.done("Lib_Wagon%d" % k, "Rubber")
    b = Build()  # pickup, loaded
    paint = np.array([0.42, 0.06, 0.03])
    base(b, paint)
    slab(b, 0.52, 1.10, (0.88, 2.04, 0.02), (0.92, 1.98, 0.02), paint)
    slab(b, 1.10, 1.66, (0.87, 0.90, 0.04), (0.76, 0.50, 0.10), glass)
    slab(b, 1.66, 1.73, (0.78, 0.54, 0.05), (0.74, 0.48, 0.09), paint)
    for s in (-1, 1):
        for z, e in ((0.86, -0.36), (0.09, 0.02)):
            b.tube([(s * 0.875, 1.10, z), (s * 0.77, 1.67, z + e)], [0.055, 0.05], 4, paint)
        b.box((s * 0.88, 0.86, -1.0), (0.08, 0.62, 2.06), paint)
        b.box((s * 0.93, 0.92, -1.0), (0.02, 0.16, 1.9), (0.66, 0.44, 0.06))  # painted flowers' band
        for k in range(6):
            b.box((s * 0.945, 0.92, -1.8 + 0.32 * k), (0.01, 0.10, 0.10), (0.04, 0.27, 0.29))
    b.box((0, 0.86, -2.03), (1.8, 0.62, 0.07), paint)
    b.box((0, 0.62, -1.0), (1.7, 0.10, 2.0), black)
    for k in range(7):
        x, z = -0.55 + 0.55 * (k % 3), -0.45 - 0.55 * (k // 3)
        b.tube([(x, 0.66, z), (x, 0.95, z), (x, 1.25, z), (x + 0.03, 1.36, z)], [0.22, 0.29, 0.25, 0.06], 8, np.array([0.50, 0.38, 0.22]) * (0.8 + 0.05 * k))
    b.done("Lib_Pickup", "Rubber")


def people():
    """UV.x: takes the colour of the clothes (0.5: the second colour). UV.y: how it swings when they walk, legs 0 and 1, arms 0.25 and 0.75."""
    Build = G["Build"]
    skin, white, shoe = np.array([0.30, 0.15, 0.08]), np.array([0.85, 0.85, 0.85]), np.array([0.06, 0.035, 0.02])

    def flat(b, n, y, by):  # a body is wider than it is deep
        for k in range(n, len(b.v)):
            b.v[k] = (b.v[k][0], b.v[k][1], b.v[k][2] * by)

    def head(b, y, turban=True):
        b.tube([(0, y - 0.24, 0), (0, y - 0.10, 0.01)], [0.055, 0.055], 7, skin, (0, 0.5), cap=False)
        b.tube([(0, y - 0.13, 0.02), (0, y - 0.09, 0.02), (0, y, 0.015), (0, y + 0.07, 0.01), (0, y + 0.12, 0)], [0.045, 0.085, 0.105, 0.095, 0.03], 9, skin, (0, 0.5))
        b.box((0, y - 0.01, 0.12), (0.03, 0.05, 0.03), skin, (0, 0.5))
        if turban:
            b.tube([(0, y - 0.115, 0.045), (0, y - 0.05, 0.05)], [0.05, 0.075], 7, (0.04, 0.03, 0.025), (0, 0.5))  # beard
            b.tube([(0, y + 0.03, -0.01), (0, y + 0.06, -0.01), (0, y + 0.13, -0.01), (0, y + 0.19, -0.01), (0, y + 0.20, -0.01)], [0.11, 0.155, 0.16, 0.10, 0.02], 10, white, (0.5, 0.5))
            b.box((0, y - 0.10, -0.13), (0.10, 0.28, 0.02), white, (0.5, 0.5))
    for kind in ("Man", "Sitter"):
        b = Build()
        up = 0.0 if kind == "Man" else -0.42
        n = len(b.v)
        b.tube([(0, y + up, 0) for y in ((0.52, 0.56, 0.95, 1.30, 1.42, 1.47) if not up else (0.86, 0.88, 0.98, 1.30, 1.42, 1.47))], [0.25, 0.25, 0.185, 0.215, 0.17, 0.06], 10, white, (1, 0.5))
        flat(b, n, 0, 0.68)
        n = len(b.v)
        b.tube([(0, 1.02 + up, 0), (0, 1.30 + up, 0), (0, 1.43 + up, 0)], [0.195, 0.224, 0.175], 10, (0.06, 0.045, 0.04), (0, 0.5), cap=False)  # waistcoat
        flat(b, n, 0, 0.70)
        for s, leg in ((-1, 0.0), (1, 1.0)):
            if not up:
                b.tube([(s * 0.09, 0.92, 0), (s * 0.10, 0.5, 0), (s * 0.10, 0.10, 0)], [0.12, 0.115, 0.07], 7, white * 0.92, (1, leg))
                b.box((s * 0.10, 0.045, 0.05), (0.09, 0.09, 0.25), shoe, (0, leg))
                b.tube([(s * 0.21, 1.40, 0), (s * 0.27, 1.14, 0.0), (s * 0.27, 0.90, 0.05)], [0.065, 0.06, 0.05], 6, white, (1, 0.75 if s < 0 else 0.25))
                b.tube([(s * 0.27, 0.90, 0.05), (s * 0.27, 0.80, 0.07)], [0.035, 0.03], 5, skin, (0, 0.75 if s < 0 else 0.25))
            else:
                b.tube([(s * 0.11, 0.52, -0.02), (s * 0.13, 0.53, 0.40), (s * 0.13, 0.46, 0.47), (s * 0.12, 0.08, 0.42)], [0.13, 0.12, 0.10, 0.07], 7, white * 0.92, (1, 0.5))
                b.box((s * 0.12, 0.045, 0.47), (0.09, 0.09, 0.25), shoe, (0, 0.5))
                b.tube([(s * 0.21, 0.98, 0), (s * 0.27, 0.76, 0.06), (s * 0.15, 0.62, 0.28)], [0.065, 0.06, 0.045], 6, white, (1, 0.5))
        head(b, 1.62 + up)
        b.done("Lib_" + kind, "Rubber")
    b = Build()  # long dress, shawl over the head, a pot on it
    n = len(b.v)
    b.tube([(0, 0.05, 0), (0, 0.10, 0), (0, 0.95, 0), (0, 1.28, 0), (0, 1.38, 0)], [0.27, 0.28, 0.17, 0.19, 0.12], 11, white, (1, 0.5), rib=0.03)
    flat(b, n, 0, 0.8)
    b.box((0, 0.03, 0.12), (0.22, 0.06, 0.22), shoe, (0, 0.5))
    head(b, 1.54, False)
    b.tube([(0, 0.72, -0.05), (0, 1.05, -0.04), (0, 1.33, -0.03), (0, 1.44, -0.03), (0, 1.56, -0.025), (0, 1.66, -0.02), (0, 1.69, -0.02)], [0.25, 0.245, 0.225, 0.13, 0.125, 0.09, 0.02], 11, white * 0.95, (0.5, 0.5))
    clay = np.array([0.40, 0.15, 0.065])
    b.tube([(0, y, -0.02) for y in (1.68, 1.75, 1.88, 1.98, 2.02, 2.06)], [0.07, 0.14, 0.17, 0.09, 0.065, 0.09], 10, clay, (0, 0.5))
    b.tube([(0.20, 1.30, 0.0), (0.30, 1.52, 0.02), (0.15, 1.84, 0.0)], [0.055, 0.05, 0.035], 6, white, (0.5, 0.5))
    b.done("Lib_Woman", "Rubber")
    for kind in ("Man", "Sitter", "Woman"):
        G["far_copy"](kind, 190)


def camel():
    b = G["Build"]()
    c = np.array([0.50, 0.29, 0.13])
    b.tube([(0, 1.45, -1.15), (0, 1.5, -0.95), (0, 1.55, -0.5), (0, 1.55, 0.1), (0, 1.5, 0.65), (0, 1.5, 0.95)], [0.10, 0.34, 0.44, 0.46, 0.40, 0.16], 12, c)
    b.tube([(0, 1.7, -0.2), (0, 2.05, -0.2), (0, 2.32, -0.2), (0, 2.42, -0.2)], [0.42, 0.33, 0.17, 0.03], 10, c * 0.85)
    b.tube([(0, 1.45, 0.75), (0, 1.25, 1.15), (0, 1.35, 1.5), (0, 1.8, 1.7), (0, 2.2, 1.78)], [0.27, 0.20, 0.16, 0.13, 0.12], 10, c)
    b.tube([(0, 2.18, 1.66), (0, 2.27, 1.82), (0, 2.22, 2.05), (0, 2.14, 2.26), (0, 2.12, 2.32)], [0.10, 0.145, 0.11, 0.085, 0.03], 9, c * 0.95)
    for x in (-0.09, 0.09):
        b.tube([(x, 2.36, 1.72), (x * 1.6, 2.5, 1.66)], [0.035, 0.008], 5, c * 0.7)
        for z, k in ((0.62, 1), (-0.78, -1)):
            b.tube([(x * 2.6, 1.4, z), (x * 2.7, 0.78, z + 0.04 * k), (x * 2.6, 0.72, z + 0.02), (x * 2.6, 0.12, z), (x * 2.6, 0.0, z + 0.04)], [0.17, 0.08, 0.085, 0.055, 0.10], 7, c * 0.9)
    b.tube([(0, 1.6, -1.1), (0, 1.2, -1.28), (0, 0.95, -1.27)], [0.035, 0.025, 0.05], 5, c * 0.6)
    b.tube([(0, 1.60, -0.72), (0, 1.62, -0.70), (0, 1.62, 0.32), (0, 1.60, 0.34)], [0.40, 0.475, 0.485, 0.42], 14, (0.50, 0.05, 0.04))  # saddle cloth
    b.tube([(0, 1.62, -0.50), (0, 1.62, 0.12)], [0.492, 0.498], 14, (0.65, 0.40, 0.06), cap=False)
    b.tube([(0, 2.0, -0.2), (0, 2.2, -0.2)], [0.42, 0.30], 12, (0.05, 0.27, 0.30))
    b.done("Lib_Camel", "Rubber")


def goat():
    b = G["Build"]()
    c = np.array([0.20, 0.11, 0.06])
    b.tube([(0, 0.62, -0.42), (0, 0.62, -0.3), (0, 0.60, 0.1), (0, 0.64, 0.34)], [0.06, 0.18, 0.20, 0.10], 8, c)
    b.tube([(0, 0.66, 0.28), (0, 0.88, 0.45), (0, 0.92, 0.52)], [0.10, 0.07, 0.06], 7, c)
    b.tube([(0, 0.94, 0.44), (0, 0.93, 0.56), (0, 0.86, 0.72)], [0.05, 0.075, 0.035], 7, (0.55, 0.48, 0.38))
    for x in (-0.04, 0.04):
        b.tube([(x, 0.98, 0.48), (x * 1.8, 1.10, 0.42), (x * 2.4, 1.13, 0.32)], [0.018, 0.013, 0.003], 4, (0.10, 0.08, 0.06))
        for z in (-0.28, 0.24):
            b.tube([(x * 2.4, 0.55, z), (x * 2.4, 0.0, z)], [0.045, 0.024], 5, c * 0.7)
    b.done("Lib_Goat", "Rubber")


def neem():  # the shade tree of every yard
    import bpy
    b = G["Build"]()
    bark = np.array([0.17, 0.10, 0.055])
    b.tube([(0, -0.3, 0), (0.05, 0.9, 0), (-0.05, 1.9, 0.05), (0.0, 2.6, 0.0)], [0.34, 0.25, 0.21, 0.17], 9, bark, (0, 0))
    r = np.random.default_rng(9)
    heads = [(0, 4.5, 0, 1.55)]
    for k in range(9):
        a = k * 2.399
        d = 1.25 + 0.55 * (k % 3) / 2 + 0.2 * r.random()
        heads.append((d * math.sin(a), 3.35 + 0.42 * (k % 4), d * math.cos(a), 1.02 + 0.32 * r.random()))
        b.tube([(0, 2.3, 0), (heads[-1][0] * 0.5, 2.9, heads[-1][2] * 0.5), heads[-1][:3]], [0.13, 0.09, 0.03], 5, bark, (0, 0), cap=False)
    for x, y, z, s in heads:
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=2, radius=1)
        ob = bpy.context.object
        G["rocky"](ob, 0.42, 1.7, float(x * 3 + y + z), 0.25)
        me = ob.data
        v = np.array([(q.co.x, q.co.z, -q.co.y) for q in me.vertices])
        green = np.array([0.10, 0.165, 0.035]) * (0.55 + 0.35 * (v[:, 1:2] + 1)) * r.uniform(0.85, 1.15)
        b.add(v * (s, s * 0.72, s) + (x, y, z), [tuple(p.vertices) for p in me.polygons], green, [(0, 0.5)] * len(v))
        bpy.data.objects.remove(ob)
    b.done("Lib_Neem", "Plant")
    G["far_copy"]("Neem", 260)
    G["far_copy"]("Palm0", 190)
    G["far_copy"]("Palm1", 190)


# ---------------- All of it ----------------
def build():
    library()
    free = Free()
    mosque()
    chowk()
    bazaar()
    n = houses(free)
    clutter(free)
    details(free)
    adda()
    folk()
    line = np.array([(MID[0] + MID[2] * np.sign(math.cos(a)) * abs(math.cos(a)) ** (2 / 2.4), MID[1] + MID[3] * np.sign(math.sin(a)) * abs(math.sin(a)) ** (2 / 2.4)) for a in np.linspace(0, 2 * math.pi, 2000, endpoint=False)])
    ring = G["even"](line, 4.0)
    gates = []
    for k in (0, 1):  # where the two roads go through the wall
        p = STREETS[k][1]
        i = int(np.argmax(shell(p[:, 0], p[:, 1]) < 1.0))
        t = tangents(p)[i]
        gates.append(p[i])
        gate(p[i][0], p[i][1], math.atan2(-t[0], -t[1]), 11.5, 9.0, MUD * 1.2, "SEHRABAD")
    paths = [s[1] for s in STREETS]

    def keep(x, z):
        if min(math.hypot(x - g[0], z - g[1]) for g in gates) < 9.6:
            return False
        return min(np.hypot(p[:, 0] - x, p[:, 1] - z).min() for p in paths) > 7.0
    wall_ring(ring, 4.8, 1.3, MUD * 1.08, (2.5, 6.8), keep, 46)
    fort()
    village()
    floors()
    for (layer, a, b), bits in OUT.items():
        uv, v = np.array(bits.uv, float), np.array(bits.v)
        if layer != "Cloth":
            uv[:, 0] = np.where(uv[:, 0] > 0, uv[:, 0], -lamplight(v))
        G["mesh"]("%s_%d_%d" % ({"Town": "Town", "Bits": "TownBits", "Goods": "TownGoods", "Cloth": "TownCloth"}[layer], a, b), v, bits.f, "Cloth" if layer == "Cloth" else "Adobe", np.array(bits.c), uv)
    print("town: %d houses, %d blocks, %d lamps, %d pieces" % (n, len(BOXES), len(LAMPS), len(OUT)))


def data(fmt):
    out = "# The town. Streets: half width, then the points of its middle\nstatic func streets() -> Array:\n\treturn [\n"
    for half, p, y in STREETS:
        q = p[::4] if (len(p) - 1) % 4 == 0 else np.vstack([p[::4], p[-1:]])
        h = floor(q[:, 0], q[:, 1]) if y is None else np.interp(np.hypot(*(q - p[0]).T), np.hypot(*(p - p[0]).T), y)
        out += "\t\t[%.1f, PackedFloat32Array([%s])],\n" % (half, fmt(np.stack([q[:, 0], h, q[:, 1]], 1).ravel()))
    out += "\t]\n# x, foot, z, yaw, wide, high, deep of each house and wall\nstatic func blocks() -> PackedFloat32Array:\n\treturn PackedFloat32Array([%s])\n" % fmt([v for b in BOXES for v in b])
    out += "static func lamps() -> PackedFloat32Array:\n\treturn PackedFloat32Array([%s])\n" % fmt([v for l in GLOW for v in l])
    out += "# who stands or sits: kind -> x, y, z, yaw, size of each\nstatic func folk() -> Dictionary:\n\treturn {\n"
    for kind in sorted({p[0] for p in FOLK}):
        out += "\t\t%s = PackedFloat32Array([%s]),\n" % (kind, fmt([float(v) for p in FOLK if p[0] == kind for v in p[1:]]))
    out += "\t}\n# where people walk: x, y, z every 4 m\nstatic func walks() -> Array:\n\treturn [\n"
    for w in WALKS:
        out += "\t\tPackedFloat32Array([%s]),\n" % fmt([v for p in w for v in p])
    out += "\t]\n"
    out += "# text, place, yaw, height of the letters\nstatic func signs() -> Array:\n\treturn [\n"
    for s in SIGNS:
        out += '\t\t["%s", Vector3(%.2f, %.2f, %.2f), %.3f, %.2f],\n' % s
    return out + "\t]\n"
