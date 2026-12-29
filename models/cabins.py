# The cockpits of every car but SHAHEEN: one set of furniture that fits itself to the cabin, and a style for each car at the end.
# Built by cockpits.py, which moves each car so that its driver's eye is at cockpits.STD: all numbers here are metres from there.
import math

import bmesh
import bpy
import numpy as np
from mathutils import Vector

from cockpits import HIDE, hexagon, islands, lining, mirror, pedals, screen, seat, side_glass, smooth, strip, windscreen
from desert_cars import part
from hypercars import PI, TOP, Skin, bar, box, lathe, lettering, loft, mat, obj, plate, spline

X, Z = Vector((1, 0, 0)), Vector((0, 0, 1))


# ---------------- tools ----------------
def rod(bm, pts, r, seg=8):  # a round tube through points
    pts = [Vector(p) for p in pts]
    rings = []
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]).normalized()
        u = t.cross(Vector((.13, .21, .97)) if abs(t.z) < .9 else X).normalized()
        v = t.cross(u)
        rings.append([p + (u * math.cos(2 * PI * k / seg) + v * math.sin(2 * PI * k / seg)) * r for k in range(seg)])
    loft(bm, rings)


def ball(bm, c, r, squash=1.0, seg=14):
    lathe(bm, c, Z, [(-r * squash * math.cos(PI * k / 8), r * math.sin(PI * k / 8)) for k in range(9)], 0, seg)


def squircle(w, h, p, n=28):  # half sizes; p = 2 an ellipse, 8 nearly a box
    f = lambda v: math.copysign(abs(v) ** (2 / p), v)
    return [(w * f(math.cos(2 * PI * k / n)), h * f(math.sin(2 * PI * k / n))) for k in range(n)]


def facing(look):  # right, up and out of a flat thing, for who looks at it: the same as cockpits.screen()
    n = Vector(look).normalized()
    x = Z.cross(n).normalized()
    return x, n.cross(x), n


def slab(bm, c, axes, w, h, d, p=8):  # a rounded plate, its front at c
    x, y, n = axes
    ring = lambda k, z: [c + x * a * k + y * b * k + n * z for a, b in squircle(w / 2, h / 2, p)]
    loft(bm, [ring(1, -d), ring(1, -.002), ring(.985, 0)])


class Cabin:
    """The bare cabin as rays find it: the sill of the side windows, how wide it is at each place, where the windscreen stands."""

    def __init__(self, car, S):
        self.D, self.floor, self.S = S.get("D", -.36), S.get("floor", .20), S
        find = lambda names: Skin([car[n] for n in names if n in car])
        self.glass, self.solid, self.body = find(S["glass"]), find(S["solid"]), find(S["solid"][:1])
        self.shell = find(S["glass"] + S.get("roof", []))
        self.cowl = S["cowl"] - (S["eye"][2] - .955)
        self._front = {}
        if not S["glass"]:  # an open car: its style gives the numbers
            self.end, (self.sill, self.width, front) = .62, (lambda y, v=v: v for v in S["tub"])
            self.front, self.pane = lambda x: front(0), lambda y: 0
            return
        self.end = 1.25 if S.get("rear") == "bench" else .62
        ys = [y for y in (-.62, -.50, -.36, -.18, .0, .2, .4, .62, .9, 1.25) if y <= self.end]
        low, wide, pane = [], [], []
        for y in ys:
            z = next((z for z in np.arange(.60, 1.14, .008) if (h := self._ray(self.glass, 0, y, z)) and h.x < -.42), None)
            low.append(z)
        near = lambda i: min((abs(j - i), v) for j, v in enumerate(low) if v is not None)[1]
        low = [near(i) if v is None else v for i, v in enumerate(low)]
        low = [float(np.median(low[max(0, i - 1):i + 2])) for i in range(len(low))]
        mid = float(np.median(low))
        low = [min(max(v, mid - .05), mid + .05) for v in low]
        for y, z in zip(ys, low):
            g = self._ray(self.glass, 0, y, z + .02)
            walls = [-h.x for k in np.arange(self.floor + .14, z - .01, .04) if (h := self._ray(self.solid, -.22, y, k))]
            pane.append(-g.x if g and g.x < -.42 else 0)
            wide.append(min([-g.x if g and g.x < -.42 else 9.0] + walls))
        for i, v in enumerate(wide):
            if v > 2:
                wide[i] = min(w for w in wide if w < 2)
        wide[1:-1] = [float(np.median(wide[i - 1:i + 2])) for i in range(1, len(wide) - 1)]
        self.sill = spline(ys, [z - .012 for z in low])
        self.width = spline(ys, [w - .012 for w in wide])
        self.pane = spline(ys, [p + .02 for p in pane])  # the glass may stand further out than the door's lining
        print("  cabin sill", [round(z, 2) for z in low], "width", [round(w, 2) for w in wide], "cowl %.2f front %.2f %.2f %.2f" % (self.cowl, self.front(0), self.front(.36), self.front(.6)))

    @staticmethod
    def _ray(skin, x, y, z, d=(-1, 0, 0)):
        return skin.tree.ray_cast(Vector((x, y, z)), Vector(d))[0]

    def front(self, x):  # y where the windscreen meets the bonnet
        x = round(abs(x), 3)
        if x not in self._front:
            hits = [h.y for z in (.03, .05) if (h := self._ray(self.shell, -x, -.30, self.cowl + z, (0, -1, 0))) and h.y > -1.35]
            y = max(hits) if hits else self._front.get(max(self._front, default=0), -.9)
            self._front[x] = min(max([y] + [v for k, v in self._front.items() if k < x]), -.60)
        return self._front[x]

    def under(self, x, y):
        h = self.body.on((x, y, 2), TOP)
        return h.z if h else 0

    def frame(self, x, z):  # a place on the face of the dashboard, seen from the seats: point, right, up, out
        P = self.section(x)
        best = max((a[0] + (b[0] - a[0]) * (z - a[1]) / (b[1] - a[1]) for a, b in zip(P, P[1:]) if min(a[1], b[1]) <= z <= max(a[1], b[1]) and a[1] != b[1]), default=-.45)
        return Vector((x, best, z)), -X, Z, Vector((0, 1, 0))


# ---------------- dashboard ----------------
# Its section from the windscreen to the knees: y, z, what covers the piece that ends there. rise and wrap change it over the width (0..1).
hump = lambda a, at, w: math.exp(-((a - at) / w) ** 2)
DASH = {
    "roll": dict(p=[(-.560, .782, 0), (-.500, .780, "soft"), (-.462, .768, "soft"), (-.443, .745, "soft"), (-.450, .724, "soft"), (-.455, .718, "dark"), (-.452, .660, "band"), (-.446, .652, "leather"), (-.424, .640, "leather"), (-.418, .612, "leather"), (-.432, .585, "leather"), (-.480, .562, "leather"), (-.720, .565, "leather")]),
    "wave": dict(p=[(-.560, .782, 0), (-.500, .784, "leather"), (-.466, .776, "leather"), (-.448, .756, "leather"), (-.452, .738, "leather"), (-.455, .734, "alu"), (-.440, .664, "band"), (-.436, .659, "alu"), (-.412, .648, "leather"), (-.402, .620, "leather"), (-.414, .588, "leather"), (-.470, .560, "leather"), (-.720, .565, "leather")], rise=lambda a: .012 * hump(a, .5, .3) - .010 * hump(a, 0, .2), wrap=lambda a: .05 * a ** 4),
    "brow": dict(p=[(-.560, .776, 0), (-.500, .780, "soft"), (-.452, .770, "soft"), (-.440, .752, "soft"), (-.462, .738, "soft"), (-.466, .734, "dark"), (-.462, .650, "band"), (-.440, .642, "leather"), (-.426, .620, "leather"), (-.436, .588, "leather"), (-.480, .562, "leather"), (-.720, .565, "leather")], rise=lambda a: .024 * hump(a, .5, .30)),
    "slab": dict(p=[(-.560, .782, 0), (-.480, .782, "soft"), (-.462, .776, "soft"), (-.458, .708, "band"), (-.458, .703, "dark"), (-.500, .700, "dark"), (-.500, .660, "dark"), (-.450, .656, "soft"), (-.444, .640, "soft"), (-.446, .560, "leather"), (-.480, .545, "leather"), (-.720, .555, "leather")]),
    "tier": dict(p=[(-.560, .786, 0), (-.490, .788, "leather"), (-.460, .778, "leather"), (-.450, .764, "leather"), (-.456, .757, "alu"), (-.448, .690, "band"), (-.444, .684, "alu"), (-.420, .676, "seat"), (-.402, .652, "seat"), (-.404, .612, "seat"), (-.430, .580, "seat"), (-.480, .560, "leather"), (-.720, .565, "leather")], wrap=lambda a: .035 * a ** 4),
    "wing": dict(p=[(-.560, .780, 0), (-.500, .782, "leather"), (-.452, .770, "leather"), (-.434, .752, "leather"), (-.436, .740, "leather"), (-.470, .722, "alu"), (-.474, .670, "band"), (-.462, .650, "seat"), (-.436, .634, "seat"), (-.430, .606, "seat"), (-.446, .580, "seat"), (-.500, .560, "seat"), (-.720, .565, "seat")], rise=lambda a: .008 * hump(a, .5, .25) - .022 * a ** 4, wrap=lambda a: .060 * a ** 3),
    "panel": dict(p=[(-.560, .770, 0), (-.500, .772, "soft"), (-.478, .766, "soft"), (-.470, .758, "band"), (-.462, .600, "band"), (-.466, .590, "band"), (-.500, .588, "dark"), (-.720, .590, "dark")]),
    "wedge": dict(p=[(-.560, .782, 0), (-.490, .776, "soft"), (-.446, .764, "soft"), (-.438, .752, "soft"), (-.476, .742, "dark"), (-.456, .650, "band"), (-.440, .642, "soft"), (-.436, .610, "soft"), (-.460, .578, "leather"), (-.520, .560, "leather"), (-.720, .565, "leather")], rise=lambda a: -.018 * a ** 2),
}


def dashboard(det, C, S):
    kind = DASH[S["dash"]]
    rise, wrap = kind.get("rise", lambda a: 0), kind.get("wrap", lambda a: 0)
    W = C.width(-.45) + .004

    def section(x):
        a = min(1.0, abs(x) / W)
        return [(y + wrap(a), z + rise(a) * smooth(.60, .76, z)) for y, z, _ in kind["p"]]
    C.section, C.W = section, W
    xs = [W * k / 18 for k in range(-18, 19)]
    rows, top = [], []
    for x in xs:
        P = section(x)
        f = C.front(x) - .035
        y1, z1 = P[0]
        ys = [f + (y1 - f) * k / 6 for k in range(7)]
        base = C.cowl + .012
        top.append([(x, y, max(base + (z1 - base) * (k / 6) ** .7, C.under(x, y) + .008 if y < f + S.get("cover", .11) else 0)) for k, y in enumerate(ys)])
        rows.append([(x, y, z) for y, z in P])
    strip(det[kind["p"][1][2]], top)
    i = 1
    while i < len(kind["p"]):  # one sheet for each run of the same material
        j = i
        while j + 1 < len(kind["p"]) and kind["p"][j + 1][2] == kind["p"][i][2]:
            j += 1
        strip(det[kind["p"][i][2]], [r[i - 1:j + 1] for r in rows])
        i = j + 1
    if S.get("seam", True):
        for a, b in zip(rows, rows[1:]):
            bar(det["accent"], Vector(a[1]) + Vector((0, .012, .0005)), Vector(b[1]) + Vector((0, .012, .0005)), .0035, .002)
    if S.get("light"):
        k = next(k for k, q in enumerate(kind["p"]) if q[2] == "band")
        for a, b in zip(rows, rows[1:]):
            if abs(a[0][0]) > .13 and abs(b[0][0]) > .13:
                bar(det["glow"], Vector(a[k]) + Vector((0, .002, -.002)), Vector(b[k]) + Vector((0, .002, -.002)), .004, .004)


# ---------------- instruments ----------------
RPM, KMH = 0, 1
GAUGES = {  # right, up, radius, what it shows (in heights of the display); how wide it is; its texts
    "twin": dict(g=[(-.53, 0, .47, RPM), (.53, 0, .47, KMH)], wide=2.10, text=dict(gear=(-.53, -.27, .20, 0), odo=(.53, -.28, .12, 0), cruise=(0, .41, .09, 0), note=(0, -.42, .11, 0))),
    "tach": dict(g=[(0, 0, .49, RPM), (.84, -.05, .38, KMH)], wide=2.46, text=dict(speed=(0, -.27, .20, 0), gear=(-.84, .08, .36, 0), odo=(-.82, -.24, .095, 0), cruise=(-.84, -.41, .11, 0), note=(-.84, .40, .11, 0))),
    "speedo": dict(g=[(0, 0, .49, KMH), (-.84, -.05, .38, RPM)], wide=2.46, text=dict(odo=(0, -.29, .11, 0), gear=(.84, .08, .36, 0), cruise=(.86, -.13, .10, 0), note=(.84, .40, .11, 0))),
    "arcs": dict(g=[(-.86, 0, .46, RPM), (.86, 0, .46, KMH)], wide=2.70, text=dict(gear=(-.86, .02, .36, 0), speed=(.86, .02, .235, 0), unit=(.86, -.18, .09, 0), odo=(0, -.34, .12, 0), cruise=(0, .02, .13, 0), note=(0, .32, .12, 0))),
}
GAUGES["five"] = dict(g=[(0, 0, .49, RPM), (.84, -.04, .37, KMH)], wide=3.40, more=[(-.84, -.04, .37, None), (-1.40, -.12, .21, "OIL"), (1.40, -.12, .21, "FUEL")], text=dict(speed=(0, -.27, .20, 0), gear=(-.84, .06, .32, 0), odo=(-.84, -.22, .085, 0), cruise=(-1.40, .25, .09, 0), note=(1.40, .25, .09, 0)))
FLAT = {
    "race": dict(wide=2.0, text=dict(speed=(-.64, .06, .32, 0), unit=(-.64, -.20, .11, 0), gear=(0, -.08, .62, 0), cruise=(.66, .10, .105, 0), odo=(.66, -.12, .095, 0), note=(.64, -.32, .12, 0))),
    "bars": dict(wide=2.30, text=dict(speed=(-.34, -.20, .44, 0), unit=(.10, -.32, .12, -1), gear=(.72, -.16, .40, 0), cruise=(-1.05, -.44, .10, -1), odo=(.42, -.44, .11, 0), note=(-1.05, -.05, .11, -1))),
}


def ring_text(det, c, ax, r, words, size, key="sign", sweep=120):
    x, y, n = ax
    for i, t in enumerate(words):
        a = math.radians(-sweep + 2 * sweep * i / (len(words) - 1))
        p = c + (x * math.sin(a) + y * math.cos(a)) * r + n * .0012
        lettering(det[key], t, size, lambda u, v: p + x * u + y * v)


def cluster(det, M, C, S, at=None, look=None, parent=None):
    """The display before the driver and what stands round it. Returns what the game must know to draw it."""
    Q = dict(dict(kind="twin", h=.135, z=.722, hood="arch", rim="alu"), **S["cluster"])
    lay = GAUGES.get(Q["kind"]) or FLAT[Q["kind"]]
    h, w = Q["h"], Q["h"] * lay["wide"]
    c = Vector(at or (C.D, -.45, Q["z"]))
    ax = facing(look or (Vector((C.D, .22, .955)) - c))
    x, y, n = ax
    slope = y.y / y.z
    if not at:  # its lowest and highest corner stand clear of the face of the dashboard
        c.y = max(C.frame(C.D, c.z + k * h * .125)[0].y - k * h * .125 * slope for k in range(-4, 5)) + .010
    screen("Screen_Cluster", c, n, w, h, M)
    top, revs = S["top"], S.get("revs", 8)
    if "g" in lay:
        for gx, gy, r, what in lay["g"]:
            o = c + x * gx * h + y * gy * h
            if Q["rim"]:
                lathe(det[Q["rim"]], o, n, [(0, r * h * 1.05), (.007, r * h * 1.04), (.006, r * h * .99), (.0008, r * h * .97)], 0, 40)
            if Q["kind"] != "arcs" or r > .4:
                step = 1 if revs <= 9 else 2
                words = [str(k) for k in range(0, revs + 1, step)] if what == RPM else [str(k) for k in range(0, top + 1, S["step"])]
                ring_text(det, o, ax, r * h * (.71 if Q["kind"] != "arcs" else .70), words, r * h * (.23 if len(words) < 9 else .19), Q.get("ink", "sign"))
    for gx, gy, r, word in lay.get("more", []):  # round ones that stand still
        o = c + x * gx * h + y * gy * h
        lathe(det[Q["rim"]], o, n, [(0, r * h * 1.05), (.006, r * h * 1.04), (.005, r * h * .98), (.0008, r * h * .95)], 0, 32)
        if word:
            idle(det, o, ax, r * h * .95, word, Q.get("ink", "sign"), "accent", .5)
    if Q["hood"] in ("arch", "box"):
        p = 2.7 if Q["hood"] == "arch" else 7

        def hood(k, deep, lip=0.0, drop=0.0):  # deep: m behind the display; lip: how much of the overhang
            return [Vector((c.x + a * k, c.y + b * k * slope - deep + lip * (.014 + .044 * smooth(-h / 2, h / 2, b)), c.z + b * k - drop)) for a, b in squircle(w / 2 + .020, h / 2 + .016, p, 36)]
        key = Q.get("skin", "soft")
        loft(det[key], [hood(.92, .26, 0, .040), hood(.96, .16, 0, .010), hood(1.0, .05), hood(1.0, 0, .92), hood(.985, 0, 1)], cap=False)
        loft(det["gloss"], [hood(.985, 0, 1), hood(.955, 0, .93), hood(.94, .004)], cap=False)
        loft(det["accent" if S.get("seam", True) else "gloss"], [hood(1.003, 0, .72), hood(1.003, 0, .80)], cap=False)
        loft(det["dark"], [hood(.95, .003), hood(.3, .003)])
    elif Q["hood"] == "tubes":  # each dial at the end of a tube of its own
        for gx, gy, r, _ in lay["g"]:
            o = c + x * gx * h + y * gy * h
            lathe(det["soft"], o, n, [(-.16, r * h * 1.10), (.030, r * h * 1.16), (.036, r * h * 1.12)], 0, 32)
            lathe(det["gloss"], o, n, [(.036, r * h * 1.12), (.004, r * h * 1.04)], 0, 32)
        slab(det["dark"], c - n * .002, ax, w * .96, h * .94, .03)
    elif Q["hood"] == "tablet":  # a sheet of glass that stands free
        slab(det["gloss"], c - n * .0012, ax, w + .016, h + .014, .014, 9)
        slab(det["alu"], c - n * .0045, ax, w + .020, h + .018, .008, 9)
        bar(det["gloss"], c - n * .012 - y * h * .3, c - n * .07 - y * h * .55, .09, .02)
    text = {k: list(v) for k, v in lay["text"].items()}
    return dict(dial="gauge" if "g" in lay else Q["kind"], arcs=Q["kind"] == "arcs", g=lay.get("g", []), top=top, revs=revs, steps=[revs, top // S["step"]], tint=S["tint"], face=S.get("face", (.012, .013, .016)), text=text)


# ---------------- steering ----------------
def steering(M, c, n, r, badge, shape="round", tube=.0145, spokes=((90, "blade"), (270, "blade"), (180, "blade")), hub="round", dish=.0, rim="leather", grip=None, mark=None, keys=False, spoke="carbon", trim="alu", ink="accent"):
    """spokes: degrees clockwise from the top, and their kind. `dish` m the hub lies deeper than the rim."""
    c, n = Vector(c), Vector(n).normalized()
    u = -X
    v = u.cross(n).normalized()
    v = -v if v.z < 0 else v
    P = lambda x, y, z=0.0: c + u * x + v * y + n * z
    det = {k: bmesh.new() for k in M}

    def reach(a):
        if shape == "flat":
            d = abs(a % (2 * PI) - PI)
            return r * (math.cos(.62) / math.cos(d) if d < .62 else 1.0)
        if shape == "yoke":
            s, q = abs(math.sin(a)), abs(math.cos(a))
            return r / (s ** 5 + (q / .60) ** 5) ** .2
        return r

    def ring(a, k=1.0):
        out = Vector((math.sin(a), math.cos(a)))
        hands = max(0.0, 1 - abs(abs((a + PI) % (2 * PI) - PI) - 1.35) / .55)
        w, d = (tube + .0025 * hands) * k, (tube * 1.2 + .002 * hands) * k
        q = reach(a)
        return [P(*(out * (q + w * math.cos(b))), d * math.sin(b)) for b in (2 * PI * k / 10 for k in range(10))]
    cuts = [(0, 2 * PI, rim)] if not grip else [(.0, .85, rim), (.85, 1.95, grip), (1.95, 2 * PI - 1.95, rim), (2 * PI - 1.95, 2 * PI - .85, grip), (2 * PI - .85, 2 * PI, rim)]
    for a0, a1, k in cuts:
        m = max(4, round((a1 - a0) / .11))
        loft(det[k], [ring(a0 + (a1 - a0) * j / m, 1.03 if k == grip else 1.0) for j in range(m + 1)], cap=False)
    if mark:
        loft(det[mark], [ring(a, 1.04) for a in (-.06, 0, .06)])
    for deg, kind in spokes:
        a = math.radians(deg)
        d, e = Vector((math.sin(a), math.cos(a))), Vector((math.cos(a), -math.sin(a)))
        end = reach(a) - .004

        def bit(q, w, thick, off=0.0, lift=0.0):  # a cut through the spoke, q from the hub outwards
            z = -dish * (1 - smooth(.04, end, q)) + lift
            return [P(*(d * q + e * (off + s * w)), z + t * thick) for s, t in ((-1, -1), (1, -1), (1, 1), (-1, 1))]
        if kind == "thin":
            for off in (-.011, .011):
                loft(det[spoke], [bit(q, .0045, .0035, off * (1 - .3 * q / end)) for q in (.02, .06, .10, end)])
        elif kind == "pair":  # a frame with a gap
            for s in (-1, 1):
                loft(det[spoke], [bit(q, .007, .005, s * (.018 - .006 * q / end)) for q in (.02, .06, .10, end)])
        else:
            half = dict(blade=.017, wide=.028, holes=.018, slot=.019)[kind]
            loft(det[spoke], [bit(q, half * (1.25 - .35 * smooth(.04, end, q)), .0045) for q in (.02, .05, .08, .11, end)])
            if kind == "holes":
                for q in (.062, .088, .114):
                    if q < end - .02:
                        lathe(det["dark"], P(*(d * q), -dish * (1 - smooth(.04, end, q)) + .0046), n, [(0, .0095 - q * .02), (.0006, 0)], 0, 14)
            elif kind == "slot":
                loft(det["dark"], [bit(q, .006, .0006, 0, .0048) for q in (.055, .08, end - .03)])
            elif kind == "wide":
                loft(det[trim], [bit(q, .016, .0010, 0, .0050) for q in (.062, .09, end - .012)])
    lay = -dish
    if hub == "pad":
        ring2 = lambda k, z: [P(x, y - .004, lay + z) for x, y in squircle(.062 * k, .046 * k, 3.2)]
        loft(det["leather"], [ring2(.95, -.028), ring2(1.0, -.004), ring2(1.0, .010), ring2(.90, .019), ring2(.55, .023)])
    elif hub == "hex":
        ring2 = lambda k, z: [p + n * (lay + z) for p in hexagon(P(0, 0), u, v, .046 * k)]
        loft(det["gloss"], [ring2(1, -.02), ring2(1, .008), ring2(.86, .012), ring2(.4, .012)])
    elif hub == "plate":
        ring2 = lambda k, z: [P(x * k, y * k, lay + z) for x, y in squircle(.092, .070, 5)]
        loft(det["carbon"], [ring2(.9, -.016), ring2(1, -.004), ring2(1, .004), ring2(.95, .008)])
    elif hub == "shield":
        ring2 = lambda k, z: [P(x * k, y * k, lay + z) for x, y in ((-.044, .034), (0, .040), (.044, .034), (.042, -.010), (0, -.050), (-.042, -.010))]
        loft(det["leather"], [ring2(.95, -.026), ring2(1, -.004), ring2(1, .010), ring2(.88, .018), ring2(.5, .020)])
    else:
        lathe(det["leather" if hub == "round" else "gloss"], P(0, 0, lay), n, [(-.02, .044), (.004, .043), (.012, .036), (.015, .024), (.015, 0)], 0, 24)
    lift = dict(pad=.0235, hex=.0125, shield=.0205).get(hub, .0155)
    if hub != "plate":
        lathe(det[trim], P(0, 0, lay + lift - .001), n, [(0, .0195), (.003, .0190), (.003, .0165), (.001, .016)], 0, 24)
        lettering(det[ink], badge, .019 if len(badge) < 3 else .0125, lambda x, y: P(x, y, lay + lift + .0006))
    lathe(det["gloss"], P(0, 0, lay - .022), n, [(-.045, .030), (0, .036)], 0, 14)
    if keys:
        for s in (-1, 1) if keys is True else ():
            q = .082 if hub == "pad" else .070
            for j in range(3):
                lathe(det["gloss"], P(s * (q + j * .018), .002, .001 - dish * .5), n, [(0, .0078), (.006, .0066), (.006, 0)], 0, 10)
                lathe(det["sign"], P(s * (q + j * .018), .002, .0072 - dish * .5), n, [(0, .0022), (.0004, 0)], 0, 6)
    if keys == "race":  # rotary knobs and coloured buttons round a display
        for x, y, k in ((-.078, -.036, "red"), (.078, -.036, "sign"), (-.080, .034, "accent"), (.080, .034, "red"), (-.080, .012, "sign"), (.080, .012, "glow"), (-.080, -.012, "glow"), (.080, -.012, "accent")):
            lathe(det[k], P(x, y, .006), n, [(0, .0080), (.007, .0068), (.007, 0)], 0, 12)
        for x in (-.048, 0, .048):
            knob(det, P(x, -.050, .008), n, .0125, .012)
    part("SteerWheel", c, M, n, **{k: b for k, b in det.items() if b.faces})


def column(det, M, S, C, c, n, r):  # what holds the wheel, its stalks and paddles
    n = Vector(n).normalized()
    up = (-X).cross(n).normalized()
    up = -up if up.z < 0 else up
    dish = S["wheel"].get("dish", 0)
    lathe(det["soft" if S.get("seam", True) else "gloss"], c, n, [(-.24, .050), (-.12, .044), (-.055 - dish, .038), (-.050 - dish, 0)], 0, 14)
    P = lambda x, y, z: c - X * x + up * y + n * z
    for s, on in ((-1, True), (1, True)):
        if S.get("stalks", True):
            tip = P(s * r * .92, .012, -.070)
            bar(det["gloss"], P(s * .03, -.008, -.085), tip, .013, .010)
            lathe(det["alu"], tip, -X * s, [(-.022, .0085), (0, .0085), (.002, 0)], 0, 10)
        if S.get("paddles"):
            blade, word = bmesh.new(), bmesh.new()
            plate(blade, [P(s * x, y, -.040 - dish * .4) for x, y in ((.050, .012), (.090, .030), (.112, .080), (.134, .088), (.138, .026), (.124, -.036), (.098, -.048), (.060, -.014))], n, .005)
            lettering(word, "+" if s > 0 else "-", .030, lambda a, b: P(s * .120 + a, .056 + b, -.0365 - dish * .4))
            part("Paddle_Up" if s > 0 else "Paddle_Down", P(s * .050, 0, -.040 - dish * .4), M, up, **{S["paddles"]: blade, "sign": word})


# ---------------- air, screens, switches ----------------
def vent(det, kind, C, x, z, r):
    p, rt, up, out = C.frame(x, z)
    ax = (rt, up, out)
    if kind == "hex":
        from cockpits import vent as hexvent
        hexvent(det, p, (0, 1, .1), r)
    elif kind in ("round", "jet", "bullseye"):
        lathe(det["alu"], p, out, [(-.004, r), (.008, r), (.010, r * .90), (.002, r * .84)], 0, 24)
        lathe(det["dark"], p, out, [(.002, r * .85), (-.004, r * .6), (-.004, 0)], 0, 24)
        if kind == "jet":  # a turbine
            for k in range(8):
                d = rt * math.cos(k * PI / 4) + up * math.sin(k * PI / 4)
                bar(det["alu"], p + d * r * .2 + out * .001, p + d * r * .82 + out * .001, .006, .002)
            lathe(det["accent"], p, out, [(0, r * .24), (.007, r * .16), (.007, 0)], 0, 16)
        elif kind == "bullseye":  # a polished ball that turns
            lathe(det["alu"], p, out, [(-.003, r * .70), (.006, r * .60), (.009, r * .40), (.003, r * .36)], 0, 20)
            for k in (-1, 0, 1):
                bar(det["gloss"], p + up * k * r * .22 - rt * r * .34 + out * .004, p + up * k * r * .22 + rt * r * .34 + out * .004, .005, .003)
        else:
            for k in (-2, -1, 0, 1, 2):
                w = r * .84 * math.sqrt(1 - (k * .32) ** 2)
                bar(det["gloss"], p + up * k * r * .30 - rt * w, p + up * k * r * .30 + rt * w, .008, .0025)
    else:  # slats in a frame
        slab(det["gloss"], p + out * .006, ax, r * 3.0, r * 1.5, .012, 7)
        slab(det["dark"], p + out * .0068, ax, r * 2.8, r * 1.3, .004, 7)
        for k in (-1, 0, 1):
            bar(det["alu" if k == 0 and kind == "chrome" else "soft"], p + up * k * r * .40 - rt * r * 1.36 + out * .008, p + up * k * r * .40 + rt * r * 1.36 + out * .008, .006, .004)
        bar(det["gloss"], p - up * r * .5 + out * .010, p + up * r * .5 + out * .010, .008, .005)


def lamp(det, M, p, u, up, out, r=.0185, ring="alu"):  # the ENGINE START button; it glows in the game
    lathe(det[ring], p, out, [(0, r * 1.75), (.006, r * 1.72), (.008, r * 1.5), (.004, r * 1.25)], 0, 24)
    lathe(det["gloss"], p, out, [(.004, r * 1.3), (.0045, r)], 0, 24)
    b = bmesh.new()
    lathe(b, p, out, [(.004, r), (.011, r * .94), (.0125, r * .82), (.0125, 0)], 0, 20)
    part("Lamp_Start", p, M, lamp=b)
    for word, size, dy in (("START", .0098, .0015), ("STOP", .0066, -.0085)):
        lettering(det["sign"], word, size * r / .0185, lambda a, b: p + u * a + up * (b + dy) + out * .0132)


def knob(det, p, out, r=.017, high=.018, key="alu", mark="accent"):
    ax = facing(out) if abs(Vector(out).z) < .95 else (-X, Vector((0, -1, 0)), Z)
    n = Vector(out).normalized()
    lathe(det[key], p, n, [(0, r), (high * .85, r * .94), (high, r * .80), (high, r * .72)], 0, 22)
    lathe(det["gloss"], p, n, [(high * .97, r * .74), (high * .97, 0)], 0, 22)
    bar(det[mark], p + ax[1] * r * .2 + n * high, p + ax[1] * r * .85 + n * high, .003, .002)


def middle_screen(det, M, C, at, w, h, tilt=.10, frame="gloss", stand=False, lean=.10):
    ax = facing((C.D * .28 * (0 if not lean else 1), 1, tilt))
    slab(det[frame], at - ax[2] * .0012, ax, w + .016, h + .014, .012, 9)
    if stand:
        slab(det["alu"], at - ax[2] * .004, ax, w + .020, h + .018, .008, 9)
        bar(det["gloss"], at - ax[2] * .010 - ax[1] * h * .3, at - ax[2] * .06 - ax[1] * h * .62, .08, .02)
    screen("Screen_Centre", at, ax[2], w, h, M)


def stack(det, M, C, S):
    """What stands in the middle of the dashboard, row by row from the top."""
    Q = S["stack"]
    zt, zb, w = Q["top"], Q["low"], Q.get("w", .205)
    yt, yb = Q.get("yt", -.436), Q.get("yb", -.405)
    at = lambda z: yt + (yb - yt) * (zt - z) / (zt - zb)
    n = Vector((0, zt - zb, yb - yt)).normalized()
    up = Vector((0, yt - yb, zt - zb)).normalized()
    side = lambda y, z, k, d: [Vector((a * k, y, z)) + n * d for a in (-w / 2, w / 2)]
    ring = lambda y, z: [Vector((-w / 2, y - .10, z)), Vector((-w / 2, y - .006, z)), Vector((-w / 2 + .006, y, z)), Vector((w / 2 - .006, y, z)), Vector((w / 2, y - .006, z)), Vector((w / 2, y - .10, z))]
    loft(det[Q.get("skin", "gloss")], [ring(yt - .012, zt + .004), ring(yt, zt - .004), ring(yb, zb)])
    if Q.get("edge"):
        for s in (-1, 1):
            bar(det[Q["edge"]], (s * w / 2, yt, zt - .004), (s * w / 2, yb, zb), .005, .005)
    ax = (-X, up, n)
    p = lambda x, z, d=0.0: Vector((x, at(z), z)) + n * d
    for row in Q["rows"]:
        kind, z = row[0], row[1]
        if kind == "screen":
            slab(det["gloss"], p(0, z, .004), ax, row[2] + .014, row[3] + .012, .006, 9)
            screen("Screen_Centre", p(0, z, .0055), n, row[2], row[3], M)
        elif kind == "knobs":
            for k in range(row[2]):
                knob(det, p((k - (row[2] - 1) / 2) * w * .84 / row[2], z), n, row[3] if len(row) > 3 else .017)
        elif kind == "keys":
            m = row[2]
            for k in range(m):
                q = p((k - (m - 1) / 2) * w * .90 / m, z, .002)
                slab(det["soft"], q + n * .003, ax, w * .78 / m, .014, .006, 7)
                bar(det["sign"], q + n * .0036 - X * .004, q + n * .0036 + X * .004, .0014, .0012)
        elif kind == "vents":
            for s in (-1, 1):
                q = p(s * w * .245, z, .001)
                slab(det["dark"], q + n * .001, ax, w * .44, .032, .004, 6)
                for k in (-1, 0, 1):
                    bar(det["alu" if k == 0 else "soft"], q + up * k * .010 - X * w * .20 + n * .003, q + up * k * .010 + X * w * .20 + n * .003, .005, .003)
        elif kind == "clock":
            q = p(0, z)
            lathe(det["alu"], q, n, [(0, .029), (.008, .029), (.008, .025), (.003, .0245)], 0, 28)
            lathe(det["sign" if S.get("pale") else "dark"], q, n, [(.003, .025), (.0032, 0)], 0, 28)
            ink = det["gloss" if S.get("pale") else "sign"]
            for k in range(12):
                d = up * math.cos(k * PI / 6) - X * math.sin(k * PI / 6)
                bar(ink, q + d * .0185 + n * .0036, q + d * .0225 + n * .0036, .0016, .0006)
            for a, l, t in ((-.95, .013, .0024), (1.05, .019, .0018)):
                bar(ink, q + n * .0040, q + (up * math.cos(a) - X * math.sin(a)) * l + n * .0040, t, .0006)
        elif kind == "radio":  # with a cassette
            slab(det["dark"], p(0, z, .003), ax, w * .92, .046, .004, 9)
            slab(det["gloss"], p(0, z + .008, .0042), ax, w * .52, .012, .002, 9)
            for s in (-1, 1):
                knob(det, p(s * w * .38, z, .003), n, .011, .013)
            for k in range(5):
                box(det["alu"], p((k - 2) * .020, z - .012, .005), (.015, .006, .006))
            lettering(det["glow"], "FM 101.0", .012, lambda a, b: p(0, z + .008, .0050) - X * a + up * b)
        elif kind == "switches":  # flick switches between hoops
            m = row[2]
            for k in range(m):
                q = p((k - (m - 1) / 2) * w * .86 / m, z)
                lathe(det["alu"], q, n, [(0, .0075), (.004, .0065), (.004, 0)], 0, 10)
                bar(det["alu"], q + n * .003, q + n * .022 + up * (.006 if k % 2 else -.006), .006, .005)
        elif kind == "start":
            lamp(det, M, p(row[2] if len(row) > 2 else 0, z), -X, up, n)
        elif kind == "slats":
            for k in range(row[2]):
                bar(det["dark"], p(-w * .40, z - k * .012, .001), p(w * .40, z - k * .012, .001), .006, .003)
    C.stack = p, ax


# ---------------- between the seats ----------------
PATHS = dict(high=[(-.470, .662), (-.42, .659), (-.34, .650), (-.26, .642), (-.18, .636), (-.08, .631), (.04, .629), (.11, .627), (.20, .606), (.32, .590), (.64, .590)],
             mid=[(-.470, .600), (-.40, .588), (-.30, .568), (-.10, .556), (.08, .556), (.16, .574), (.24, .588), (.36, .590), (.64, .590)],
             low=[(-.60, .510), (-.40, .490), (-.20, .465), (.10, .455), (.64, .455)])


def console(det, M, C, S):  # the first stick or selector becomes a node of its own, Lever: C.lever says how it moves and where the hand holds it
    Q = S["console"]
    zf = spline(*zip(*PATHS[Q["path"]]))
    y0, half = PATHS[Q["path"]][0][0], Q.get("half", .100)
    ys = [y0 + (.64 - y0) * k / 26 for k in range(27)]
    strip(det[Q.get("skin", "band")], [[(u * half, y, zf(y)) for u in (-.86, -.4, 0, .4, .86)] for y in ys])
    for s in (-1, 1):
        strip(det[Q.get("side", "leather")], [[(s * half * k, y, z) for k, z in ((.86, zf(y)), (1.0, zf(y) - .014), (1.05, zf(y) - .10), (1.10, (zf(y) + C.floor) / 2 - .05), (1.14, C.floor))] for y in ys])
        if Q.get("edge"):
            for a, b in zip(ys, ys[1:]):
                bar(det[Q["edge"]], (s * half * .93, a, zf(a) - .006), (s * half * .93, b, zf(b) - .006), .004, .004)

    def on(x, y, h=0.0):
        t = Vector((0, .01, zf(y + .005) - zf(y - .005))).normalized()
        m = Vector((0, -t.z, t.y))
        return Vector((x, y, zf(y))) + m * h, -t, m  # point, forwards, up
    C.on = on
    lev = {k: bmesh.new() for k in M}

    def lever(moves, grip, palm=True):
        q = grip - p
        C.lever = dict(kind=moves, palm=palm, grip=[round(v, 4) for v in (q.x, q.z, -q.y)])
        part("Lever", p, M, **{k: b for k, b in lev.items() if b.faces})
    for item in Q["items"]:
        kind, x, y = item[:3]
        p, fw, m = on(x, y)
        if kind in ("ball", "gate", "pistol", "tee"):  # a stick that goes into the gearbox
            top = p + m * .115 + Vector((0, .020, 0))
            if kind == "gate":
                slab(det["alu"], p + m * .003, (-X, fw, m), .090, .110, .006, 6)
                for q in (-.026, 0, .026):
                    bar(det["dark"], p + X * q - fw * .036 + m * .0036, p + X * q + fw * .036 + m * .0036, .008, .001)
                bar(det["dark"], p - X * .026 + m * .0036, p + X * .026 + m * .0036, .008, .001)
            else:
                lathe(det["alu"], p, m, [(0, .046), (.004, .045), (.005, .040)], 0, 24)
                lathe(det["leather"], p, m, [(.003, .041), (.018, .034), (.024, .026), (.034, .024), (.042, .015), (.055, .010)], 0, 14)
            rod((det if kind == "tee" else lev)["alu"], [p, p + m * .06 + Vector((0, .008, 0)), top], .0062)
            if kind == "tee":  # for the slow gears: it stays where it is
                rod(det["alu"], [top - X * .036, top + X * .036], .010, 12)
            elif kind == "pistol":
                loft(lev["band"], [[top + X * a * .014 + Vector((0, b * .020 + k * .012, k * .10)) for a, b in squircle(1, 1, 3, 12)] for k in (-.45, .0, .5, .72)])
                lever("select", top + Z * .012, False)
            else:
                ball(lev[item[3] if len(item) > 3 else "gloss"], top + Vector((0, 0, .010)), .0225)
                lever("gate", top + Z * .010)
        elif kind == "auto":  # a short selector dressed in leather
            slab(det["gloss"], p + m * .002, (-X, fw, m), .060, .120, .004, 6)
            for k, w in enumerate("PRND"):
                lettering(det["sign"], w, .012, lambda a, b: p - X * (a - .020) * 1 + fw * (.036 - k * .024 + b) + m * .0026)
            rod(lev["alu"], [p, p + m * .050 + fw * .002], .009, 10)
            loft(lev["leather"], [[p + m * (.045 + h) + X * a * w + fw * (b * w * 1.35 + .004) for a, b in squircle(1, 1, 3, 14)] for h, w in ((0, .012), (.012, .019), (.034, .021), (.046, .017), (.050, .008))])
            bar(lev["accent"], p + m * .0955 - fw * .012 + fw * .004, p + m * .0955 + fw * .020, .004, .002)
            lever("select", p + m * .072)
        elif kind == "stub":
            slab(det["gloss"], p + m * .002, (-X, fw, m), .054, .080, .004, 6)
            loft(lev["alu"], [[p + m * h + X * a * .013 + fw * (b * d + e) for a, b in squircle(1, 1, 4, 14)] for h, d, e in ((0, .018, 0), (.022, .015, .002), (.040, .022, .008), (.046, .016, .010))])
            lever("select", p + m * .030)
        elif kind == "wand":  # sequential, straight up to the hand
            top = Vector((x, y + .03, .735))
            rod(lev["alu"], [p, p.lerp(top, .5), top], .0075)
            rod(lev["accent"], [top - Z * .04, top + Z * .055], .0145, 12)
            lever("push", top + Z * .008, False)
            lathe(det["dark"], p, m, [(0, .032), (.010, .028), (.030, .012)], 0, 14)
        elif kind == "hydro":  # hand brake of a drift car
            top = Vector((x, y + .10, .720))
            box(det["alu"], p + m * .012, (.034, .11, .024))
            rod(det["alu"], [p + m * .02 + fw * .03, top], .008)
            rod(det["leather"], [top - (top - p).normalized() * .085, top], .0135, 12)
            rod(det["red"], [top, top + (top - p).normalized() * .012], .0125, 12)
        elif kind == "brake":  # an ordinary hand brake
            a, b = p + m * .010 + fw * .06, p + m * .050 - fw * .11
            rod(det["leather"], [a, a.lerp(b, .5), b], .0125, 10)
            rod(det["alu"], [b, b - fw * .010], .009, 10)
        elif kind == "keys":  # gear buttons, P on the left for who sits there
            for k, w in enumerate("DNRP"):
                q = p + X * (-.0555 + k * .037)
                box(det["gloss"], q + m * .003, (.030, .034, .012), 0, .86)
                lettering(det["sign"], w, .017, lambda a, b: q - X * a + fw * b + m * .0105)
        elif kind == "dial":
            turns = item[4:] == ("gear",)
            knob(lev if turns else det, p, m, item[3] if len(item) > 3 else .024, .016)
            if turns:
                lever("knob", p + m * .020)
        elif kind == "cups":
            for s in (-1, 1):
                lathe(det["alu"], p + X * s * .042, m, [(0, .037), (.004, .036), (.003, .033)], 0, 24)
                lathe(det["dark"], p + X * s * .042, m, [(.002, .034), (.0025, 0)], 0, 24)
        elif kind == "start":
            lamp(det, M, p, -X, fw, m)
        elif kind == "switches":
            for k in range(item[3]):
                q = p + X * (k - (item[3] - 1) / 2) * .028
                lathe(det["alu"], q, m, [(0, .0075), (.004, .0065), (.004, 0)], 0, 10)
                bar(det["alu"], q + m * .003, q + m * .024 + fw * .006, .006, .005)
        elif kind == "gauges":  # three small round instruments that lean back
            for k in range(3):
                q = p + X * (k - 1) * .058 + m * .028
                n = (m * .75 - fw * .66).normalized()
                lathe(det["gloss"], q, n, [(-.05, .027), (.003, .027), (.004, .0245), (.0005, .024)], 0, 22)
                lathe(det["dark"], q, n, [(.0006, .0245), (.0008, 0)], 0, 22)
                ax = facing(n)
                for j in range(5):
                    a = math.radians(-70 + 35 * j)
                    d = ax[0] * math.sin(a) + ax[1] * math.cos(a)
                    bar(det["sign"], q + d * .017 + n * .0012, q + d * .021 + n * .0012, .002, .0006)
                a = math.radians((-30, 20, 5)[k])
                bar(det["accent"], q + n * .0018, q + (ax[0] * math.sin(a) + ax[1] * math.cos(a)) * .018 + n * .0018, .0022, .0006)
    if Q.get("rest"):
        rest = [on(0, y)[0] for y in (.17, .21, .28, .36, .46, .55)]
        half2 = half * .82
        loft(det[Q["rest"]], [[q + Vector((a * half2, 0, b)) for a, b in ((-1, -.01), (-1, h * .6), (-.8, h), (0, h * 1.1), (.8, h), (1, h * .6), (1, -.01))] for q, h in zip(rest, (.008, .034, .040, .040, .038, .010))])


# ---------------- seats ----------------
def chair(det, x, wide=.245, quilt=None, head=True, z0=0.0, keys=("seat", "seat", "soft")):  # plump, with a head rest; quilt: "flutes" across or "diamond"
    spine = [(-.19, .385, .60), (-.165, .420, .9), (-.08, .412, 1), (.06, .390, 1), (.20, .372, 1), (.31, .378, 1), (.375, .43, 1), (.420, .53, 1), (.462, .64, 1), (.500, .75, .97), (.535, .85, .88), (.560, .905, .72), (.60, .925, .55)]
    us = [-1, -.96, -.84, -.70, -.60, -.42, -.20, 0, .20, .42, .60, .70, .84, .96, 1]
    rows, back = [], []
    for k, (y, z, w) in enumerate(spine):
        a, b = spine[max(k - 1, 0)], spine[min(k + 1, len(spine) - 1)]
        t = Vector((0, b[0] - a[0], b[1] - a[1])).normalized()
        n = Vector((0, -t.z, t.y))
        lift = lambda u: .042 * math.exp(-((abs(u) - .84) / .15) ** 2) - (.05 if abs(u) == 1 else 0)
        rows.append([Vector((x + u * wide * w, y, z + z0)) + n * lift(u) for u in us])
        back.append([Vector((x + u * wide * w * .98, y, z + z0)) - n * (.085 if abs(u) < 1 else .05) for u in us])
    cut = lambda i, j: [r[i:j] for r in rows]
    strip(det[keys[0]], cut(4, 11))
    strip(det[keys[1]], cut(0, 5))
    strip(det[keys[1]], cut(10, 15))
    strip(det[keys[2]], back)
    for i in (0, -1):
        strip(det[keys[2]], [[a[i], b[i]] for a, b in zip(rows, back)])
        strip(det[keys[2]], [rows[i], back[i]])
    for i in (4, 10):
        for a, b in zip(rows[1:], rows[2:]):
            bar(det["accent"], a[i], b[i], .005, .005)
    if quilt:
        S = lambda t, u: rows[int(t)][4 + int(u)].lerp(rows[min(int(t) + 1, 12)][4 + int(u)], t % 1).lerp(rows[int(t)][4 + min(int(u) + 1, 6)].lerp(rows[min(int(t) + 1, 12)][4 + min(int(u) + 1, 6)], t % 1), u % 1)
        if quilt == "flutes":
            for t in np.arange(1.5, 11, .5):
                for a, b in ((0, 3), (3, 6)):
                    bar(det[keys[2]], S(t, a), S(t, b), .004, .003)
        else:
            for i in range(9):
                for j in range(3):
                    for a, b in (((i, 2 * j), (i + 1, 2 * j + 2)), ((i, 2 * j + 2), (i + 1, 2 * j))):
                        bar(det["accent"], S(1.5 + a[0], a[1]), S(1.5 + b[0], b[1]), .003, .003)
    if head:
        for s in (-1, 1):
            rod(det["alu"], [(x + s * .045, .575, .89 + z0), (x + s * .045, .590, .99 + z0)], .006)
        ring = lambda k, z: [Vector((x + a * k, .590 + b * k + (z - .95) * .10, z + z0)) for a, b in squircle(.125, .048, 3.2, 20)]
        loft(det[keys[1]], [ring(.8, .935), ring(1, .955), ring(1, 1.04), ring(.86, 1.065), ring(.5, 1.072)])


def rear(det, C, S):  # what is behind the front seats
    if S.get("rear") == "none":
        pass
    elif S.get("rear") == "bench":
        w = C.width(1.0) - .01
        rows = [[(a * w, y, z + (.02 if abs(a) in (.2, .8) else 0)) for a in (-1, -.8, -.5, -.2, -.12, .12, .2, .5, .8, 1)] for y, z in ((.80, .22), (.80, .38), (.84, .42), (1.05, .40), (1.20, .38), (1.25, .44), (1.32, .62), (1.38, .80), (1.42, .87), (1.50, .88))]
        strip(det["seat"], rows)
        for s in (-.5, .5):
            ring = lambda k, z: [Vector((s * w * 1.1 + a * k, 1.45 + b * k, z)) for a, b in squircle(.12, .045, 3.2, 16)]
            loft(det["seat"], [ring(.8, .87), ring(1, .90), ring(1, .98), ring(.6, 1.0)])
        strip(det["leather"], [[(a * w, y, C.floor) for a in (-1, -.5, 0, .5, 1)] for y in (.62, .80)])
    else:
        w = C.width(.60) + .01
        top = C.sill(.6) + .02
        strip(det["leather"], [[(w * a, y, z) for a in (-1, -.75, -.5, -.25, 0, .25, .5, .75, 1)] for y, z in ((.62, C.floor - .005), (.63, .45), (.645, .66), (.655, top - .02), (.70, top), (.95, top + .01))])


# ---------------- doors and floor ----------------
def doors(det, C, S):
    Q = dict(dict(band="band", pull="lever", speaker="round", top="soft", low="leather", rest=True), **S.get("door", {}))
    ys = [-.64 + (C.end + .64) * k / 24 for k in range(25)]
    for s in (-1, 1):
        def row(y):
            top, W = C.sill(y), C.width(y)
            q = [(.010, min(-.055, W - C.pane(y))) if S.get("cover") else (-.015, -.045), (.002, -.004), (-.010, .012), (-.040, .018)]
            low = [(.24, .010), (.255, .004), (.40, .004), (.415, .010), (.70, .014), (1.0, .030)]
            return [(s * (W - i), y, top + d) for d, i in q] + [(s * (W - i), y, top + (C.floor - top) * f) for f, i in low]
        rows = [row(y) for y in ys]
        strip(det[Q["top"]], [r[:5] for r in rows])
        strip(det["dark"], [r[4:6] for r in rows])
        strip(det[Q["band"]], [r[5:7] for r in rows])
        strip(det[Q["low"]], [r[6:] for r in rows])
        if Q.get("light"):
            for a, b in zip(rows, rows[1:]):
                bar(det["glow"], Vector(a[4]), Vector(b[4]), .004, .004)
        at = lambda y, z, i=0.0: Vector((s * (C.width(y) - .004 - i), y, z))
        z = C.sill(0) + (C.floor - C.sill(0)) * .44
        if Q["rest"]:
            q = [(-.42, .012, .010), (-.36, .010, .050), (-.18, .0, .062), (.05, -.004, .064), (.25, -.006, .060), (.34, -.006, .010)]
            loft(det[Q.get("arm", "leather")], [[(s * (C.width(y) - a * w), y, z + d + b) for a, b in ((-.1, .0), (.8, .0), (1, -.012), (.96, -.040), (.5, -.060), (-.1, -.066))] for y, d, w in q])
            for k in range(2):
                box(det["alu"], at(-.29 + k * .045, z + .010, .036), (.016, .026, .010), 0, .8)
        zb = C.sill(0) + (C.floor - C.sill(0)) * .32
        if Q["pull"] == "lever":
            slab(det["dark"], at(-.33, zb, .004), (Vector((0, s, 0)), Z, -X * s), .120, .036, .004, 5)
            bar(det["alu"], at(-.37, zb, .012), at(-.29, zb + .002, .016), .014, .006)
        elif Q["pull"] == "strap":
            pts = [at(y, zb + .01, i) for y, i in ((-.24, .004), (-.20, .022), (-.10, .030), (.0, .022), (.04, .004))]
            for a, b in zip(pts, pts[1:]):
                strip(det["accent"], [[a + Z * h for h in (-.012, .012)], [b + Z * h for h in (-.012, .012)]])
        elif Q["pull"] == "grab":
            rod(det["alu"], [at(-.36, zb + .02, .0), at(-.35, zb + .02, .035), at(-.16, zb + .02, .035), at(-.15, zb + .02, .0)], .010, 10)
        elif Q["pull"] == "crank":  # winds the window
            lathe(det["alu"], at(-.10, zb - .03, .0), -X * s, [(0, .018), (.012, .014), (.012, 0)], 0, 16)
            bar(det["alu"], at(-.10, zb - .03, .012), at(-.17, zb - .045, .016), .010, .006)
            ball(det["gloss"], at(-.17, zb - .045, .026), .012)
        if Q["speaker"]:
            o, seg = at(-.44, C.floor + .24, .012), dict(round=28, hex=6)[Q["speaker"]]
            lathe(det["alu"], o, -X * s, [(0, .070), (.006, .070), (.007, .063), (.003, .061)], 0, seg)
            lathe(det["gloss"], o, -X * s, [(.003, .061), (.004, 0)], 0, seg)
            for k in range(1, 5):
                lathe(det["dark"], o, -X * s, [(.0045, .0125 * k), (.0058, .0125 * k - .004)], 0, seg)


def feet(det, M, C, S):
    f, W, half = C.floor, C.width(-.40), .112
    for x0, x1 in ((-W, -half), (half, W)):
        ring = lambda y, z1: [(a, y, b) for a, b in [(x0 + (x1 - x0) * k / 6, f) for k in range(7)] + [(x1, f + (z1 - f) * k / 3) for k in (1, 2)] + [(x1 + (x0 - x1) * k / 6, z1) for k in range(7)] + [(x0, z1 + (f - z1) * k / 3) for k in (1, 2)]]
        well = bmesh.new()
        loft(well, [ring(y, z1) for y, z1 in ((-.47, .575), (-.60, .560), (-.72, .565), (-.84, .58), (-.92, .58))], cap=False)
        me = bpy.data.meshes.new("t")
        well.to_mesh(me)
        det["leather"].from_mesh(me)
        well.free()
        strip(det["leather"], [[(x0 + (x1 - x0) * k / 6, -.92, f + (.58 - f) * j / 3) for k in range(7)] for j in range(4)])
        strip(det["leather"], [[(x0 + (x1 - x0) * k / 6, y, f) for k in range(7)] for y in (-.60, -.45, -.30, -.15, .0, .15, .30, .45, .64)])
        if S.get("light"):
            bar(det["glow"], (x0 + .05, -.500, .560), (x1 - .05, -.500, .560), .005, .004)
        mx = (x0 + x1) / 2
        box(det[S.get("mat", "soft")], (mx, -.45, f + .005), (abs(x1 - x0) * .72, .52, .010), 0, .97)
        for k in range(9):
            bar(det["gloss"], (mx - .15, -.64 + k * .035, f + .012), (mx + .15, -.64 + k * .035, f + .012), .008, .004)
    D = C.D
    pedals(M, D + .052, D - .068, -.590, f)
    foot(det, D + .165, f)
    if S.get("clutch"):
        c = Vector((D + .150, -.585, f + .125))
        n = Vector((0, .94, .33))
        up = Vector((0, -.33, .94))
        plate(det["alu"], [c + X * a * .036 + up * b * .036 for a, b in squircle(1, 1, 5, 12)], n, .008)
        for k in (-1, 0, 1):
            bar(det["gloss"], c + up * k * .018 + n * .005 - X * .028, c + up * k * .018 + n * .005 + X * .028, .006, .003)
        bar(det["dark"], c - n * .01, c + Vector((0, -.09, .16)), .018, .012)


def foot(det, x, f):  # where the left foot rests
    x += .055
    plate(det["alu"], [(x + a, -.700 + b * -.37, f + .09 + b) for a, b in ((-.026, -.075), (.026, -.075), (.026, .075), (-.026, .075))], (0, .93, .35), .008)
    for k in range(4):
        bar(det["gloss"], (x - .021, -.676 - k * .013, f + .064 + k * .034), (x + .021, -.676 - k * .013, f + .064 + k * .034), .010, .005)


# ---------------- roof of the older cars, whose body is closed at belt height ----------------
def shell(b, src, name="Shell"):  # its materials only say which of the car's own (painted) ones the game puts there
    obj(name, b, *(bpy.data.materials.get("Shell_" + m.name) or mat("Shell_" + m.name, m.diffuse_color[:3], .5) for m in src.data.materials))


def open_body(car, C, S, M):  # Shell: the car's own body without the lid over the cabin
    src = car[S["solid"][0]]
    b = bmesh.new()
    b.from_mesh(src.data)
    w = max(C.width(y) for y in (-.5, -.3, 0, .3)) + .020
    y0, back = C.front(0), S.get("back", 1.0)
    zone = lambda: [f for f in b.faces if f.normal.z > .25 and min(v.co.x for v in f.verts) < w and max(v.co.x for v in f.verts) > -w and max(v.co.y for v in f.verts) > y0 and min(v.co.y for v in f.verts) < back]
    for co, no in [((k * w / 8, 0, 0), (1, 0, 0)) for k in range(-8, 9)] + [((0, y0 + k * .05, 0), (0, 1, 0)) for k in range(12)] + [((0, back, 0), (0, 1, 0))]:
        fs = zone()
        bmesh.ops.bisect_plane(b, geom=list({v for f in fs for v in f.verts}) + list({e for f in fs for e in f.edges}) + fs, plane_co=co, plane_no=no)
    lid = [f for f in b.faces if f.normal.z > .25 and (c := f.calc_center_median()) and abs(c.x) < C.width(min(c.y, C.end)) + .020 and C.front(c.x) - .01 < c.y < back and c.z > C.cowl - .12]
    assert lid, "no lid"
    bmesh.ops.delete(b, geom=lid, context="FACES")
    shell(b, src)


def old_roof(det, car, C, S, M):
    b = bmesh.new()
    for n in S["roof"]:
        t = bmesh.new()
        t.from_mesh(car[n].data)
        bmesh.ops.triangulate(t, faces=t.faces)
        for v in t.verts:
            v.co.z -= .007
        me = bpy.data.meshes.new("t")
        t.to_mesh(me)
        b.from_mesh(me)
        t.free()
    for _ in range(2):
        bmesh.ops.subdivide_edges(b, edges=[e for e in b.edges if e.calc_length() > .16], cuts=1)
        bmesh.ops.triangulate(b, faces=b.faces)
    obj("Lining", b, M["roof"])
    if S.get("pillars"):  # none on the model: along the corner between the windscreen and the side
        def corner(z):
            hits = [C.glass.tree.ray_cast(Vector((0, -.15, z)), Vector((-math.cos(a), -math.sin(a), 0)))[:2] for a in np.arange(.1, 1.4, .02)]
            return min((h for h in hits if h[0]), key=lambda h: abs(abs(h[1].x) - abs(h[1].y)), default=(None,))[0]
        pts = [p for z in np.arange(C.cowl + .02, 1.3, .02) if (p := corner(z))]
        line = [np.poly1d(np.polyfit([p.z for p in pts], [abs(p[i]) for p in pts], 2)) for i in (0, 1)]
        pts = [Vector((line[0](z), -line[1](z), z)) for z in np.linspace(C.cowl - .03, pts[-1].z + .02, 9)]
        for s in (-1, 1):
            rod(det["roof"], [(s * (abs(p.x) - .014), p.y + .010, p.z) for p in pts], .017)


def old_glass(car, C, S, M):  # panes for the doors, cut from the canopy
    src = car[S["glass"][0]]
    y0, y1 = S.get("door_y", (-.62, .55))
    for s, key in ((-1, "R"), (1, "L")):
        b = bmesh.new()
        b.from_mesh(src.data)
        for y in (y0, y1):
            bmesh.ops.bisect_plane(b, geom=b.verts[:] + b.edges[:] + b.faces[:], plane_co=(0, y, 0), plane_no=(0, 1, 0))
        bmesh.ops.delete(b, geom=[f for f in b.faces if (c := f.calc_center_median()) and (c.x * s < .3 or not y0 < c.y < y1 or abs(f.normal.x) < .55)], context="FACES")
        assert b.faces, "no side glass"
        for v in b.verts:
            v.co.x -= s * .012
        P = [v.co for v in b.verts]
        lo, hi = min(P, key=lambda p: p.z), max(P, key=lambda p: p.z)
        base = Vector((lo.x, (y0 + y1) / 2, lo.z))
        part("Glass_" + key, base, M, Vector((hi.x - lo.x, 0, hi.z - lo.z)), glass=b)


def furnish(car, det, M, S):
    C = Cabin(car, S)
    dashboard(det, C, S)
    told = cluster(det, M, C, S)
    W = dict(S["wheel"])
    r = W.pop("r", .175)
    c, n = Vector((C.D, W.pop("y", -.235), W.pop("z", .684))), Vector((0, .925, .38)).normalized()
    steering(M, c, n, r, S["badge"], **W)
    column(det, M, S, C, c, n, r)
    if "stack" in S:
        stack(det, M, C, S)
    told["rim"] = r
    if S["wheel"].get("shape") == "yoke":
        told["yoke"] = True
    if "console" in S:
        console(det, M, C, S)
        if hasattr(C, "lever"):
            told["lever"] = C.lever
    V = S.get("vents")
    if V:
        for x in V.get("xs", (-(C.W - V["r"] * 1.7), C.W - V["r"] * 1.7)):
            vent(det, V["kind"], C, x, V.get("z", .705), V["r"])
    if "tablet" in S:
        q = S["tablet"]
        middle_screen(det, M, C, Vector((0, q.get("y", -.430), q["z"])), q["w"], q["h"], q.get("tilt", .10), stand=q.get("stand", True))
    doors(det, C, S)
    feet(det, M, C, S)
    if S["seats"] == "bucket":
        for s in (-1, 1):
            seat(det, s * abs(C.D), 0.0, "seat", "seat2", "gloss", S.get("belt", "accent"))
    else:
        for s in (-1, 1):
            chair(det, s * abs(C.D), quilt=S.get("quilt"), keys=("seat", "seat2", "soft"))
    rear(det, C, S)
    if not S["glass"]:
        if "plus" in S:
            S["plus"](det, M, C, S)
        return dict(told, open=True)
    if S["roof"] != ["Liner_cabin"]:
        old_roof(det, car, C, S, M)
        old_glass(car, C, S, M)
        open_body(car, C, S, M)
    else:
        if S.get("cut"):
            open_body(car, C, S, M)
        if S.get("scoops"):
            scoops(car, C)
        lining(car["Liner_cabin"], lambda y: C.sill(y) - .07 * smooth(-.35, -.50, y), M)
        side_glass(car, M)
        if S.get("bright"):  # the window's bright frame goes with the pillar, see slim()
            b = bmesh.new()
            b.from_mesh(car["Chrome"].data)
            shell(b, car["Chrome"], "Shell_Chrome")
    up = C._ray(C.shell, 0, -.20, .90, (0, 0, 1)) or C._ray(C.shell, 0, -.05, .90, (0, 0, 1))
    mirror(det, C.shell, Vector((0, -.200, min(1.075, up.z - .062) if up else .985)))
    if "plus" in S:
        S["plus"](det, M, C, S)
    if "wipers" in S:
        no_wipers(car, S["wipers"])
    return dict(told, open=False, **windscreen(car[S["glass"][0]], M, Vector((C.D, .22, .955))))


# ---------------- what only some cars have ----------------
def cage(det, C, key):  # roll cage: a hoop behind the seats, bars along the windscreen and the roof, a cross over the back
    def side(y, z):
        h = C._ray(C.shell, 0, y, z)
        return (abs(h.x) if h else C.width(y)) - .055
    top = lambda x, y: (C._ray(C.shell, -x, y, .92, (0, 0, 1)) or Vector((0, 0, 1.08))).z - .042
    W = C.width(-.45) - .055
    y1 = -.04
    x1 = side(y1, top(.45, y1) - .07) - .02
    front = [(W, -.53, .42), (W, -.51, C.sill(-.5) + .03)]
    for k in (.30, .55, .80, 1.0):
        y = -.51 + (y1 + .51) * k
        x = W + (x1 - W) * k
        front.append((x, y, min(top(x, y), top(x1, y1))))
    hoop_y = .60
    x2 = side(hoop_y, top(.4, hoop_y) - .08) - .02
    hoop = [(C.width(.5) - .05, hoop_y, C.floor), (C.width(.5) - .05, hoop_y, C.sill(.5)), (x2, hoop_y, top(x2, hoop_y) - .01)]
    for s in (-1, 1):
        for line in (front + [(x2, hoop_y, top(x2, hoop_y) - .01)], hoop, [(C.width(-.4) - .04, -.44, C.floor + .12), (C.width(.5) - .05, hoop_y - .02, C.sill(.5) - .10)], [(C.width(-.4) - .04, -.44, C.sill(-.4) - .10), (C.width(.5) - .05, hoop_y - .02, C.floor + .16)]):
            rod(det[key], [(s * x, y, z) for x, y, z in line], .012)  # thin: it runs close by the driver's eyes
    for a, b in (((-x1, y1), (x1, y1)), ((-x2, hoop_y), (x2, hoop_y))):
        rod(det[key], [(*a, top(a[0], a[1]) - .004), (*b, top(b[0], b[1]) - .004)], .0165)
    rod(det[key], [(-x2, hoop_y, top(x2, hoop_y) - .01), (C.width(.5) - .05, hoop_y, C.sill(.5) - .05)], .0165)


def bottle(det, c, axis, r=.042, l=.26):  # a fire extinguisher
    c, a = Vector(c), Vector(axis).normalized()
    lathe(det["red"], c, a, [(0, 0), (0, r * .8), (.01, r), (l * .82, r), (l * .92, r * .6), (l * .94, .012)], 0, 16)
    lathe(det["gloss"], c, a, [(l * .93, .014), (l * 1.06, .014), (l * 1.06, 0)], 0, 10)
    for d in (.25, .62):
        lathe(det["alu"], c, a, [(l * d, r * 1.06), (l * d + .012, r * 1.06)], 0, 16)


def idle(det, at, ax, r, word, ink, hand, at_angle):  # the face of a dial that stands still
    for j in range(9):
        a = math.radians(-120 + 30 * j)
        d = ax[0] * math.sin(a) + ax[1] * math.cos(a)
        bar(det[ink if j < 7 else "red"], at + d * r * .74 + ax[2] * .0018, at + d * r * .92 + ax[2] * .0018, .0022, .0006)
    bar(det[hand], at + ax[2] * .0026, at + (ax[1] * math.cos(at_angle) + ax[0] * math.sin(at_angle)) * r * .85 + ax[2] * .0026, .0026, .0008)
    lettering(det[ink], word, r * .27, lambda a, b: at + ax[0] * a + ax[1] * (b - r * .45) + ax[2] * .0016)


def pod(det, at, n, r, word="BOOST", ink="sign", hand="accent", at_angle=-.7):  # one more round instrument in a cup of its own
    at, ax = Vector(at), facing(n)
    lathe(det["gloss"], at, ax[2], [(-.055, r * .8), (-.03, r * 1.08), (.010, r * 1.10), (.011, r * 1.0), (.001, r * .97)], 0, 24)
    lathe(det["dark"], at, ax[2], [(.0011, r * .98), (.0013, 0)], 0, 24)
    idle(det, at, ax, r, word, ink, hand, at_angle)


def grab(det, C, x0, x1, z, key="alu"):  # a handle on the dashboard before the passenger
    a, b = (C.frame(x, z) for x in (x0, x1))
    up = Vector((0, .042, 0))
    rod(det[key], [a[0], a[0] + up, b[0] + up, b[0]], .011, 10)


def overhead(det, C, n=5):  # switches in the roof
    p = C._ray(C.shell, 0, -.06, .92, (0, 0, 1))
    if not p:
        return
    c = p - Z * .030
    box(det["gloss"], c, (.20, .10, .034), 0, .9)
    for k in range(n):
        q = c + X * (k - (n - 1) / 2) * .034 - Z * .017 + Vector((0, -.018, 0))
        lathe(det["alu"], q, -Z, [(0, .0075), (.004, .0065), (.004, 0)], 0, 10)
        bar(det["alu"], q, q - Z * .022 + Vector((0, .006, 0)), .006, .005)
    bar(det["glow"], c + X * .07 - Z * .0178 + Vector((0, .025, 0)), c - X * .07 - Z * .0178 + Vector((0, .025, 0)), .006, .002)


def stars(det, M, C, S):  # a night sky in the roof lining
    rng = np.random.default_rng(7)
    for _ in range(260):
        x, y = rng.uniform(-.5, .5), rng.uniform(-.15, 1.2)
        p = C._ray(C.shell, x, y, .95, (0, 0, 1))
        if p:
            r = rng.uniform(.0014, .0034)
            lathe(det["glow"], p - Z * .012, -Z, [(0, r), (.001, 0)], 0, 4)


def street(det, M, C, S):
    y = -.40
    pod(det, (-(C.W - .075), y, .800), (.45, 1, .1), .028)


def drift(det, M, C, S):
    for k, w in enumerate(("OIL", "BOOST", "WATER")):
        pod(det, (-.075 + k * .075, -.462, .812), (-.35, 1, .12), .031, w, at_angle=(.4, -1.2, .1)[k])
    cage(det, C, "accent")
    bottle(det, (.19, .02, C.floor + .06), (1, 0, 0))


def rally(det, M, C, S):
    cage(det, C, "alu")
    bottle(det, (.21, .0, C.floor + .06), (1, 0, 0))
    p, r, u, o = C.frame(.36, .700)  # the co-driver's trip meter
    slab(det["gloss"], p + o * .030, (r, u, o), .170, .078, .030, 8)
    slab(det["dark"], p + o * .0306, (r, u, o), .150, .040, .003, 8)
    lettering(det["glow"], "12.48", .030, lambda a, b: p + r * (a - .0) + u * b + o * .0312)
    for k in range(4):
        lathe(det[("accent", "sign", "sign", "red")[k]], p + r * (k - 1.5) * .034 - u * .029 + o * .030, o, [(0, .0070), (.004, .006), (.004, 0)], 0, 10)
    plate(det["alu"], [(x, y, z) for x, y, z in ((.20, -.62, .24), (.52, -.62, .24), (.52, -.72, .46), (.20, -.72, .46))], (0, .9, .4), .006)
    overhead(det, C)


def desert4x4(det, M, C, S):
    grab(det, C, .22, .50, .742)
    pod(det, (0, -.455, .812), (-.4, 1, .2), .030, "TILT", at_angle=0)


def arc(det, M, C, S):  # the bright C between the seats: off the dash, down the stack, along the console and up behind
    path = [(-.470, .766), (-.445, .748), (-.425, .700), (-.405, .620), (-.360, .575), (-.20, .562), (.05, .560), (.28, .575), (.42, .66), (.50, .80), (.52, .93), (.50, 1.02)]
    for x in (-.088, .088):
        rod(det["alu"], [(x, y, z) for y, z in path], .008)


def boxy(det, M, C, S):
    grab(det, C, .20, .52, .742, "gloss")


def scoops(car, C):  # Body_Details without the ends of the air scoops that reach into the cabin
    b = bmesh.new()
    b.from_mesh(car["Body_Details"].data)
    inner = [f for f in b.faces if abs((c := f.calc_center_median()).x) < .5 and .3 < c.y < 1.3 and c.z > .8 and C._ray(C.shell, *c, (0, 0, 1))]
    assert inner, "no scoops"
    bmesh.ops.delete(b, geom=inner, context="FACES")
    shell(b, car["Body_Details"], "Shell_Details")


def no_wipers(car, name):  # the car's own stand still: the cockpit has a pair that moves
    b = bmesh.new()
    b.from_mesh(car[name].data)
    own = [f for isle in islands(b) if all(-1.25 < v.co.y < -.45 and abs(v.co.x) < .62 and .60 < v.co.z < 1.02 for f in isle for v in f.verts) for f in isle]
    assert own, "no wipers"
    bmesh.ops.delete(b, geom=own, context="FACES")
    shell(b, car[name], "Shell_" + name)


def racer(det, M, C, S):
    overhead(det, C, 4)


def flatsix(det, M, C, S):
    pod(det, (0, -.500, .818), (.12, 1, .16), .034, "CHRONO", hand="red")  # a stopwatch on the dashboard
    p, x, y, _ = C.frame(.36, .742)
    lettering(det["gloss"], "SHIKRA F6", .034, lambda a, b: p + x * a + y * b + Vector((0, .0035, 0)))


# ---------------- the open cars ----------------
def buggy(det, M, C, S):
    """Pipes, a bare floor and two buckets: the car's own cage stands round it."""
    f = C.floor
    for k in range(-5, 6):
        bar(det["alu"], (k * .10, -.45, f + .004), (k * .10, .60, f + .004), .012, .006)
    rod(det["accent"], [(.20, -.440, .775), (.24, -.36, .800), (.46, -.36, .800), (.50, -.440, .775)], .013, 10)
    bottle(det, (.0, .42, f + .10), (0, -.2, 1))


def formula(car, det, M, S):  # the tub of a single-seater
    C = Cabin(car, S)
    top, half = C.sill(0), C.width(0)
    y0, y1 = -.185, .235  # the opening
    b = bmesh.new()
    b.from_mesh(car["Monocoque"].data)
    edge = [(math.copysign(abs(math.sin(a)) ** .75, math.sin(a)) * half, (y0 + y1) / 2 - math.copysign(abs(math.cos(a)) ** .8, math.cos(a)) * (y1 - y0) / 2) for a in (2 * PI * k / 24 for k in range(24))]
    for (ax, ay), (bx, by) in zip(edge, edge[1:] + edge[:1]):  # the outline cuts the skin, what lies within goes
        zone = [f for f in b.faces if f.normal.z > .2 and abs(f.calc_center_median().x) < half + .1 and y0 - .2 < f.calc_center_median().y < y1 + .2]
        bmesh.ops.bisect_plane(b, geom=list({v for f in zone for v in f.verts}) + list({e for f in zone for e in f.edges}) + zone, plane_co=(ax, ay, 0), plane_no=(by - ay, ax - bx, 0))
    within = lambda c: all((bx - ax) * (c.y - ay) - (by - ay) * (c.x - ax) > -1e-6 for (ax, ay), (bx, by) in zip(edge, edge[1:] + edge[:1]))
    lid = [f for f in b.faces if f.normal.z > .2 and within(f.calc_center_median())]
    assert lid, "no opening"
    bmesh.ops.delete(b, geom=lid, context="FACES")
    z = lambda x, y: C.under(x, y)
    shell(b, car["Monocoque"])
    for k in ("HaloArc1", "HaloArc-1"):  # the ring over his head, thinner than it is; its post would stand in the middle of the road
        b = bmesh.new()
        b.from_mesh(car[k].data)
        b.normal_update()
        bmesh.ops.triangulate(b, faces=b.faces)
        for v, n in [(v, v.normal.copy()) for v in b.verts]:
            v.co -= n * .013
        me = bpy.data.meshes.new("t")
        b.to_mesh(me)
        b.free()
        det["soft"].from_mesh(me)
    rim = [Vector((x, y, z(x, y))) for x, y in edge]
    mid = Vector((0, (y0 + y1) / 2, 0))
    lip = lambda k, h: [Vector((p.x * k, mid.y + (p.y - mid.y) * k, p.z + h)) for p in rim]
    loft(det["soft"], [lip(1.03, -.004), lip(1.04, .014), lip(.98, .020), lip(.93, .008), lip(.92, -.04)], cap=False)  # the padded edge
    f = C.floor
    for s in (-1, 1):
        strip(det["carbon"], [[(s * a, y, zz) for a, zz in ((0, f), (half * .55, f), (half * .85, f + .06), (half * .95, f + .22), (half * .90, .730))] for y in (.21, .15, 0, -.15, -.20, -.45, -.70, -.95)])
    strip(det["dark"], [[(a * half * .95, y, zz) for a in (-1, -.5, 0, .5, 1)] for y, zz in ((-.20, .755), (-.45, .72), (-.70, .68), (-.95, .62), (-.96, f))])
    strip(det["seat"], [[(a * half * .80, y, zz + .05 * abs(a) ** 3) for a in (-1, -.7, -.35, 0, .35, .7, 1)] for y, zz in ((-.24, .50), (-.12, .44), (.0, .41), (.10, .44), (.17, .54), (.22, .66), (.25, .775))])
    for s in (-1, 1):  # belts
        strip(det["accent"], [[Vector((s * x - .022, y, zz)), Vector((s * x + .022, y, zz))] for x, y, zz in ((.075, .235, .785), (.078, .20, .68), (.085, .14, .56), (.06, .06, .47), (.03, -.02, .45))])
    c, n, W = Vector((0, -.150, .775)), Vector((0, .88, .47)).normalized(), dict(S["wheel"])
    steering(M, c, n, W.pop("r"), "", **W)
    column(det, M, S, C, c, n, .10)
    v = (-X).cross(n)
    v = -v if v.z < 0 else v
    told = cluster(det, M, C, S, at=c + v * .013 + n * .0105, look=n)
    bpy.context.view_layer.update()
    s, w = bpy.data.objects["Screen_Cluster"], bpy.data.objects["SteerWheel"]
    m = s.matrix_world.copy()
    s.parent, s.matrix_parent_inverse = w, w.matrix_world.inverted()
    s.matrix_world = m
    pedals(M, .055, -.055, -.72, f)
    lamp(det, M, Vector((-.150, -.196, .793)), -X, Vector((0, -.3, .95)), Vector((0, .95, .3)), .012)
    return dict(told, open=True, rim=S["wheel"]["r"], yoke=S["wheel"].get("shape") == "yoke")


# ---------------- the cars ----------------
KIT = dict(make=furnish, cover=.6, glass=["Window"], solid=["Body", "Liner_body"], roof=["Liner_cabin"])  # cars with a hollow cabin
CARS = {}
names = lambda pre, *parts: [pre + p for p in parts]


def old(pre, body="Body", glass="Glass", roof=("Roof", "WindowFrame"), more=("Interior",)):  # cars whose body is closed at belt height
    return dict(make=furnish, glass=[pre + glass], solid=[pre + body], roof=names(pre, *roof), hide=names(pre, body, glass, *roof, *more))


def car(name, base=KIT, **style):
    lift = lambda c: tuple(v ** .72 * k for v, k in zip(c, (1.06, .97, .86)))  # the styles below are true colours; the light in the game's cabins is weak and blue
    for k in ("leather", "soft", "roof_cloth", "seat", "seat2"):
        style[k] = lift(style.get(k, (.05, .05, .05)))
    if "wood" in style:
        style["wood"] = tuple(lift(c) for c in style["wood"])
    if "band" in style and len(style["band"]) == 2:  # not metal
        style["band"] = (lift(style["band"][0]), style["band"][1])
    CARS[name] = dict(base, **style)


BLADES = ((90, "blade"), (270, "blade"), (180, "blade"))

# F1: a tub of carbon, a wheel that is the whole dashboard
car("f1_car", dict(make=formula), D=0, eye=(0, -.03, .765), cowl=.60, tub=(.79, .235, -.60), floor=.355, glass=[], solid=["Monocoque"], hide=["Monocoque", "Helmet", "Halo"], sleeve=(.13, .13, .14), accent=(.75, .60, .02), leather=(.05, .05, .055), soft=(.035, .035, .04), seat=(.05, .05, .055), glow=(.1, .75, 1.0),
    tint=(.15, .8, 1.0), top=380, step=60, revs=13, cluster=dict(kind="race", h=.060, hood="none"), wheel=dict(r=.138, shape="yoke", tube=.0135, spokes=((90, "wide"), (270, "wide")), hub="plate", rim="soft", grip="leather", keys="race"), paddles="carbon", stalks=False)

# SAPPHIRE: a mid-engined car of the nineties made new: dark blue suede, a drilled gate for the lever, a big rev counter
car("car", pillars=True, base=old("Car_", glass="CanopyGlass", roof=("RoofCap",), more=("InteriorCockpit",)), eye=(-.36, .22, .96), cowl=.79, sleeve=(.10, .12, .19), accent=(.55, .62, .72), leather=(.020, .035, .085), soft=(.022, .026, .040), roof_cloth=(.05, .06, .09), seat=(.022, .045, .125), seat2=(.020, .030, .065), band=((.045, .048, .055), .35, .5), badge="V8",
    dash="wedge", tint=(.45, .70, 1.0), glow=(.10, .35, 1.0), top=320, step=40, revs=8, cluster=dict(kind="tach", h=.122, z=.722, hood="arch"), wheel=dict(r=.170, shape="flat", spokes=BLADES, hub="round", rim="soft", grip="leather", mark="accent", keys=True), clutch=True,
    stack=dict(top=.752, low=.622, w=.185, yt=-.440, yb=-.425, rows=[("vents", .728), ("knobs", .685, 3, .016), ("keys", .650, 6)]),
    console=dict(path="high", half=.092, skin="band", edge="alu", items=[("start", 0, -.36), ("gate", 0, -.20, "alu"), ("switches", 0, -.075, 4), ("brake", 0, .20)]),
    vents=dict(kind="round", r=.030, z=.690), seats="bucket", belt="accent", door=dict(pull="strap", band="band"))

# STREET COUPE: a small car done up at home: suede wheel, boost gauge on the pillar, a tablet stuck on the dashboard
car("street_coupe", old("Car_", glass="CanopyGlass", roof=("RoofCap", "WindowFrame"), more=()), eye=(-.36, .22, 1.06), cowl=.86, sleeve=(.16, .16, .17), accent=(.90, .30, .01), leather=(.060, .058, .060), soft=(.045, .044, .047), roof_cloth=(.20, .19, .18), seat=(.055, .053, .055), seat2=(.24, .085, .012), band=((.10, .105, .115), .45, .3), badge="SC",
    dash="roll", tint=(1.0, .55, .15), top=280, step=40, revs=8, cluster=dict(kind="twin", h=.120, z=.716, hood="arch"), wheel=dict(r=.170, dish=.040, spokes=BLADES, hub="round", rim="soft", mark="accent", spoke="gloss"), clutch=True,
    tablet=dict(z=.808, y=-.470, w=.175, h=.098), stack=dict(top=.735, low=.575, w=.180, yt=-.440, yb=-.415, rows=[("vents", .712), ("knobs", .660, 3, .019), ("keys", .615, 5)]),
    console=dict(path="mid", half=.082, skin="soft", items=[("cups", 0, -.33), ("ball", 0, -.13, "alu"), ("start", 0, -.02), ("brake", 0, .20)]),
    vents=dict(kind="round", r=.030, z=.690), seats="bucket", rear="wall", plus=street, door=dict(pull="lever", band="seat2"))

# JDM DRIFT: a cage, a deep wheel, three gauges on the dashboard and the long lever that starts a slide
car("jdm_drift", old("JDM_"), eye=(-.36, .22, 1.02), cowl=.80, sleeve=(.060, .055, .070), accent=(.70, .03, .28), leather=(.040, .038, .045), soft=(.050, .048, .055), roof_cloth=(.12, .11, .12), seat=(.055, .050, .062), seat2=(.40, .015, .12), band=((.05, .05, .058), .6), badge="D",
    dash="brow", tint=(1.0, .30, .55), glow=(1.0, .10, .45), top=280, step=40, revs=9, cluster=dict(kind="tach", h=.118, z=.712, hood="arch"), wheel=dict(r=.172, dish=.070, spokes=((60, "slot"), (300, "slot"), (180, "slot")), hub="round", rim="soft", mark="accent", spoke="accent"), clutch=True, stalks=True,
    stack=dict(top=.735, low=.580, w=.180, yt=-.440, yb=-.420, rows=[("radio", .706), ("knobs", .655, 3, .016), ("switches", .608, 5)]),
    console=dict(path="mid", half=.078, skin="band", items=[("start", 0, -.34), ("ball", 0, -.16, "accent"), ("hydro", -.01, -.06)]),
    vents=dict(kind="round", r=.030, z=.685), seats="bucket", belt="accent", plus=drift, door=dict(pull="strap", band="band", speaker=None))

# MUSCLE GT: black vinyl, an upright dashboard with deep round dials, a white ball on a long lever
car("muscle_gt", old("Muscle_"), eye=(-.36, .40, 1.07), cowl=.87, sleeve=(.075, .11, .20), accent=(.62, .03, .02), leather=(.055, .052, .05), soft=(.04, .038, .037), roof_cloth=(.09, .085, .08), seat=(.06, .055, .052), seat2=(.045, .042, .04), band=((.03, .03, .032), .8), badge="GT",
    dash="panel", tint=(1.0, .62, .25), top=320, step=40, revs=7, cluster=dict(kind="twin", h=.130, z=.692, hood="tubes"), wheel=dict(r=.182, dish=.045, spokes=((90, "holes"), (270, "holes"), (180, "holes")), hub="round", spoke="alu"), clutch=True,
    stack=dict(top=.745, low=.585, w=.190, yt=-.455, yb=-.445, skin="band", edge="alu", rows=[("vents", .722), ("radio", .672), ("knobs", .612, 3, .016)]),
    console=dict(path="mid", half=.080, skin="soft", edge="alu", items=[("gauges", 0, -.36), ("ball", 0, -.14, "ivory"), ("start", 0, -.02), ("brake", .0, .20)]),
    vents=dict(kind="round", r=.032, z=.690), seats="chair", quilt="flutes", door=dict(pull="crank", band="soft", top="leather"))

# WRC RALLY: nothing that is not needed: bare panels, cage, a display with shift lights, the lever by the wheel, the co-driver's trip meter
car("wrc_rally", old("WRC_", more=("Interior", "WingFlap")), eye=(-.36, .22, 1.12), cowl=.87, sleeve=(.045, .13, .42), glove=(.16, .16, .17), accent=(.75, .62, .02), leather=(.075, .078, .085), soft=(.030, .030, .033), roof_cloth=(.34, .35, .37), seat=(.030, .032, .040), seat2=(.012, .06, .26), band=((.020, .021, .024), .42), badge="R",
    dash="panel", seam=False, tint=(.55, .85, 1.0), glow=(1.0, .35, .02), top=260, step=20, revs=9, cluster=dict(kind="race", h=.088, z=.712, hood="box", rim=None), wheel=dict(r=.170, dish=.030, spokes=BLADES, hub="hex", rim="soft", mark="accent", spoke="alu", keys="race"), clutch=True,
    stack=dict(top=.748, low=.590, w=.220, yt=-.455, yb=-.445, skin="carbon", rows=[("switches", .722, 6), ("keys", .680, 5), ("knobs", .642, 3, .015), ("start", .605)]),
    console=dict(path="low", half=.070, skin="carbon", side="carbon", items=[("wand", -.085, -.22), ("hydro", -.02, -.12)]),
    vents=dict(kind="round", r=.026, z=.690), seats="bucket", belt="accent", plus=rally, door=dict(pull="strap", band="carbon", low="carbon", rest=False, speaker=None))

# RETRO GT: 1985: a slab of a dashboard, green bars for the revs, a cassette radio and burgundy velour
car("retro_gt", old("", roof=("Roof", "Body_Sails"), more=("Trim",)), eye=(-.36, .22, .93), cowl=.75, hide=["Body$", "Body_Sails", "Glass", "Roof", "Trim"], wipers="Trim", sleeve=(.30, .27, .22), glove=(.16, .080, .038), accent=(.45, .08, .06), leather=(.13, .030, .030), soft=(.075, .022, .022), roof_cloth=(.26, .20, .17), seat=(.20, .040, .038), seat2=(.13, .028, .028), band=((.020, .020, .022), .5), badge="8T",
    dash="slab", seam=False, tint=(.15, 1.0, .45), glow=(.15, 1.0, .40), top=280, step=40, revs=8, cluster=dict(kind="bars", h=.105, z=.716, hood="box", rim=None), wheel=dict(r=.174, spokes=((100, "wide"), (260, "wide")), hub="pad", spoke="gloss", tube=.0125), clutch=True,
    stack=dict(top=.735, low=.572, w=.190, yt=-.442, yb=-.425, rows=[("radio", .702), ("vents", .656), ("keys", .618, 6), ("knobs", .592, 3, .011)]),
    console=dict(path="mid", half=.085, skin="soft", items=[("start", 0, -.34), ("ball", 0, -.15, "gloss"), ("brake", 0, .18)]),
    vents=dict(kind="slats", r=.028, z=.680), seats="chair", quilt="flutes", door=dict(pull="crank", band="seat", rest=True))

# SULTAN W16: a grand tourer with an engine twice the usual size: two blues of leather, a bright arc between the seats, four knobs one over the other, one great speedometer
car("sultan", hide=["Body_Cabin", "Body_Details", "Liner", "Window", "Interior", "Trim", "SecondTone"], eye=(-.36, .22, 1.00), cowl=.86, sleeve=(.09, .09, .10), glove=(.02, .045, .12), accent=(.62, .66, .72), leather=(.012, .055, .20), soft=(.012, .016, .030), roof_cloth=(.02, .028, .055), seat=(.015, .085, .30), seat2=(.006, .014, .050), band=((.62, .63, .66), .28, .9), badge="W16",
    dash="wave", tint=(.55, .75, 1.0), top=480, step=60, revs=7, cluster=dict(kind="speedo", h=.128, z=.722, hood="arch", skin="leather"), wheel=dict(r=.172, shape="flat", spokes=((90, "wide"), (270, "wide"), (180, "pair")), hub="round", spoke="alu", keys=True), paddles="alu",
    stack=dict(top=.768, low=.560, w=.105, yt=-.436, yb=-.392, skin="gloss", edge="alu", rows=[("knobs", .744, 1, .018), ("knobs", .705, 1, .018), ("knobs", .666, 1, .018), ("knobs", .627, 1, .018)]),
    console=dict(path="high", half=.078, skin="gloss", edge="alu", items=[("start", .0, -.330), ("stub", .0, -.200), ("dial", .0, -.06, .022)], rest="leather"),
    vents=dict(kind="bullseye", r=.034, z=.705), seats="chair", quilt="flutes", plus=arc, door=dict(pull="lever", band="band"))

# SEHRA 4X4: sand coloured canvas, a flat dashboard with a handle to hold on to, two levers
car("sehra", eye=(-.36, .22, 1.42), cowl=1.20, floor=.155, hide=["Body_Cabin", "Liner", "Window", "Interior", "Trim", "SteerWheel", "Frame"], wipers="Frame", sleeve=(.30, .24, .14), glove=(.19, .13, .070), accent=(.70, .22, .03), leather=(.16, .13, .085), soft=(.050, .048, .042), roof_cloth=(.27, .23, .16), seat=(.27, .205, .12), seat2=(.10, .085, .055), band=((.24, .19, .115), .7), badge="4X4",
    dash="slab", seam=False, tint=(1.0, .72, .35), top=240, step=40, revs=6, cluster=dict(kind="twin", h=.122, z=.716, hood="box"), wheel=dict(r=.182, spokes=((90, "wide"), (270, "wide"), (180, "holes")), hub="pad", spoke="gloss"), clutch=True,
    stack=dict(top=.735, low=.575, w=.200, yt=-.440, yb=-.425, skin="soft", edge="gloss", rows=[("radio", .704), ("switches", .660, 6), ("knobs", .612, 3, .020)]),
    console=dict(path="mid", half=.085, skin="soft", items=[("start", 0, -.36), ("ball", -.028, -.20, "gloss"), ("tee", .035, -.10), ("cups", 0, .05), ("brake", 0, .24)]),
    vents=dict(kind="round", r=.032, z=.690), seats="chair", quilt="flutes", plus=desert4x4, door=dict(pull="grab", band="band", low="soft"))

# BAGOLA BUGGY: pipes, a bare floor, two buckets and everything open to the sand
car("bagola", eye=(-.31, .22, 1.22), D=-.31, cowl=1.0, tub=(.58, .585, -.62), floor=.205, glass=[], solid=["Body", "Liner"], hide=["Interior", "SteerWheel"], sleeve=(.22, .19, .13), accent=(.85, .38, .01), leather=(.070, .068, .066), soft=(.040, .040, .040), seat=(.045, .045, .048), seat2=(.55, .23, .01), band=((.10, .10, .11), .5, .5), badge="B",
    dash="panel", seam=False, tint=(1.0, .60, .10), glow=(1.0, .35, .02), top=220, step=20, revs=9, cluster=dict(kind="race", h=.084, z=.715, hood="box", rim=None), wheel=dict(r=.168, dish=.030, spokes=((90, "holes"), (270, "holes"), (180, "holes")), hub="round", rim="soft", mark="accent", spoke="accent"), clutch=True,
    stack=dict(top=.745, low=.600, w=.170, yt=-.455, yb=-.448, skin="band", edge="gloss", rows=[("switches", .718, 5), ("knobs", .675, 3, .014), ("start", .630)]),
    console=dict(path="low", half=.060, skin="soft", side="soft", items=[("wand", .0, -.27), ("hydro", .0, -.13)]),
    seats="bucket", rear="none", belt="accent", plus=buggy, door=dict(pull="strap", band="band", low="band", top="soft", rest=False, speaker=None))

# SARDAR V8: a chief's car: cream leather in diamonds, dark walnut, a wide screen
car("sardar", eye=(-.36, .22, 1.55), cowl=1.30, floor=.13, sleeve=(.07, .07, .075), glove=(.11, .055, .028), accent=(.60, .012, .01), leather=(.034, .033, .035), soft=(.040, .040, .043), roof_cloth=(.11, .11, .115), seat=(.042, .041, .044), seat2=(.28, .014, .014), wood=((.035, .035, .040), (.012, .012, .015)), badge="V8", dash="tier", light=True, glow=(1.0, .08, .04),
    tint=(1.0, .40, .34), top=240, step=40, revs=7, cluster=dict(kind="twin", h=.120, z=.722, hood="box", skin="soft"), wheel=dict(r=.184, spokes=((90, "wide"), (270, "wide"), (155, "blade"), (205, "blade")), hub="pad", rim="soft", grip="band", spoke="soft", keys=True, ink="alu"),
    tablet=dict(z=.826, y=-.444, w=.250, h=.105), stack=dict(top=.735, low=.580, w=.200, yt=-.440, yb=-.405, skin="gloss", edge="alu", rows=[("vents", .708), ("knobs", .655, 3, .019), ("keys", .608, 6)]),
    console=dict(path="high", half=.105, skin="band", edge="alu", items=[("start", .0, -.37), ("auto", .0, -.20), ("cups", 0, -.04), ("dial", 0, .08, .026)], rest="seat"),
    vents=dict(kind="chrome", r=.030, z=.700), seats="chair", quilt="diamond", rear="bench", door=dict(pull="lever", low="seat", light=True))

# FAULAD 4X4: a steel box: turbine vents, a wide sheet of glass, orange stitching, a handle for the passenger
car("faulad", eye=(-.36, .22, 1.56), cowl=1.30, floor=.13, sleeve=(.06, .06, .065), accent=(.62, .012, .01), leather=(.030, .030, .032), soft=(.040, .041, .040), roof_cloth=(.10, .10, .10), seat=(.034, .034, .037), seat2=(.30, .015, .015), band=((.62, .63, .66), .28, .9), badge="F",
    dash="slab", light=True, glow=(1.0, .05, .03), tint=(1.0, .35, .30), top=280, step=40, revs=7, cluster=dict(kind="arcs", h=.115, z=.738, hood="tablet", rim=None), wheel=dict(r=.180, shape="flat", spokes=((90, "wide"), (270, "wide"), (180, "pair")), hub="shield", rim="leather", grip="soft", spoke="gloss", keys=True), paddles="alu",
    tablet=dict(z=.790, y=-.452, w=.215, h=.115), stack=dict(top=.725, low=.580, w=.215, yt=-.440, yb=-.420, skin="band", edge="alu", rows=[("switches", .625, 4), ("keys", .595, 6)]),
    console=dict(path="high", half=.105, skin="carbon", edge="alu", items=[("start", .0, -.37), ("stub", .0, -.22), ("dial", -.035, -.09, .020), ("dial", .035, -.09, .020), ("cups", 0, .04)], rest="leather"),
    vents=dict(kind="jet", r=.040, z=.690, xs=(-.095, .0, .095, -.545, .545)), seats="chair", quilt="diamond", rear="bench", plus=boxy, door=dict(pull="grab", band="band"))

# NAWAB S: a quiet saloon: pale leather, open-pored wood, an upright tablet, displays instead of dials
car("nawab", bright=True, hide=HIDE + ["Chrome"], eye=(-.36, .22, 1.25), cowl=1.10, floor=.17, sleeve=(.13, .14, .17), glove=(.060, .056, .054), accent=(.50, .36, .18), leather=(.36, .33, .29), soft=(.045, .046, .055), roof_cloth=(.36, .34, .31), seat=(.42, .385, .33), seat2=(.38, .35, .30), wood=((.105, .075, .052), (.050, .034, .024)), badge="N", dash="tier", light=True, glow=(.45, .62, 1.0),
    tint=(.60, .78, 1.0), top=300, step=50, revs=7, cluster=dict(kind="arcs", h=.112, z=.732, hood="tablet", rim=None), wheel=dict(r=.180, spokes=((90, "pair"), (270, "pair"), (180, "blade")), hub="pad", rim="leather", spoke="alu", tube=.0135, keys=True), paddles="alu",
    tablet=dict(z=.705, y=-.392, w=.150, h=.185, tilt=.42), console=dict(path="high", half=.100, skin="band", edge="alu", items=[("start", .045, -.31), ("dial", -.03, -.31, .017), ("cups", 0, -.18), ("auto", 0, -.03)], rest="leather"),
    vents=dict(kind="chrome", r=.028, z=.705, xs=(-.16, .16, -.57, .57)), seats="chair", quilt="flutes", rear="bench", door=dict(pull="lever", low="leather", light=True))

# BADSHAH V12: a palace: white leather and burr wood, ivory dials, a clock, stars in the roof
car("badshah", bright=True, hide=HIDE + ["Chrome"], eye=(-.36, .22, 1.36), cowl=1.18, floor=.15, sleeve=(.60, .58, .56), glove=(.15, .022, .035), accent=(.30, .02, .05), leather=(.24, .022, .040), soft=(.24, .022, .040), roof_cloth=(.055, .058, .085), seat=(.60, .56, .49), seat2=(.55, .51, .44), wood=((.26, .10, .030), (.085, .030, .010)), badge="B", dash="wave", pale=True, face=(.72, .69, .60), glow=(.85, .88, 1.0),
    tint=(.62, .02, .04), top=320, step=40, revs=6, cluster=dict(kind="twin", h=.124, z=.722, hood="box", skin="leather", ink="gloss"), wheel=dict(r=.190, spokes=((90, "thin"), (270, "thin"), (180, "thin")), hub="round", rim="leather", spoke="alu", tube=.0115, keys=True, ink="alu"),
    stack=dict(top=.760, low=.580, w=.200, yt=-.436, yb=-.405, skin="band", edge="alu", rows=[("clock", .728), ("vents", .676), ("knobs", .632, 3, .015), ("keys", .598, 6)]),
    console=dict(path="high", half=.105, skin="band", edge="alu", items=[("start", .0, -.36), ("dial", .0, -.24, .028, "gear"), ("cups", 0, -.10), ("dial", 0, .05, .018)], rest="seat"),
    vents=dict(kind="bullseye", r=.034, z=.700), seats="chair", quilt="diamond", rear="bench", plus=stars, door=dict(pull="lever", low="seat", arm="seat", light=False))

# SHAHANSHAH GT: a long bonnet and red leather: wings on both sides of a high tunnel, turbine vents
car("shahanshah", eye=(-.36, .42, 1.12), cowl=.99, sleeve=(.10, .10, .11), accent=(.78, .76, .72), leather=(.050, .050, .054), soft=(.045, .045, .048), roof_cloth=(.10, .10, .105), seat=(.36, .022, .020), seat2=(.30, .018, .016), band=((.016, .017, .02), .30, .2), badge="GT",
    dash="wing", tint=(1.0, .22, .12), glow=(1.0, .08, .04), light=True, top=360, step=40, revs=8, cluster=dict(kind="tach", h=.122, z=.724, hood="arch"), wheel=dict(r=.174, shape="flat", spokes=((90, "slot"), (270, "slot"), (180, "pair")), hub="round", rim="leather", grip="soft", mark="red", spoke="alu", keys=True), paddles="carbon",
    stack=dict(top=.758, low=.625, w=.225, yt=-.436, yb=-.420, rows=[("screen", .704, .190, .086), ("keys", .642, 7)]),
    console=dict(path="high", half=.105, skin="carbon", edge="alu", items=[("start", .0, -.36), ("stub", .0, -.23), ("dial", -.040, -.23, .014), ("dial", .040, -.23, .014), ("cups", 0, -.06)], rest="seat"),
    vents=dict(kind="jet", r=.034, z=.695), seats="chair", quilt="diamond", door=dict(pull="lever", band="carbon", low="seat", light=True))

# TOOFAN: a saloon in a hurry: dark alcantara with blue, two arcs of light, hexagons for the air
car("toofan", cut=True, back=1.4, hide=["Body$", "Body_Cabin", "Liner", "Window", "Interior", "Trim"], eye=(-.36, .22, 1.16), cowl=1.02, sleeve=(.060, .085, .17), accent=(.02, .20, .80), leather=(.046, .048, .055), soft=(.038, .040, .046), roof_cloth=(.055, .058, .065), seat=(.050, .053, .062), seat2=(.012, .070, .28), band=((.016, .017, .02), .35), badge="T",
    dash="brow", light=True, tint=(.20, .60, 1.0), glow=(.05, .35, 1.0), top=350, step=50, revs=8, cluster=dict(kind="arcs", h=.118, z=.716, hood="arch", rim=None), wheel=dict(r=.174, shape="flat", spokes=((90, "wide"), (270, "wide"), (180, "slot")), hub="hex", rim="soft", grip="leather", mark="accent", spoke="gloss", keys=True), paddles="carbon",
    tablet=dict(z=.812, y=-.428, w=.215, h=.112), stack=dict(top=.728, low=.575, w=.200, yt=-.440, yb=-.415, skin="carbon", rows=[("vents", .704), ("knobs", .655, 2, .018), ("keys", .612, 6)]),
    console=dict(path="high", half=.100, skin="carbon", items=[("start", .0, -.36), ("pistol", .0, -.20), ("dial", 0, -.09, .020), ("cups", 0, .04)], rest="leather"),
    vents=dict(kind="hex", r=.034, z=.690), seats="chair", quilt="diamond", rear="bench", door=dict(pull="lever", band="carbon", low="seat2", light=True))

# NAFEES GT: made by hand: tan leather over dark green, a wooden rim on thin drilled spokes, five chrome dials
car("nafees", bright=True, hide=HIDE + ["Chrome"], eye=(-.36, .34, 1.07), cowl=.95, sleeve=(.20, .14, .080), glove=(.24, .125, .055), accent=(.62, .45, .20), leather=(.012, .060, .040), soft=(.014, .050, .034), roof_cloth=(.30, .25, .18), seat=(.40, .22, .10), seat2=(.35, .19, .085), wood=((.24, .10, .032), (.10, .038, .012)), badge="N",
    dash="wave", tint=(1.0, .82, .50), top=400, step=50, revs=8, cluster=dict(kind="twin", h=.128, z=.712, hood="tubes"), wheel=dict(r=.182, spokes=((90, "holes"), (270, "holes"), (180, "holes")), hub="round", rim="band", spoke="alu", tube=.0120), clutch=True,
    stack=dict(top=.755, low=.585, w=.190, yt=-.438, yb=-.412, skin="band", edge="alu", rows=[("clock", .722), ("switches", .668, 5), ("knobs", .620, 3, .016)]),
    console=dict(path="high", half=.088, skin="seat", side="seat", edge="alu", items=[("start", .0, -.36), ("gate", .0, -.20, "band"), ("dial", 0, -.06, .020)], rest="seat"),
    vents=dict(kind="bullseye", r=.030, z=.695), seats="chair", quilt="diamond", door=dict(pull="lever", low="seat", arm="seat"))

# BAAZ R: for the track: bare carbon, a yoke with paddles, a small display, a slim bridge between two shells
car("baaz", cut=True, scoops=True, hide=["Body$", "Body_Details", "Chrome", "Body_Cabin", "Liner", "Window", "Interior", "Trim"], eye=(-.33, .22, .93), D=-.33, cowl=.76, sleeve=(.17, .025, .022), accent=(.75, .025, .015), leather=(.045, .045, .048), soft=(.035, .035, .038), roof_cloth=(.055, .055, .06), seat=(.045, .045, .050), seat2=(.42, .012, .010), band=((.016, .017, .02), .35), badge="R",
    dash="wing", seam=True, tint=(1.0, .16, .08), glow=(1.0, .10, .03), top=400, step=50, revs=10, cluster=dict(kind="race", h=.092, z=.768, hood="tablet", rim=None), wheel=dict(r=.158, shape="yoke", spokes=((90, "wide"), (270, "wide")), hub="hex", rim="soft", grip="leather", mark="accent", spoke="carbon", keys=True), paddles="carbon", stalks=False,
    stack=dict(top=.745, low=.600, w=.120, yt=-.445, yb=-.415, skin="carbon", rows=[("start", .715), ("switches", .668, 3), ("knobs", .628, 2, .014)]),
    console=dict(path="low", half=.060, skin="carbon", side="carbon", items=[("keys", 0, -.26), ("dial", 0, -.16, .018)]),
    vents=dict(kind="hex", r=.028, z=.690), seats="bucket", belt="red", plus=racer, door=dict(pull="strap", band="carbon", low="carbon", rest=False, speaker=None))

# SHIKRA F6: a driver's car: a big rev counter in the middle, a stopwatch on a level dashboard, a thin round wheel, yellow belts and stitches
car("shikra", eye=(-.36, .28, 1.07), cowl=.905, sleeve=(.085, .085, .092), accent=(.085, .52, .018), leather=(.050, .049, .052), soft=(.040, .040, .043), roof_cloth=(.080, .079, .083), seat=(.052, .051, .055), seat2=(.10, .10, .105), band=((.30, .305, .32), .34, .9), badge="F6",
    dash="slab", light=True, tint=(1.0, .80, .45), glow=(1.0, .55, .08), top=400, step=50, revs=9, cluster=dict(kind="five", h=.116, z=.722, hood="arch"), wheel=dict(r=.176, dish=.020, spokes=((90, "slot"), (270, "slot"), (180, "pair")), hub="round", rim="soft", grip="leather", mark="accent", spoke="alu", keys=True), clutch=True,
    stack=dict(top=.735, low=.578, w=.212, yt=-.440, yb=-.418, skin="gloss", edge="alu", rows=[("screen", .692, .188, .084), ("switches", .626, 5), ("keys", .597, 6)]),
    console=dict(path="high", half=.090, skin="carbon", edge="alu", items=[("start", .0, -.36), ("ball", .0, -.20, "alu"), ("dial", 0, -.075, .020), ("cups", 0, .05)], rest="seat"),
    vents=dict(kind="jet", r=.030, z=.690), seats="bucket", belt="accent", plus=flatsix, door=dict(pull="strap", band="carbon", low="seat", light=True))
