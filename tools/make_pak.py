#!/usr/bin/env python3
# From Islamabad to Passu: the land, road, rivers, houses and woods of the eight places of scripts/pak.gd. Every road is a real one
# (its best 8 to 14 km), every hill a real one; a tunnel joins the end of a place to the beginning of the next. Sources, kept in
# tools/pak/<name>.npz:
#   roads, houses, rivers, woods: (c) OpenStreetMap contributors, ODbL 1.0, as in make_islamabad.py: the game must name them.
#   heights: NASA SRTM, public domain.
# Writes assets/pak_<name>.bin (gzip, 32-bit floats), assets/pak_<name>.png (what grows where), scripts/pak_data.gd.
#   python3 tools/make_pak.py            (all, 1 min; four at a time)
#   python3 tools/make_pak.py murree     (only draws a picture of it: /tmp/pak_murree.png)
import gzip, math, os, re, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_islamabad import HOME, TILE, blur, resample, smooth, radius, open_bends, no_steeper, tunnel_land, tunnel_line

SRC = HOME + "/tools/pak/"
CELL, STEP = 5.0, 3.0
SQUARE = 20.0        # m: land.gd leaves out whole squares of this size where a tunnel begins
FAR_CELL, FAR = 100.0, 5600.0 # the mountains around
TUBE = 9.0           # half width of the road in a tunnel
N, E, S = (0, -1), (1, 0), (0, 1)
# go: where the place lies in the game's world: the way from its beginning to its end. half: of the road. snow: m above the sea.
# wood: how much of the free land is wood, far: the same for the mountains around. noise: m of small rocks on steep ground.
# towns: lat, lon, m round it, houses for every 100 m of road, kind (0 flat roofs, 1 tin roofs, 2 stone). marks: what the boards name.
PLACES = {
    "motorway": dict(title="MOTORWAY", go=S, half=14.5, bend=260, sigma=45, steep=0.04, side=450, snow=9000, wood=0.05, far=0.25, field=1.0, noise=0, steppe=0.35, rocky=0.0,
        towns=[(33.655, 72.822, 900, 5, 0), (33.675, 72.79, 800, 4, 0), (33.688, 72.76, 700, 4, 0)],
        marks=[(33.6545, 72.824, "TOLL PLAZA")]),
    "murree": dict(title="MURREE", go=E, half=4.8, bend=17, sigma=5, steep=0.11, side=650, snow=9000, wood=0.8, far=0.8, field=0.0, noise=1.0, steppe=0.1, rocky=0.0,
        towns=[(33.9125, 73.386, 700, 16, 1), (33.920, 73.400, 600, 14, 1), (33.9075, 73.3935, 800, 14, 1), (33.935, 73.394, 350, 7, 1)],
        marks=[(33.9125, 73.386, "MURREE"), (33.920, 73.400, "JHIKA GALI"), (33.936, 73.394, "DARYA GALI")]),
    "nathia": dict(title="NATHIA GALI", go=N, half=4.8, bend=17, sigma=5, steep=0.11, side=650, snow=9000, wood=0.95, far=0.85, field=0.0, noise=1.0, steppe=0.0, rocky=0.0,
        towns=[(34.0735, 73.381, 600, 12, 1), (34.058, 73.4125, 400, 9, 1), (34.0925, 73.357, 350, 8, 1)],
        marks=[(34.058, 73.4125, "DONGA GALI"), (34.0735, 73.381, "NATHIA GALI"), (34.0915, 73.357, "KALABAGH")]),
    "abbott": dict(title="ABBOTTABAD", go=N, half=6.0, bend=22, sigma=7, steep=0.09, side=650, snow=9000, wood=0.35, far=0.45, field=0.6, noise=1.0, steppe=0.3, rocky=0.1,
        towns=[(34.150, 73.2175, 1100, 22, 0), (34.170, 73.2255, 1300, 24, 0), (34.186, 73.232, 700, 18, 0)],
        marks=[(34.1405, 73.2135, "SALHAD"), (34.156, 73.2205, "ABBOTTABAD"), (34.181, 73.230, "MANDIAN")]),
    "naran": dict(title="NARAN", go=N, half=4.8, bend=18, sigma=5, steep=0.10, side=700, snow=3650, wood=0.45, far=0.3, field=0.25, noise=4.0, steppe=0.35, rocky=0.35,
        towns=[(34.9085, 73.651, 650, 20, 1), (34.932, 73.662, 300, 6, 1)],
        marks=[(34.9085, 73.651, "NARAN"), (34.932, 73.662, "KUNHAR VALLEY")]),
    "babusar": dict(title="BABUSAR TOP", go=N, half=4.8, bend=15.5, sigma=4, steep=0.12, side=600, snow=4060, wood=0.0, far=0.0, field=0.0, noise=3.0, steppe=0.45, rocky=0.45,
        towns=[(35.1475, 74.0465, 220, 9, 2)],
        marks=[(35.1475, 74.0465, "BABUSAR TOP")]),
    "hunza": dict(title="HUNZA", go=N, half=5.0, bend=20, sigma=6, steep=0.09, side=850, snow=4150, wood=0.0, far=0.0, field=0.35, noise=6.0, steppe=0.25, rocky=0.9,
        towns=[(36.352, 74.862, 400, 7, 2), (36.385, 74.8665, 700, 10, 2)],
        marks=[(36.335, 74.874, "ATTABAD LAKE"), (36.362, 74.862, "SHISHKAT"), (36.385, 74.8665, "GULMIT")]),
    "passu": dict(title="PASSU CONES", go=N, half=5.0, bend=20, sigma=6, steep=0.09, side=850, snow=4150, wood=0.0, far=0.0, field=0.35, noise=6.0, steppe=0.25, rocky=0.9,
        towns=[(36.4265, 74.869, 400, 7, 2), (36.478, 74.891, 600, 8, 2)],
        marks=[(36.4335, 74.871, "HUSSAINI"), (36.462, 74.900, "PASSU GLACIER"), (36.4765, 74.892, "PASSU")]),
}
ORDER = list(PLACES)

def unit(v):
    return np.asarray(v, float) / np.hypot(*v)

def steer(p, d, to, r): # from p, heading d, round into heading `to`
    a, b = math.atan2(d[1], d[0]), math.atan2(to[1], to[0])
    turn = (b - a + math.pi) % (2 * math.pi) - math.pi
    n = max(1, math.ceil(abs(turn) * r / STEP))
    out, p = [], np.array(p, float)
    for i in range(n):
        h = a + turn * (i + 0.5) / n
        p = p + STEP * np.array((math.cos(h), math.sin(h)))
        out.append(p)
    return out

def straight(p, d, n):
    return [np.asarray(p, float) + STEP * (i + 1) * np.asarray(d, float) for i in range(n)]

def boxes(a, r): # mean over 2 r + 1 points along both axes
    for ax in (0, 1):
        p = np.pad(a, [(r + 1, r) if k == ax else (0, 0) for k in (0, 1)], mode="edge").cumsum(ax)
        m = 2 * r + 1
        a = (np.take(p, range(m, p.shape[ax]), ax) - np.take(p, range(p.shape[ax] - m), ax)) / m
    return a

def gauss(a, sigma): # three such means come close to a bell
    r = max(1, round((math.sqrt(4 * sigma * sigma + 1) - 1) / 2))
    for _ in range(3):
        a = boxes(a.astype(float), r)
    return a

def grown(m, by): # everything within `by` points of the mask
    return boxes(m.astype(float), by) > 1e-6

def wave(shape, step, seed): # smooth noise, about -1..1, a hill every `step` points
    g = np.random.default_rng(seed).uniform(-1, 1, (shape[0] // step + 2, shape[1] // step + 2))
    a = np.repeat(np.repeat(g, step, 0), step, 1)[:shape[0], :shape[1]]
    return gauss(a, step * 0.45) * 1.5

class Place:
    def __init__(self, name):
        self.name, self.c = name, PLACES[name]
        self.src = dict(np.load(SRC + name + ".npz", allow_pickle=False))
        self.lat0, self.lon0 = self.src["mid"]
        self.kx, self.ky = 111320.0 * math.cos(math.radians(self.lat0)), 110950.0

    # The road, in metres round (0, 0) and turned so that the place runs the way `go` says.
    def line(self, turn_in, turn_out): # how far the tunnel turns between each mouth and the border
        r = self.src["road"]
        flat = np.c_[(r[:, 1] - self.lon0) * self.kx, (self.lat0 - r[:, 0]) * self.ky]
        way, go = unit(flat[-1] - flat[0]), self.c["go"]
        a = math.atan2(go[1], go[0]) - math.atan2(way[1], way[0])
        self.turn = np.array(((math.cos(a), -math.sin(a)), (math.sin(a), math.cos(a))))
        p = resample(smooth(resample(flat @ self.turn.T, 1.0), self.c["sigma"]), STEP)
        p = open_bends(p, self.c["bend"])
        rr = max(60.0, min(self.c["bend"] * 1.5, 300.0))
        inn = out = np.asarray(go, float)
        # both ends lead on into a straight piece before a tunnel; its mouth lies on the corner of a square of the land
        k = 40
        head = steer(p[0], unit(p[0] - p[3]), -inn, rr)
        head += straight(head[-1], -inn, k)
        tail = steer(p[-1], unit(p[-1] - p[-4]), out, rr)
        tail += straight(tail[-1], out, k)
        mouth = head[-1]
        off = tail[-1] - mouth
        to = np.where(out != 0, np.ceil(off * out / SQUARE) * SQUARE * out, np.round(off / SQUARE) * SQUARE)
        more = float(((to - off) * out).sum())
        tail = np.array(tail)
        t = np.linspace(0, 1, k)[:, None]
        tail[-k:] += (3 * t * t - 2 * t ** 3) * (to - off - more * out) + t * more * out
        road = resample(np.r_[np.array(head[::-1]), p, tail], STEP)
        self.last = self.name == ORDER[-1]
        a0 = tunnel_line(road[0], -inn, turn_in)[::-1]
        a1 = np.zeros((0, 2)) if self.last else tunnel_line(road[-1], out, turn_out)
        self.mouths = (len(a0), len(a0) + len(road) - 1) # points where the road comes out of a tunnel, and where it goes into one
        self.road = np.r_[a0, road, a1]
        self.inn, self.out = inn, out

    def height(self, x, z, far=False): # of the real ground under a point of the turned map
        q = np.stack((x, z), -1) @ self.turn
        lat, lon = self.lat0 - q[..., 1] / self.ky, self.lon0 + q[..., 0] / self.kx
        g = self.src["far" if far else "dem"].astype(np.float32)
        top, left, step = self.src["far_at" if far else "dem_at"]
        r, c = np.clip((top - lat) / step, 0, g.shape[0] - 1.001), np.clip((lon - left) / step, 0, g.shape[1] - 1.001)
        i, j = r.astype(int), c.astype(int)
        f, h = r - i, c - j
        return (g[i, j] * (1 - h) + g[i, j + 1] * h) * (1 - f) + (g[i + 1, j] * (1 - h) + g[i + 1, j + 1] * h) * f

    def flat(self, lat, lon):
        return np.c_[(np.asarray(lon) - self.lon0) * self.kx, (self.lat0 - np.asarray(lat)) * self.ky] @ self.turn.T

    def polys(self, key): # outlines kept one after the other, nan between them
        d = self.src[key]
        cut = np.flatnonzero(np.isnan(d[:, 0])) if len(d) else []
        return [self.flat(d[a:b, 0], d[a:b, 1]) for a, b in zip(np.r_[0, np.array(cut) + 1].astype(int), cut)] if len(d) else []

def build(job):
    name, turn_in, turn_out = job
    pl = Place(name)
    c = pl.c
    rng = np.random.default_rng(ORDER.index(name) + 3)
    pl.line(turn_in, turn_out)
    road, (m0, m1) = pl.road, pl.mouths
    n = len(road)
    # ---------------- Land ----------------
    lo, hi = road[m0:m1].min(0) - c["side"], road[m0:m1].max(0) + c["side"]
    at = road[m0] - np.ceil((road[m0] - lo) / 200) * 200
    size = (np.ceil((hi - at) / 200) * TILE + 1).astype(int) # points: x, z
    X, Z = np.meshgrid(at[0] + np.arange(size[0]) * CELL, at[1] + np.arange(size[1]) * CELL)
    real = pl.height(X, Z)
    H = gauss(real, 9.0 if name == "motorway" else 3.2)
    gy, gx = np.gradient(H, CELL)
    steep = np.hypot(gx, gy)
    if c["noise"]:
        rough = sum(wave(H.shape, s, 40 + s) * s / 24 for s in (24, 11, 5))
        H += rough * c["noise"] * np.clip((steep - 0.25) / 0.6, 0, 1)
    def at_(g, x, z):
        u, v = np.clip((np.asarray(x) - at[0]) / CELL, 0, size[0] - 1.001), np.clip((np.asarray(z) - at[1]) / CELL, 0, size[1] - 1.001)
        i, j = v.astype(int), u.astype(int)
        f, h = v - i, u - j
        return (g[i, j] * (1 - h) + g[i, j + 1] * h) * (1 - f) + (g[i + 1, j] * (1 - h) + g[i + 1, j + 1] * h) * f

    # water: a level for every point of it, from the ground along the shore
    def mask(polys, wide=0):
        im = Image.new("L", tuple(size))
        d = ImageDraw.Draw(im)
        for p in polys:
            q = [((a - at[0]) / CELL, (b - at[1]) / CELL) for a, b in p]
            if wide:
                d.line(q, fill=255, width=wide)
            elif len(q) > 2:
                d.polygon(q, fill=255)
        return np.array(im) > 0
    wet = mask(pl.polys("water")) | mask(pl.polys("river"), 6)
    if name in ("motorway", "abbott", "murree", "nathia"):
        wet = np.zeros_like(wet) # ponds: too small to be worth a picture of their own
    level = np.zeros(H.shape)
    if wet.any():
        k = gauss(wet.astype(float), 9)
        level = np.where(k > 1e-4, gauss(np.where(wet, H, 0.0), 9) / np.maximum(k, 1e-4), 0)
        fz, fx = np.gradient(gauss(H, 6), CELL)
        wet &= np.hypot(fx, fz) < 0.30 # a brook down a mountainside would hang on it like a ribbon
        some = road[::8]
        i, j = np.nonzero(wet)
        there = at_(H, some[:, 0], some[:, 1])[np.array([np.argmin((some[:, 0] - at[0] - b * CELL) ** 2 + (some[:, 1] - at[1] - a * CELL) ** 2) for a, b in zip(i, j)])]
        wet[i, j] = H[i, j] < there + 40 # and so do the farmers' channels high above the road

    # ---------------- The road's height ----------------
    hy = at_(H, road[:, 0], road[:, 1])
    near = np.zeros(n, bool)
    if wet.any(): # never below a flood
        w = at_(np.where(k > 1e-4, level, -1e3), road[:, 0], road[:, 1])
        near = at_(grown(wet, 5).astype(float), road[:, 0], road[:, 1]) > 0
        hy = np.where(near, np.maximum(hy, w + 4.0), hy)
    hy[:m0], hy[m1:] = hy[m0], hy[m1]
    kern = np.hanning(43 if name != "motorway" else 121)
    kern /= kern.sum()
    for _ in range(3):
        y = no_steeper(hy, STEP, c["steep"])
        y[:m0 + 8], y[m1 - 8:] = y[m0 + 8], y[m1 - 8]
        hy = np.convolve(np.pad(y, len(kern) // 2, mode="edge"), kern, "valid")
    hy[:m0 + 1], hy[m1:] = hy[m0], hy[m1]
    half = np.full(n, c["half"])
    s = np.arange(n) * STEP
    for m, way in ((m0, 1), (m1, -1)): # as wide as the tunnel at its mouth
        if m == m1 and pl.last:
            continue
        t = np.clip(((s - s[m]) * way - 15) / (260 if c["half"] > 9 else 100), 0, 1)
        half = half * (t * t * (3 - 2 * t)) + TUBE * (1 - t * t * (3 - 2 * t))

    # ---------------- Cut and fill ----------------
    away, num, den = np.full(H.shape, 1e9), np.zeros(H.shape), np.zeros(H.shape)
    wide = np.zeros(H.shape)
    r = 34
    for i in range(m0, m1 + 1):
        a, b = int(round((road[i, 1] - at[1]) / CELL)), int(round((road[i, 0] - at[0]) / CELL))
        w = (slice(max(a - r, 0), a + r + 1), slice(max(b - r, 0), b + r + 1))
        d2 = (X[w] - road[i, 0]) ** 2 + (Z[w] - road[i, 1]) ** 2
        m = d2 < away[w]
        away[w], wide[w] = np.where(m, d2, away[w]), np.where(m, half[i], wide[w])
        g = 1.0 / (d2 + 4.0) ** 3 # between two legs of a hairpin the ground goes evenly from one to the other
        num[w] += g * hy[i]
        den[w] += g
    away = np.sqrt(away)
    lie = np.where(den > 0, num / np.maximum(den, 1e-30), H)
    if wet.any():
        wet &= away > wide + 9.0
        bank = grown(wet, 6) & ~wet
        shore = gauss(wet.astype(float), 1.6) # 1 in the water: the bank slopes under it evenly, not from square to square
        lie_ = level + np.clip((0.5 - shore) * 6.0, -2.6, 1.0)
        H = np.where(wet, np.minimum(H, lie_), np.where(bank, np.where(shore > 0.02, np.maximum(lie_, H - 6.0), np.maximum(H, level + 0.6)), H))
    t = np.clip((away - wide - 4.5) / np.clip(1.35 * np.abs(lie - H), 14, 75), 0, 1)
    H = np.where(den > 0, lie * (1 - t * t * (3 - 2 * t)) + H * t * t * (3 - 2 * t), H)
    ends = [(m0, -1, range(m0, -1, -1))] + ([] if pl.last else [(m1, 1, range(m1, n))])
    for m, _, tube in ends:
        way = -pl.inn if m == m0 else pl.out
        H = tunnel_land(H, X, Z, road[list(tube)], hy[m], way)
    bed = 0.35 * np.clip((wide + 7.0 - away) / 5.0, 0, 1)
    q8 = lambda a: np.round(a * 64) / 64 # finer than anybody sees, and packs into a third
    H = q8(H - bed)

    # ---------------- What grows ----------------
    gy, gx = np.gradient(gauss(H, 1.5), CELL)
    steep = np.hypot(gx, gy)
    big = gauss(rng.standard_normal(H.shape), 22)
    big /= big.std()
    alt = H + 0.0
    wood = mask(pl.polys("wood")) & (c["wood"] > 0)
    cut = np.quantile(big, 1 - c["wood"]) if 0 < c["wood"] < 1 else 9
    wood = (wood | (big > cut)) & (steep < 1.15) & ~wet
    if name == "naran": # trees on the shaded slopes and by the river, bare ones above
        wood &= H < np.median(hy) + 330
    field = np.zeros(H.shape, bool)
    if c["field"]:
        field = (steep < (0.12 if name in ("motorway", "abbott") else 0.22)) & ~wood & ~wet
        if name in ("naran", "hunza", "passu"): # terraces near the road and the river
            field &= (big > np.quantile(big, 1 - c["field"])) & (np.abs(lie - H) < 40) & (away < 400)
    # ---------------- Houses ----------------
    taken = grown(wet, 2) | (away < wide + 7.5)
    for m, _, tube in ends:
        for i in tube:
            a, b = int(round((road[i, 1] - at[1]) / CELL)), int(round((road[i, 0] - at[0]) / CELL))
            taken[max(a - 9, 0):a + 10, max(b - 9, 0):b + 10] = True
    a, b = np.round((road[[m0, m1]] - at) / CELL).astype(int).T
    for i, j in zip(a, b):
        taken[max(j - 22, 0):j + 23, max(i - 22, 0):i + 23] = True
    houses = []
    built = np.zeros(H.shape, bool)
    def put(x, z, ux, uz, hx, hz, kind, floors):
        k = [(x + a * hx * ux - b * hz * uz, z + a * hx * uz + b * hz * ux) for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1), (0, 0), (0, -1), (0, 1), (1, 0), (-1, 0))]
        ij = [(int(round((v - at[1]) / CELL)), int(round((u - at[0]) / CELL))) for u, v in k]
        if any(not (3 < i < size[1] - 4 and 3 < j < size[0] - 4) or taken[i, j] for i, j in ij):
            return False
        y = [float(at_(H, u, v)) for u, v in k[:5]]
        if max(y) - min(y) > (5.0 if kind != 1 else 5.5):
            return False
        for i, j in ij:
            taken[i - 1:i + 2, j - 1:j + 2] = True
        built[ij[4]] = True
        houses.append([x, z, ux, uz, hx, hz, min(y) - 0.6, max(y) + 0.25, float(floors), float(kind)])
        return True
    town_of = [(pl.flat([t[0]], [t[1]])[0], t) for t in c["towns"]]
    kind0 = c["towns"][0][4]
    for p in pl.polys("house"):
        if len(p) < 4:
            continue
        e = np.roll(p, -1, 0) - p
        u = unit(e[np.argmax(np.hypot(*e.T))])
        q = p @ np.array(((u[0], -u[1]), (u[1], u[0]))) # along its longest wall
        a, b = q.min(0), q.max(0)
        mid = ((a + b) / 2) @ np.array(((u[0], u[1]), (-u[1], u[0])))
        hx, hz = np.clip((b - a) / 2, 2.4, 16)
        put(*mid, *u, hx, hz, kind0, 2 if hx * hz > 45 and name != "babusar" else 1)
    mapped = len(houses)
    tan = np.gradient(road, axis=0)
    tan /= np.hypot(*tan.T)[:, None]
    for i in range(m0 + 30, m1 - 30):
        for mid, t in town_of:
            if np.hypot(*(road[i] - mid)) > t[2]:
                continue
            for _ in range(rng.poisson(t[3] * STEP / 100)):
                side = rng.choice((-1, 1))
                row = min(int(rng.exponential(1.5)), 7) # most stand right by the road
                off = side * (half[i] + 15 + row * 17 + rng.uniform(-1, 3))
                if name == "motorway":
                    off = side * rng.uniform(70, 380)
                l = np.array((tan[i, 1], -tan[i, 0]))
                p = road[i] + l * off
                k = t[4]
                shop = k == 0 and row == 0 and name == "abbott"
                hx, hz = rng.uniform(4.2, 7.5), rng.uniform(3.8, 5.5)
                floors = rng.choice((2, 3, 3, 4)) if shop else rng.choice((2, 2, 3)) if name in ("murree", "naran") and row < 2 else rng.choice((1, 2, 2)) if k < 2 else 1
                put(*p, *tan[i], hx, hz, 3 if shop else k, floors)
    # ---------------- Trees and rocks ----------------
    blocked = grown(built, 2) | (away < wide + 5.0) | grown(wet, 1)
    for m, _, _ in ends: # what stands in front of a tunnel
        a, b = int(round((road[m, 1] - at[1]) / CELL)), int(round((road[m, 0] - at[0]) / CELL))
        blocked[a - 6:a + 7, b - 6:b + 7] = True
    x = rng.uniform((at[0] + 15, at[1] + 15), (at[0] + size[0] * CELL - 20, at[1] + size[1] * CELL - 20), (int(size[0] * size[1] * 0.42), 2))
    i, j = np.round((x[:, 1] - at[1]) / CELL).astype(int), np.round((x[:, 0] - at[0]) / CELL).astype(int)
    p = rng.random(len(x))
    edge = away[i, j]
    dense = np.where(edge < 45, 0.60, np.where(edge < 110, 0.40, np.where(edge < 170, 0.22, 0.12)))
    free = ~blocked[i, j]
    trees = x[free & wood[i, j] & (p < dense)]
    trees = trees[np.array([np.hypot(*(road[::15] - t).T).min() < 620 for t in trees], bool)] if len(trees) else trees # further off nobody sees them
    deep = away[tuple(np.round((trees[:, ::-1] - at[::-1]) / CELL).astype(int).T)] > 165 if len(trees) else np.zeros(0, bool)
    town = gauss(built.astype(float), 6) > 0.0009
    if name == "motorway":
        lone = free & ~wood[i, j] & (p < np.where(edge < 60, 0.05, 0.012))
    elif name in ("hunza", "passu"): # poplars by the fields and houses
        lone = free & (town | field)[i, j] & (p < 0.085) & (edge < 330)
    elif name == "abbott":
        lone = free & ~wood[i, j] & (p < np.where(town[i, j], 0.05, 0.02))
    else:
        lone = np.zeros(len(x), bool)
    rocks = x[free & (steep[i, j] > 0.35) & (steep[i, j] < 1.0) & (edge < 130) & (rng.random(len(x)) < {"naran": 0.05, "babusar": 0.05, "hunza": 0.09, "passu": 0.09}.get(name, 0.0))]
    pic = np.dstack([gauss(field.astype(float), 1.0) * (0.6 if name == "abbott" else 1.0), gauss(wood.astype(float), 1.5), np.clip(gauss(built.astype(float), 3) * 22, 0, 1),
        gauss((grown(wet, 5)).astype(float), 1.5)])
    pic = (np.clip(pic, 0, 1) * 255).astype(np.uint8)
    # ---------------- Water, in squares of 20 m that reach under the bank ----------------
    water = []
    if wet.any():
        w4 = grown(wet, 3)
        for a in range(0, size[1] - 5, 4):
            for b in range(0, size[0] - 5, 4):
                if w4[a:a + 5, b:b + 5].any() and wet[max(a - 4, 0):a + 9, max(b - 4, 0):b + 9].any():
                    water.append((a // 4, b // 4))
        lv = np.round((level[::4, ::4]) * 64) / 64
        water = [v for a, b in water for v in (b, a, lv[a, b], lv[a, b + 1], lv[a + 1, b + 1], lv[a + 1, b])]
    # ---------------- The mountains around ----------------
    f0 = np.floor((at - FAR) / FAR_CELL) * FAR_CELL + at % FAR_CELL
    fs = (np.ceil((at + size * CELL + FAR - f0) / FAR_CELL)).astype(int) + 1
    GX, GZ = np.meshgrid(f0[0] + np.arange(fs[0]) * FAR_CELL, f0[1] + np.arange(fs[1]) * FAR_CELL)
    far = pl.height(GX, GZ, True) - 1.0
    if name in ("hunza", "passu"): # the heights from space round the spires off
        fy, fx = np.gradient(far, FAR_CELL)
        ridge = 1 - np.abs(wave(far.shape, 5, 71)) * 1.6 + 0.5 * (1 - np.abs(wave(far.shape, 3, 72)) * 1.6)
        far += 150 * np.clip(ridge - 0.7, -0.4, 1) * np.clip((np.hypot(fx, fy) - 0.45) / 0.5, 0, 1)
    inside = (GX >= at[0]) & (GX <= at[0] + (size[0] - 1) * CELL) & (GZ >= at[1]) & (GZ <= at[1] + (size[1] - 1) * CELL)
    far[inside] = at_(H, GX[inside], GZ[inside]) - 0.4
    spans = [v for a in range(0, size[1] - 1, TILE) for b in range(0, size[0] - 1, TILE) for q in [H[a:a + TILE + 1, b:b + TILE + 1]] for v in (q.min(), q.max())]
    return dict(name=name, pl=pl, road=road, hy=hy, half=half, at=at, size=size, H=H, spans=spans, houses=houses, mapped=mapped, trees=trees, deep=deep, lone=x[lone], rocks=rocks, water=water,
        far=far, far_at=f0, far_size=fs, pic=pic, snow=c["snow"])

def picture(d): # to look at
    H, at = d["H"], d["at"]
    gy, gx = np.gradient(H)
    sh = np.clip(0.75 - 0.10 * (gx + gy), 0.15, 1.35)[..., None]
    p = d["pic"][..., :3].astype(float) / 255
    c = np.full(H.shape + (3,), (120, 110, 85.0))
    c = c * (1 - p[..., 1:2]) + np.array((40, 85, 35)) * p[..., 1:2]
    c = c * (1 - 0.7 * p[..., :1]) + np.array((130, 150, 60)) * 0.7 * p[..., :1]
    im = Image.fromarray(np.clip(c * sh, 0, 255).astype(np.uint8))
    g = ImageDraw.Draw(im)
    P = lambda x, z: ((x - at[0]) / CELL, (z - at[1]) / CELL)
    w = np.array(d["water"]).reshape(-1, 6)
    for b, a in w[:, :2]:
        g.rectangle((b * 4, a * 4, b * 4 + 4, a * 4 + 4), fill=(30, 140, 170))
    g.line([P(*q) for q in d["road"]], fill=(20, 20, 20), width=5)
    for h in d["houses"]:
        x, y = P(h[0], h[1])
        g.rectangle((x - 1, y - 1, x + 1, y + 1), fill=(220, 60, 40))
    for m in d["pl"].mouths:
        x, y = P(*d["road"][m])
        g.ellipse((x - 6, y - 6, x + 6, y + 6), outline=(255, 255, 0), width=2)
    return im

def report(d):
    road, hy, (m0, m1) = d["road"], d["hy"], d["pl"].mouths
    seg = np.hypot(*np.diff(road, axis=0).T)
    print("%-9s %.1f km open, %.0f -> %.0f m (%.0f..%.0f), steepest %.1f %%, tightest %.0f m | land %d x %d, %.0f..%.0f | houses %d (%d mapped), trees %d + %d, rocks %d, water %d"
        % (d["name"], seg[m0:m1].sum() / 1e3, hy[m0], hy[m1], hy.min(), hy.max(), np.abs(np.diff(hy) / seg).max() * 100, radius(road).min(), *d["size"], d["H"].min(), d["H"].max(),
            len(d["houses"]), d["mapped"], len(d["trees"]), len(d["lone"]), len(d["rocks"]), len(d["water"]) // 6), flush=True)

def jobs(): # where two places run different ways the tunnel between them turns by 90 degrees; else it swings out and back, so that nobody sees through it
    ways = [S] + [PLACES[nm]["go"] for nm in ORDER] + [N]
    turn = [0 if a == b else 1 for a, b in zip(ways, ways[1:])] # all corners turn to the left
    return [(nm, math.radians(45 if turn[i] else 35), math.radians(-45 if turn[i + 1] else 35)) for i, nm in enumerate(ORDER)]

# ---------------- Everything into the game's world ----------------
def write(all_):
    first = re.search(r"const EXIT_AT := Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)", open(HOME + "/scripts/islamabad_data.gd").read())
    x, y, z = map(float, first.groups()) # the border in the tunnel out of Islamabad
    out = "extends RefCounted\n# Made by tools/make_pak.py: do not edit. Map data (c) OpenStreetMap contributors, ODbL 1.0; heights: NASA SRTM.\n\nconst PLACES := {\n"
    for d in all_:
        c = PLACES[d["name"]]
        go, up = np.array((x, z)) - d["road"][0], y - d["hy"][0]
        road, hy = d["road"] + go, d["hy"] + up
        x, y, z = road[-1][0], hy[-1], road[-1][1]
        at, far_at = d["at"] + go, d["far_at"] + go
        flat = lambda p: (np.asarray(p, float).reshape(-1, 2) + go).ravel()
        h = np.array(d["houses"], float).reshape(-1, 10)
        h[:, :2] += go
        h[:, 6:8] += up
        w = np.array(d["water"], float).reshape(-1, 6)
        w[:, 2:] += up
        parts = {
            "LAND": (d["H"] + up).ravel(),
            "HILL": np.c_[road, hy, d["half"]].ravel(), "HOUSES": h.ravel(), "WOODS": flat(d["trees"][~d["deep"]]), "DEEP": flat(d["trees"][d["deep"]]), "LONE": flat(d["lone"]), "ROCKS": flat(d["rocks"]),
            "WATER": w.ravel(), "FAR_LAND": (d["far"] + up).ravel(), "SPANS": np.array(d["spans"]) + up}
        of, start = {}, 0
        for k, v in parts.items():
            of[k] = (start, len(v))
            start += len(v)
        raw = np.concatenate([np.asarray(v, "<f4") for v in parts.values()]).tobytes()
        with open(HOME + "/assets/pak_%s.bin" % d["name"], "wb") as f:
            f.write(gzip.compress(raw, 9, mtime=0))
        Image.fromarray(d["pic"], "RGBA").save(HOME + "/assets/pak_%s.png" % d["name"])
        m0, m1 = d["pl"].mouths
        marks = []
        for lat, lon, nm in c["marks"]:
            q = d["pl"].flat([lat], [lon])[0]
            marks.append('[%d, "%s"]' % (m0 + int(np.argmin(np.hypot(*(d["road"][m0:m1] - q).T))), nm))
        real = int(round(float(d["hy"][m0])))
        out += '\t%s = {title = "%s", AT = Vector2(%.2f, %.2f), SIZE = Vector2i(%d, %d), CELL = %.1f, FAR_AT = Vector2(%.2f, %.2f), FAR_SIZE = Vector2i(%d, %d), FAR_CELL = %.1f,\n' % (
            d["name"], c["title"], *at, *d["size"], CELL, *far_at, *d["far_size"], FAR_CELL)
        out += '\t\tmouths = [%d, %d], points = %d, sea = %.1f, snow = %.1f, look = Vector4(%.2f, %.2f, %.2f, %.2f), marks = [%s],\n' % (
            m0, m1 if not d["pl"].last else -1, len(d["road"]), d["hy"][m0] - hy[m0], c["snow"] - (d["hy"][m0] - hy[m0]), c["rocky"], c["steppe"], c["far"], c["field"], ", ".join(marks))
        out += "\t\tPARTS = {%s}},\n" % ", ".join("%s = [%d, %d]" % (k, *v) for k, v in of.items())
    out += "}\n\n# x, z of every 12th point of the roads, for the map of the world\nconst ROADS := {\n"
    x, y, z = map(float, first.groups())
    for d in all_:
        road = d["road"] + np.array((x, z)) - d["road"][0]
        x, z = road[-1]
        out += "\t%s = [%s],\n" % (d["name"], ", ".join("%d" % v for v in np.r_[road[::12], road[-1:]].ravel()))
    open(HOME + "/scripts/pak_data.gd", "w").write(out + "}\n")

if __name__ == "__main__":
    want = sys.argv[1:]
    with ProcessPoolExecutor(4) as pool: # each needs about 400 MB
        all_ = []
        for d in pool.map(build, [j for j in jobs() if not want or j[0] in want]):
            report(d)
            all_.append(d)
    if want:
        for d in all_:
            picture(d).save("/tmp/pak_%s.png" % d["name"])
    else:
        write(all_)
