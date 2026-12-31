#!/usr/bin/env python3
# ISLAMABAD: the land, roads, houses and woods of scripts/islamabad.gd, from two open sources kept in tools/islamabad:
#   osm.json.gz  roads, outlines of houses, parks: (c) OpenStreetMap contributors, ODbL 1.0. What this file makes of them is a
#                derived database under the same licence: the game must name them (scripts/islamabad.gd CREDIT).
#   dem.npy      heights every 30 m: NASA SRTM, public domain.
# Writes assets/islamabad_land.bin (heights), assets/islamabad_map.bin (all else), assets/islamabad_mask.png, scripts/islamabad_data.gd.
#   python3 tools/make_islamabad.py          (5 s)
#   python3 tools/make_islamabad.py fetch    (loads both sources anew first)
import gzip, json, math, os, random, sys, urllib.parse, urllib.request
from collections import defaultdict
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
import town_lanes

HOME = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = HOME + "/tools/islamabad/"
LAT0, LON0 = 33.690, 73.020
KY = 110922.0
KX = 111320.0 * math.cos(math.radians(33.73))
# metres east and north of LAT0, LON0 -> the game's x (east) and z (south). The world is empty south of the valley.
EAST, NORTH = 2800.0, 10600.0
SEA = 570.0                       # m above the sea that are y = 0
X0, Z0, NX, NZ, CELL = -1600, 2600, 641, 1041, 5.0 # the land: north-west corner, points, m between them
TILE = 40                         # land.gd
BOX = (-1400, 4980, 1320, 7200)   # the town: x, z of its corners. Roads end there
FAR = 700                         # m around it in which houses are drawn, but cannot be reached
DEM = (33.87, 73.00, 760, 620)    # latitude of the first row, longitude of the first column, rows, columns of dem.npy
HALF = {"trunk": 5.0, "primary": 5.0, "secondary": 4.2, "tertiary": 3.8, "residential": 3.2, "unclassified": 3.2, "living_street": 3.0, "service": 2.6}
HILL = 4.6                        # half width of the mountain road, wider than the real one
AVENUE = (-520, -440)              # x between which the two carriageways of Faisal Avenue leave the town in the south
HILL_ROADS = ("Damn-i-koh Road", "Pir Sohawa Road")
FAR_CELL = 100
BEND, STEEP = 16.0, 0.14          # tightest bend (m) and steepest climb of it
STEP = 5.0
PACE = {"trunk": 18.0, "primary": 17.0, "secondary": 14.0, "tertiary": 12.0, "residential": 8.5, "unclassified": 8.5} # m/s of the traffic, which keeps off the other kinds
BED = 0.35                        # m the land lies below a road
rng = np.random.default_rng(7)
random.seed(4)

def fetch():
    q = """[out:json][timeout:90][bbox:33.690,73.020,33.765,73.110];
(way[highway];way[building];relation[building];way[natural~"water|wood"];way[leisure];way[landuse];);out geom qt;"""
    r = urllib.request.Request("https://overpass-api.de/api/interpreter", urllib.parse.urlencode({"data": q}).encode(), {"User-Agent": "osm-extract/1.0"})
    els = json.load(urllib.request.urlopen(r, timeout=120))["elements"]
    save_osm(els)
    raw = gzip.decompress(urllib.request.urlopen("https://elevation-tiles-prod.s3.amazonaws.com/skadi/N33/N33E073.hgt.gz", timeout=120).read())
    save_dem(np.frombuffer(raw, ">i2").reshape(3601, 3601))

def save_dem(all_):
    r, c = round((34 - DEM[0]) * 3600), round((DEM[1] - 73) * 3600)
    np.save(SRC + "dem.npy", all_[r:r + DEM[2], c:c + DEM[3]].astype(np.int16))

def save_osm(els):
    keep = ("highway", "building", "natural", "landuse", "leisure", "name", "name:en", "lanes", "oneway", "height", "building:levels", "layer", "tunnel", "bridge", "service", "junction")
    out = []
    for e in els:
        t = {k: v for k, v in e.get("tags", {}).items() if k in keep}
        parts = [e["geometry"]] if e.get("geometry") else [m["geometry"] for m in e.get("members", []) if m.get("role") == "outer" and m.get("geometry")]
        for g in parts:
            out.append({"t": t, "g": [[round(p["lon"], 6), round(p["lat"], 6)] for p in g if p]})
    with open(SRC + "osm.json.gz", "wb") as f:
        f.write(gzip.compress(json.dumps(out, ensure_ascii=False, separators=(",", ":")).encode(), 9, mtime=0))

# ---------------- Heights ----------------
dem = None
def height(x, z): # of the real ground, m above SEA
    r = (DEM[0] - (LAT0 + (NORTH - z) / KY)) * 3600
    c = (LON0 + (x + EAST) / KX - DEM[1]) * 3600
    r, c = np.clip(r, 0, DEM[2] - 1.001), np.clip(c, 0, DEM[3] - 1.001)
    a, b = np.floor(r).astype(int), np.floor(c).astype(int)
    f, g = r - a, c - b
    return (dem[a, b] * (1 - g) + dem[a, b + 1] * g) * (1 - f) + (dem[a + 1, b] * (1 - g) + dem[a + 1, b + 1] * g) * f - SEA

def blur(h, r, n=3):
    k = np.ones(2 * r + 1) / (2 * r + 1)
    for _ in range(n):
        for ax in (0, 1):
            h = np.apply_along_axis(lambda v: np.convolve(np.pad(v, r, mode="edge"), k, "valid"), ax, h)
    return h

def at(grid, x, z):
    v, u = np.clip((np.asarray(z) - Z0) / CELL, 0, NZ - 1.001), np.clip((np.asarray(x) - X0) / CELL, 0, NX - 1.001)
    i, j = v.astype(int), u.astype(int)
    f, g = v - i, u - j
    return (grid[i, j] * (1 - g) + grid[i, j + 1] * g) * (1 - f) + (grid[i + 1, j] * (1 - g) + grid[i + 1, j + 1] * g) * f

# ---------------- Lines ----------------
def inside(p, r, m=0.0):
    return r[0] - m <= p[0] <= r[2] + m and r[1] - m <= p[1] <= r[3] + m

def clip(p, r): # the parts of a line inside r; each with [cut at its start, at its end]
    out, cur, cut = [], [], [False, False]
    for a, b in zip(p, p[1:]):
        t0, t1 = 0.0, 1.0
        for k in (0, 1):
            d = b[k] - a[k]
            if abs(d) < 1e-9:
                if not r[k] <= a[k] <= r[k + 2]:
                    t0, t1 = 1.0, 0.0
                continue
            s, e = sorted(((r[k] - a[k]) / d, (r[k + 2] - a[k]) / d))
            t0, t1 = max(t0, s), min(t1, e)
        if t0 >= t1:
            continue
        q = lambda t: (a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t)
        if not cur or t0 > 0:
            cur, cut = [q(t0)], [t0 > 0, False]
        cur.append(q(t1))
        if t1 < 1:
            out.append((cur, [cut[0], True]))
            cur = []
    if len(cur) > 1:
        out.append((cur, cut))
    return out

def resample(p, step):
    p = np.asarray(p, float)
    s = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    keep = np.r_[True, np.diff(s) > 1e-6]
    p, s = p[keep], s[keep]
    if len(s) < 2 or s[-1] < 1.0:
        return None
    u = np.linspace(0, s[-1], max(2, int(round(s[-1] / step)) + 1))
    return np.c_[np.interp(u, s, p[:, 0]), np.interp(u, s, p[:, 1])]

def smooth(p, sigma): # a line of points 1 m apart; both ends stay
    if sigma <= 0 or len(p) < 5:
        return p
    r = min(int(sigma * 3), len(p) - 1)
    k = np.exp(-0.5 * (np.arange(-r, r + 1) / sigma) ** 2)
    k /= k.sum()
    q = np.r_[2 * p[0] - p[r:0:-1], p, 2 * p[-1] - p[-2:-r - 2:-1]]
    return np.c_[np.convolve(q[:, 0], k, "valid"), np.convolve(q[:, 1], k, "valid")]

def radius(p, k=3): # of the bend at every point but the first and last k
    a, b, c = p[:-2 * k], p[k:-k], p[2 * k:]
    turn = np.abs((b - a)[:, 0] * (c - a)[:, 1] - (b - a)[:, 1] * (c - a)[:, 0]) / 2
    return np.hypot(*(b - c).T) * np.hypot(*(a - c).T) * np.hypot(*(a - b).T) / np.maximum(4 * turn, 1e-6)

def open_bends(p, r): # the drawn hairpins are too tight for a fast car: push their legs apart until none is tighter than r
    for turn in range(900):
        move, count = np.zeros(p.shape), np.zeros((len(p), 1))
        for k in (3, 5):
            i = np.flatnonzero(radius(p, k) < r) + k
            i = i[(i > 12) & (i < len(p) - 12)]
            half = min(k * 3.0 / r, 1.5)
            c, s = p[i + k] - p[i - k], p[i] - (p[i + k] + p[i - k]) / 2
            long_, deep = np.hypot(*c.T)[:, None], np.hypot(*s.T)[:, None]
            c, s = c / np.maximum(long_, 1e-3), s / np.maximum(deep, 1e-3)
            wider, less = np.maximum(2 * r * math.sin(half) - long_, 0) / 2, np.maximum(deep - r * (1 - math.cos(half)), 0) / 2
            for j, m in ((i + k, c * wider + s * less), (i - k, s * less - c * wider), (i, -s * less)):
                np.add.at(move, j, m)
                np.add.at(count, j, 1)
        if not count.any():
            break
        p = p + 0.3 * move / np.maximum(count, 1)
        by = np.convolve(count[:, 0] > 0, np.ones(31), "same")[1:-1, None] > 0 # the rest of the road stays as it is
        p[1:-1] += 0.12 * by * (p[:-2] + p[2:] - 2 * p[1:-1])
        p = resample(p, 3.0)
    return p

def no_steeper(y, step, most): # heights of a road, changed as little as possible
    up, down = y.copy(), y.copy()
    for i in range(1, len(y)):
        up[i] = min(max(y[i], up[i - 1] - most * step), up[i - 1] + most * step)
    for i in range(len(y) - 2, -1, -1):
        down[i] = min(max(y[i], down[i + 1] - most * step), down[i + 1] + most * step)
    return (up + down) / 2

TUNNEL = 219.0 # m from a tunnel's mouth to the border in its middle

def tunnel_line(p, d, turn): # from the mouth p into the hill, heading d: 24 m straight, round by `turn`, and 12 m straight, in steps of 3 m
    n = int(TUNNEL / 3.0)
    k = n - 12
    a, out = math.atan2(d[1], d[0]), []
    p = np.array(p, float)
    for i in range(n):
        h = a + turn * min(max((i - 7.5) / k, 0.0), 1.0)
        p = p + 3.0 * np.array((math.cos(h), math.sin(h)))
        out.append(p)
    return np.array(out)

def tunnel_land(H, X, Z, line, y, way): # the ground made into a hill over the tunnel; scripts/islamabad.gd cuts it open
    s = (X - line[0][0]) * way[0] + (Z - line[0][1]) * way[1] # m behind the mouth
    side = np.abs((X - line[0][0]) * way[1] - (Z - line[0][1]) * way[0])
    d = np.full(H.shape, 1e9)
    for q in line[::3]:
        d = np.minimum(d, np.hypot(X - q[0], Z - q[1]))
    ease = lambda t: np.clip(t, 0, 1) ** 2 * (3 - 2 * np.clip(t, 0, 1))
    over = np.where(s > 0.1, 1 - ease((d - 30.0) / 130.0), 0) # how much of the hill a point behind the mouth is
    beside = np.where((s <= 0.1) & (side > 13.0), ease((side - 13.0) / 14.0) * (1 - ease(-s / 55.0)) * (1 - ease((side - 45.0) / 110.0)), 0)
    top = H + (y + 15.0 + 16.0 * ease(s / 90.0) - H) * over + (y + 14.0 - H) * beside
    return np.maximum(H, top)

def join(ways, but): # [points, key] whose ends meet, and nothing else does there, become one; not at the points `but`
    ends = defaultdict(list)
    for i, (p, key) in enumerate(ways):
        for q in (p[0], p[-1]):
            ends[q].append(i)
    through = defaultdict(int)
    for p, _ in ways:
        for q in p[1:-1]:
            through[q] += 1
    gone = {}
    def now(i):
        while i in gone:
            i = gone[i]
        return i
    for q, who in ends.items():
        if len(who) != 2 or through[q] or q in but:
            continue
        a, b = now(who[0]), now(who[1])
        if a == b or ways[a][1] != ways[b][1]:
            continue
        p, r = ways[a][0], ways[b][0]
        if p[-1] != q:
            p = p[::-1]
        if r[0] != q:
            r = r[::-1]
        if p[-1] != q or r[0] != q:
            continue
        ways[a] = (p + r[1:], ways[a][1])
        gone[b] = a
    return [w for i, w in enumerate(ways) if i not in gone]

def area(p):
    return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(p, p[1:] + p[:1])) / 2

def main():
    global dem
    if "fetch" in sys.argv:
        fetch()
    dem = np.load(SRC + "dem.npy").astype(np.float32)
    els = json.loads(gzip.decompress(open(SRC + "osm.json.gz", "rb").read()))
    flat = lambda g: [(round((a - LON0) * KX - EAST, 2), round(NORTH - (b - LAT0) * KY, 2)) for a, b in g]
    ways, hill, houses, away, woods, parks, water = [], [], [], [], [], [], []
    mosque = None
    oneway = set() # [from, to] of each stretch
    land = (X0 + 120, Z0 + 130, X0 + (NX - 1) * CELL - 120, 7400)
    for e in els:
        t, p = e["t"], flat(e["g"])
        kind = t.get("highway", "").replace("_link", "")
        if len(p) < 2:
            continue
        if t.get("oneway", "yes" if t.get("junction") == "roundabout" else "no") == "yes":
            oneway.update(zip(p, p[1:]))
        if kind == "secondary" and t.get("name") in HILL_ROADS:
            hill.append((t["name"], p))
        elif "building" in t and len(p) > 3:
            p = p[:-1] if p[0] == p[-1] else p
            mid = (sum(a[0] for a in p) / len(p), sum(a[1] for a in p) / len(p))
            if t.get("name:en") == "Faisal Mosque":
                mosque = p
            elif inside(mid, BOX, FAR) and abs(area(p)) > 25:
                (houses if inside(mid, BOX, -6) else away).append((p, t))
        elif kind in HALF and t.get("tunnel") != "yes" and t.get("service") not in ("driveway", "parking_aisle"):
            ways.append((p, kind))
        elif t.get("natural") == "water":
            water.append(p)
        elif t.get("natural") == "wood" or t.get("landuse") == "forest":
            woods.append(p)
        elif t.get("leisure") in ("park", "garden", "pitch") or t.get("landuse") == "grass":
            parks.append(p)

    # the mountain road in one line from the town up: its longest piece begins there, then whatever goes on where the line ends
    line = max((p for n, p in hill if n == HILL_ROADS[0]), key=len)
    ways += [(p, "secondary") for n, p in hill if n == HILL_ROADS[0] and p is not line]
    pieces = [p for n, p in hill if n != HILL_ROADS[0]]
    while True:
        on = [p if p[0] == line[-1] else p[::-1] for p in pieces if line[-1] in (p[0], p[-1])]
        if not on:
            break
        p = min(on, key=len) # of the two sides round an island, one
        pieces = [q for q in pieces if q != p and q[::-1] != p and {q[0], q[-1]} != {p[0], p[-1]}]
        line = line + p[1:]
    line = max(clip(line, land), key=lambda c: len(c[0]))[0]
    hill = open_bends(resample(smooth(resample(line, 1.0), 5.0), 3.0), BEND)

    X, Z = np.meshgrid(X0 + np.arange(NX) * CELL, Z0 + np.arange(NZ) * CELL)
    raw = height(X, Z)
    low, high = blur(raw, 10), blur(raw, 3)
    w = np.clip((low - 35) / 50, 0, 1) # in the town the radar saw roofs: only the lie of the land is left of it
    H = low * (1 - w) + high * w
    hy = at(H, hill[:, 0], hill[:, 1])
    k = np.hanning(43)
    k /= k.sum()
    for _ in range(2):
        hy = np.convolve(np.pad(no_steeper(hy, 3.0, STEEP), 21, mode="reflect", reflect_type="odd"), k, "valid")

    # the ground beside the mountain road is cut and filled to its height
    best, lie = np.full(H.shape, 1e9), np.zeros(H.shape)
    fine = np.linspace(0, len(hill) - 1, (len(hill) - 1) * 2 + 1)
    for x, z, y in zip(np.interp(fine, range(len(hill)), hill[:, 0]), np.interp(fine, range(len(hill)), hill[:, 1]), np.interp(fine, range(len(hill)), hy)):
        i, j = int((z - Z0) / CELL), int((x - X0) / CELL)
        s = (slice(max(i - 6, 0), i + 8), slice(max(j - 6, 0), j + 8))
        d = np.hypot(X[s] - x, Z[s] - z)
        m = d < best[s]
        best[s], lie[s] = np.where(m, d, best[s]), np.where(m, y, lie[s])
    t = np.clip((best - 10.0) / 15.0, 0, 1)
    t = t * t * (3 - 2 * t)
    H = np.where(best < 1e8, lie * (1 - t) + H * t, H)

    # Faisal Avenue leads on to the motorway: its two carriageways become one road that goes into a tunnel (make_pak.py goes on from there)
    ends = [(c[k], c[k - 1] if k else c[1]) for p, kind in join(ways, line) if kind in ("trunk", "primary", "secondary") for c, how in clip(p, BOX) for k in (0, -1)
        if how[k] and c[k][1] > BOX[3] - 1 and AVENUE[0] < c[k][0] < AVENUE[1]]
    assert len(ends) == 2, ends
    ends_south = ends
    mid = np.mean([e[0] for e in ends], 0)
    way = np.sum([(np.array(q) - r) / math.dist(q, r) for q, r in ends], 0)
    a, exit_ = math.atan2(way[1], way[0]), [mid]
    for i in range(27): # round to the south, 145 m wide
        exit_.append(exit_[-1] + 3.0 * np.array((math.cos(a), math.sin(a))))
        a += (math.pi / 2 - a) / (27 - i)
    mouth = np.array((round(exit_[-1][0] / 20) * 20.0, math.ceil((exit_[-1][1] + 70) / 20) * 20.0)) # on the corner of a square of the land
    t = np.linspace(0, 1, 30)[1:, None]
    exit_ = np.r_[np.array(exit_), exit_[-1] + (mouth - exit_[-1]) * np.c_[3 * t * t - 2 * t ** 3, t]]
    exit_ = resample(exit_, 3.0)
    exit_mouth = len(exit_) - 1
    exit_ = np.r_[exit_, tunnel_line(mouth, (0.0, 1.0), math.radians(35))]
    exit_y = float(at(H, *mid))
    d = np.full(H.shape, 1e9)
    for q in exit_[:exit_mouth + 1:3]:
        d = np.minimum(d, np.hypot(X - q[0], Z - q[1]))
    t = np.clip((d - 24.0) / 60.0, 0, 1)
    H = exit_y + (H - exit_y) * t * t * (3 - 2 * t)
    H = tunnel_land(H, X, Z, exit_[exit_mouth:], exit_y, (0.0, 1.0))
    exit_half = 14.7 + (9.0 - 14.7) * np.clip((np.arange(len(exit_)) - 8) / (exit_mouth - 14), 0, 1)

    def mask(polys):
        im = Image.new("L", (NX, NZ))
        d = ImageDraw.Draw(im)
        for p in polys:
            if len(p) > 2:
                d.polygon([((a - X0) / CELL, (b - Z0) / CELL) for a, b in p], fill=255)
        return np.array(im) / 255.0
    # no hill may reach through the terrace of the great mosque; on its lower side it stands on a wall
    foot = float(np.median(at(H, *np.array(mosque).T)))
    level = blur(np.array(Image.fromarray((mask([mosque]) * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(11))) / 255.0, 2, 1)
    H = H * (1 - level) + np.minimum(H, foot) * level
    terrace = mask([mosque])

    # the mountains around, down to where the haze takes them; along the edge of the land as high as it is
    fx, fz = np.arange(-4600, 5401, FAR_CELL), np.arange(-3400, 10101, FAR_CELL)
    GX, GZ = np.meshgrid(fx, fz)
    far_raw = height(GX, GZ)
    lowf = blur(far_raw, 1, 2)
    w = np.clip((lowf - 35) / 50, 0, 1)
    far_land = lowf * (1 - w) + far_raw * w - 1.0
    edge = (GX >= X0) & (GX <= X0 + (NX - 1) * CELL) & (GZ >= Z0) & (GZ <= Z0 + (NZ - 1) * CELL)
    far_land[edge] = at(H, GX[edge], GZ[edge]) - 0.4
    def far_at(x, z):
        v, u = (z - fz[0]) / FAR_CELL, (x - fx[0]) / FAR_CELL
        i, j = int(v), int(u)
        return float(far_land[i:i + 2, j:j + 2].min())

    # streets
    cut = []
    for p, kind in join(ways, line): # the mountain road ends where two others meet
        for c, ends in clip(p, BOX):
            cut.append((c, kind, ends))
    nodes = defaultdict(int, {q: 1 for q in line})
    for c, _, _ in cut:
        nodes[c[0]] += 1
        nodes[c[-1]] += 1
        for q in c[1:-1]:
            nodes[q] += 2
    roads, bars, drawn = [], [], []
    for c, kind, ends in cut:
        big = kind in ("trunk", "primary", "secondary")
        p = resample(c, 1.0)
        if p is None or at(terrace, p[:, 0], p[:, 1]).max() > 0.2 or (len(p) < 14 and nodes[c[0]] < 2 and nodes[c[-1]] < 2):
            continue
        p = smooth(p, 6.0 if big else 3.4)
        for k, inner in ((0, 1), (-1, -2)): # under the road it joins, so that no corner of land shows
            if nodes[c[k]] > 1 and not ends[k]:
                d = p[k] - p[inner]
                p = np.r_[[p[0] + d / np.hypot(*d) * 1.8], p] if k == 0 else np.r_[p, [p[-1] + d / np.hypot(*d) * 1.8]]
            if ends[k] and big and math.dist(p[k], mid) < 20: # the motorway begins at a right angle: no grass between it and the avenue
                d, e = p[k] - p[inner], exit_[1] - exit_[0]
                p = np.r_[p, [p[k]]] if k else np.r_[[p[k]], p]
                p[k] += d * max((mid - p[k]).dot(e) / d.dot(e) + 1.5 / np.hypot(*d), 0)
            elif ends[k] and len(p) > 8:
                d = p[k] - p[4 if k == 0 else -5]
                bars.append((*(p[k] - d / np.hypot(*d) * 6.0), math.atan2(d[0], d[1]), HALF[kind]))
        p = resample(p, STEP)
        if p is not None:
            roads.append([p, kind, HALF[kind], big])
            drawn.append(c)

    # which points lie on another road: no lines there. Everything that is road: a fine picture of it
    seg, owner, wide = [], [], []
    for i, (p, _, h, _) in enumerate(roads + [[hill, "hill", HILL, True], [exit_[:exit_mouth + 1], "exit", 14.7, True]]):
        seg.append(np.c_[p[:-1], p[1:]])
        owner.append(np.full(len(p) - 1, i))
        wide.append(np.full(len(p) - 1, h))
    seg, owner, wide = np.concatenate(seg), np.concatenate(owner), np.concatenate(wide)
    lots = defaultdict(list)
    for i, s in enumerate(seg):
        for a in range(int((min(s[0], s[2]) - 14) // 40), int((max(s[0], s[2]) + 14) // 40) + 1):
            for b in range(int((min(s[1], s[3]) - 14) // 40), int((max(s[1], s[3]) + 14) // 40) + 1):
                lots[a, b].append(i)
    lots = {k: np.array(v) for k, v in lots.items()}
    def gap(x, z, but=-1): # m from the nearest edge of a road, not of road `but`; negative: on it
        i = lots.get((int(x // 40), int(z // 40)))
        if i is None:
            return 99.0
        i = i[owner[i] != but]
        if not len(i):
            return 99.0
        a, d = seg[i, :2], seg[i, 2:] - seg[i, :2]
        u = np.clip(((np.array((x, z)) - a) * d).sum(1) / np.maximum((d * d).sum(1), 1e-6), 0, 1)
        return float((np.hypot(*(a + d * u[:, None] - (x, z)).T) - wide[i]).min())
    out_roads = []
    for i, (p, kind, h, big) in enumerate(roads):
        plain = [float(gap(x, z, i) < h + 0.6) for x, z in p]
        t = np.gradient(p, axis=0)
        l = np.c_[t[:, 1], -t[:, 0]] / np.hypot(*t.T)[:, None] * h
        a, b = at(H, *(p + l).T), at(H, *(p - l).T) # both edges lie on the ground: roads that cross fit together
        out_roads.append((h, float(big), p, (a + b) / 2, (a - b) / 2 / h, plain))
    # where the traffic drives. In the game it keeps to the right: one-way streets are turned round
    net = []
    for (h, _, p, y, tilt, _), (_, kind, _, _), c in zip(out_roads, roads, drawn):
        if kind in PACE:
            c, m = town_lanes.unfold(c)
            if m: # the map has this street twice, and join() has made one line of it that comes back
                n = max(2, int((m + 1.8) / STEP))
                p, y, tilt = p[:n], y[:n], tilt[:n]
            on = [(b, a) in oneway for a, b in zip(c, c[1:])]
            back = [(a, b) in oneway for a, b in zip(c, c[1:])]
            way = 0 if 2 * (sum(on) + sum(back)) < len(on) else 1 if sum(on) > sum(back) else -1
            lanes = [[1, h * 0.5], [-1, h * 0.5]] if way == 0 else [[way, -h * 0.45], [way, h * 0.45]] if h > 4.0 else [[way, 0.0]]
            net.append(town_lanes.Road(p, y, tilt, lanes, PACE[kind], h, [("exit", q) for q, _ in ends_south if q == c[0]] + [(q, q) for q in c] + [("exit", q) for q, _ in ends_south if q == c[-1]], h < 3.5))
    net.append(town_lanes.Road(hill[:-9], hy[:-9], 0 * hy[:-9], [[1, HILL * 0.5], [-1, HILL * 0.5]], PACE["secondary"], 4.2, [(q, q) for q in line], open_=True))
    inner, outer = np.interp(exit_half, (9.0, 14.7), (2.25, 3.15)), np.interp(exit_half, (9.0, 14.7), (6.75, 6.85)) # as in scripts/way_traffic.gd
    net.append(town_lanes.Road(exit_, 0 * exit_half + exit_y, 0 * exit_half, [[d, o] for d in (1, -1) for o in (inner, outer)], PACE["trunk"], 5.0, [("exit", exit_[0])], open_=True))
    lanes, lights = town_lanes.lay(net)

    # the mountain road's rail is open where another road joins, and where it is still in the town
    joins = np.array([gap(x, z, len(roads)) < 13.0 for x, z in hill])
    joins[:int(np.flatnonzero(joins[:260]).max(initial=0)) + 12] = True
    held = 1.0 - joins

    # houses that stand on a road give way: outlines and lines were drawn by different people
    kept, on_road = [], 0
    for p, t in houses:
        ring = resample(p + p[:1], 2.0)
        if min(gap(x, z) for x, z in ring) < 0.5 or np.hypot(*(exit_ - ring[0]).T).min() < 45:
            on_road += 1
            continue
        kept.append((p, t))
    def record(p, t):
        if area(p) < 0:
            p = p[::-1]
        a = area(p)
        shop = t.get("building") in ("retail", "commercial", "office", "hotel", "supermarket")
        try:
            floors = max(1, round(float(t["height"]) / 3.3)) if "height" in t else int(float(t["building:levels"]))
        except (KeyError, ValueError):
            floors = random.choice((3, 4, 5)) if shop or a > 900 else random.choice((2, 2, 2, 3)) if a > 90 else 1
        y = min(float(at(H, *q)) if inside(q, (X0, Z0, X0 + (NX - 1) * CELL, Z0 + (NZ - 1) * CELL)) else far_at(*q) for q in p)
        return [float(shop), float(floors), y - 0.6, float(len(p))] + [c for q in p for c in q]
    town = [record(p, t) for p, t in kept]
    around = [record(p, t) for p, t in away if abs(area(p)) > 60 and np.hypot(*(exit_ - p[0]).T).min() > 100]

    # the land lies lower under a road, so that only the road is seen and driven on
    down = np.zeros(H.shape)
    for i in range(NZ):
        for j in range(NX):
            if (int(X[i, j] // 40), int(Z[i, j] // 40)) in lots:
                g = gap(X[i, j], Z[i, j])
                if g < 7.0:
                    down[i, j] = BED * min(1.0, (7.0 - g) / 5.0)
    solid = (H - down).astype("<f4")

    # what grows where: red: lawns, green: woods, blue: built up
    hills = np.maximum(np.clip((H - 38) / 8, 0, 1) * (Z < 5850), 0.75 * np.clip((5900 - Z) / 60, 0, 1)) # and the scrub at their feet
    wood, lawn, pond = np.maximum(mask(woods), hills), mask(parks), mask(water)
    built = mask([p for p, _ in kept])
    pic = np.dstack([blur(lawn, 1, 1), blur(wood, 2, 1), blur(built, 4, 2)])
    Image.fromarray((np.clip(pic, 0, 1) * 255).astype(np.uint8)).save(HOME + "/assets/islamabad_mask.png")

    # trees
    walls = Image.new("L", (NX * 2, NZ * 2))
    d = ImageDraw.Draw(walls)
    for p, _ in kept + ([(mosque, None)] if mosque else []):
        d.polygon([((a - X0) / CELL * 2, (b - Z0) / CELL * 2) for a, b in p], fill=255, outline=255)
    walls = np.array(walls) > 0
    trees = [[], []] # of the woods, of the town
    for x, z in rng.uniform((X0 + 15, Z0 + 15), (X0 + (NX - 1) * CELL - 15, Z0 + (NZ - 1) * CELL - 15), (190000, 2)):
        i, j = int(round((z - Z0) / CELL)), int(round((x - X0) / CELL))
        if z > 7180 and np.hypot(*(exit_ - (x, z)).T).min() < 26:
            continue
        if pond[i, j] > 0 or walls[int((z - Z0) / CELL * 2), int((x - X0) / CELL * 2)] or level[i, j] > 0:
            continue
        r = rng.random()
        if wood[i, j] > 0.5:
            if r > (0.55 if best[i, j] < 70 else 0.24) or gap(x, z) < 3.4:
                continue
            trees[0] += [x, z]
        elif inside((x, z), BOX, 60) and r < (0.30 if lawn[i, j] > 0.5 else 0.11) and gap(x, z) > 2.2:
            trees[1] += [x, z]

    # ---------------- Files ----------------
    solid.tofile(HOME + "/assets/islamabad_land.bin")
    parts = {
        "HILL": [c for q, y, h in zip(hill, hy, held) for c in (*q, y, h)],
        "ROADS": [c for h, b, p, y, s, pl in out_roads for c in [h, b, float(len(p))] + [v for q, a, t, f in zip(p, y, s, pl) for v in (*q, a, t, f)]],
        "TOWN": [c for r in town for c in r], "AROUND": [c for r in around for c in r],
        "WOODS": trees[0], "TREES": trees[1],
        "BARS": [c for x, z, a, h in bars for c in (x, float(at(H, x, z)), z, a, h)],
        "EXIT": [c for q, h in zip(exit_, exit_half) for c in (*q, exit_y, h)],
        "FAR_LAND": far_land.ravel().tolist(),
        "LANES": lanes,
        "SPANS": [v for a in range(0, NZ - 1, TILE) for b in range(0, NX - 1, TILE) for s in [solid[a:a + TILE + 1, b:b + TILE + 1]] for v in (s.min(), s.max())],
        "LIGHTS": lights,
    }
    of, all_ = {}, []
    for k, v in parts.items():
        of[k] = (sum(map(len, all_)), len(v))
        all_.append(np.asarray(v, "<f4"))
    np.concatenate(all_).tofile(HOME + "/assets/islamabad_map.bin")
    with open(HOME + "/scripts/islamabad_data.gd", "w") as f:
        f.write("extends RefCounted\n# Made by tools/make_islamabad.py: do not edit. Map data (c) OpenStreetMap contributors, ODbL 1.0; heights: NASA SRTM.\n\n")
        f.write("const AT := Vector2(%.1f, %.1f)\nconst SIZE := Vector2i(%d, %d)\nconst CELL := %.1f\n" % (X0, Z0, NX, NZ, CELL))
        f.write("const BOX := Rect2(%d, %d, %d, %d) # the town\nconst HALF := %.1f # of the mountain road\n" % (BOX[0], BOX[1], BOX[2] - BOX[0], BOX[3] - BOX[1], HILL))
        f.write("const FAR_AT := Vector2(%d, %d) # the mountains around\nconst FAR_SIZE := Vector2i(%d, %d)\nconst FAR_CELL := %.1f\n" % (fx[0], fz[0], len(fx), len(fz), FAR_CELL))
        f.write("const MOSQUE_Y := %.2f\nconst MOSQUE := [%s] # its terrace, from the side it is entered on\n" % (foot, ", ".join("Vector2(%.1f, %.1f)" % q for q in mosque)))
        f.write("const EXIT_AT := Vector3(%.3f, %.3f, %.3f) # the border in the tunnel to the motorway\nconst EXIT_MOUTH := %d # which point of EXIT is the tunnel's mouth\n" % (exit_[-1][0], exit_y, exit_[-1][1], exit_mouth))
        f.write("const PARTS := { # in assets/islamabad_map.bin: first number, how many\n%s}\n" % "".join("\t%s = [%d, %d],\n" % (k, *v) for k, v in of.items()))

    # ---------------- What came out ----------------
    seglen = np.hypot(*np.diff(hill, axis=0).T)
    grade = np.abs(np.diff(hy) / seglen)
    close = min((math.dist(hill[i], hill[j]) for i in range(0, len(hill), 3) for j in range(i + 22, len(hill), 3)), default=0)
    print("streets %.1f km in %d lines, %d ends closed | mountain road %.2f km, %.0f -> %.0f m, steepest %.0f %%, tightest bend %.1f m, legs %.0f m apart, rail open on %d of %d"
        % (sum(np.hypot(*np.diff(r[2], axis=0).T).sum() for r in out_roads) / 1e3, len(out_roads), len(bars), seglen.sum() / 1e3, hy[0], hy[-1], grade.max() * 100, radius(hill).min(), close, joins.sum(), len(hill)))
    print("houses %d (%d more stood on a road), around %d, trees %d + %d | land %.0f..%.0f m, map.bin %d KB" % (len(town), on_road, len(around), len(trees[0]) // 2, len(trees[1]) // 2, solid.min(), solid.max(), sum(map(len, all_)) * 4 // 1024))

if __name__ == "__main__":
    main()
