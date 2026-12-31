#!/usr/bin/env python3
# From Islamabad to Passu: the land, road, rivers, houses and woods of the eight places of scripts/pak.gd. Every road is a real one
# (its best 8 to 14 km), every hill a real one; a tunnel joins the end of a place to the beginning of the next. Sources, kept in
# tools/pak/<name>.npz:
#   roads, houses, rivers, woods: (c) OpenStreetMap contributors, ODbL 1.0, as in make_islamabad.py: the game must name them.
#   heights: NASA SRTM, public domain.
# Writes assets/pak_<name>.bin (gzip, 32-bit floats), assets/pak_<name>.png (what grows where), scripts/pak_data.gd.
#   python3 tools/make_pak.py            (all, 1 min; four at a time)
#   python3 tools/make_pak.py murree     (only draws a picture of it: /tmp/pak_murree.png)
#   python3 tools/make_pak.py fetch hasan town_taxila (gets the sources of a place in M1 or a city in TOWNS from the net again)
import gzip, json, math, os, re, sys, urllib.parse, urllib.request
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from make_islamabad import HALF, HOME, TILE, area, blur, clip, join, resample, smooth, radius, open_bends, no_steeper, tunnel_land, tunnel_line

SRC = HOME + "/tools/pak/"
CELL, STEP = 5.0, 3.0
SQUARE = 20.0        # m: land.gd leaves out whole squares of this size where a tunnel begins
FAR_CELL, FAR = 100.0, 5600.0 # the mountains around
TUBE = 9.0           # half width of the road in a tunnel
N, E, S = (0, -1), (1, 0), (0, 1)
# go: where the place lies in the game's world: the way from its beginning to its end. half: of the road. snow: m above the sea.
# wood: how much of the free land is wood, far: the same for the mountains around. noise: m of small rocks on steep ground.
# towns: lat, lon, m round it, houses for every 100 m of road, kind (0 flat roofs, 1 tin roofs, 2 stone). marks: what the boards name.
# On the motorway, all in m from where it leaves the first tunnel, side 1: left of it. toll: the plaza. exits: [city of TOWNS, m, side].
# rests: [m, side] of the service areas. wet: rivers are drawn, and the road crosses them on bridges.
PLACES = {
    "motorway": dict(title="MOTORWAY", go=S, half=14.5, bend=260, sigma=45, steep=0.04, side=450, snow=9000, wood=0.05, far=0.25, field=1.0, noise=0, steppe=0.35, rocky=0.0,
        towns=[(33.655, 72.822, 900, 5, 0), (33.675, 72.79, 800, 4, 0), (33.688, 72.76, 700, 4, 0)],
        marks=[(33.6545, 72.824, "TOLL PLAZA")], toll=2670, exits=[("taxila", 6600, -1)]),
    "hasan": dict(title="HASAN ABDAL", go=S, half=14.5, bend=260, sigma=45, steep=0.04, side=450, snow=9000, wood=0.05, far=0.25, field=1.0, noise=0, steppe=0.35, rocky=0.0, wet=True,
        towns=[(33.765, 72.685, 900, 4, 0), (33.838, 72.624, 800, 4, 0)], marks=[], rests=[(3600, -1), (3950, 1)], exits=[("hasan", 9700, 1)]),
    "attock": dict(title="ATTOCK", go=E, half=14.5, bend=260, sigma=45, steep=0.04, side=450, snow=9000, wood=0.05, far=0.25, field=1.0, noise=0, steppe=0.35, rocky=0.0, wet=True,
        towns=[(33.955, 72.455, 900, 4, 0)], marks=[], rests=[(6000, -1), (6300, 1)], exits=[("attock", 2700, 1)]),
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
M1 = {"hasan": ((33.7500, 72.6970), (33.8500, 72.6170)), "attock": ((33.9375, 72.4949), (34.0058, 72.4140))} # where these pieces of the motorway begin and end

# Cities beside the motorway: their real streets, cut out round `mid` (box: m east and south of it: west, north, east, south) and laid
# where the exit is. gate: where on the edge of the box the road from the motorway comes in, on one of its larger streets.
# sight: what each is known for: where it stands, half its size.
TOWNS = {
    "taxila": dict(title="TAXILA", mid=(33.7440, 72.8230), box=(-880, -560, 20, 330), gate=(-430, 330), sight=(-250, -330, 34)),
    "hasan": dict(title="HASAN ABDAL", mid=(33.8200, 72.6890), box=(-620, -430, 330, 470), gate=(-620, 20), sight=(-110, 78, 38)),
    "attock": dict(title="ATTOCK", mid=(33.7680, 72.3610), box=(-1000, -490, 60, 290), gate=(-1000, 85), sight=(-150, -330, 36)),
    "haripur": dict(title="HARIPUR", mid=(33.9965, 72.9345), box=(-640, -600, 330, 300), gate=(-640, 172), sight=(-200, -430, 36)), # make_long.py
}
STREETS = ["trunk", "primary", "secondary", "tertiary", "residential", "unclassified", "living_street"]

def ask(q): # OpenStreetMap
    r = urllib.request.Request("https://overpass-api.de/api/interpreter", urllib.parse.urlencode({"data": "[out:json][timeout:120];(%s;);out geom qt;" % q}).encode(), {"User-Agent": "osm-extract/1.0"})
    return json.load(urllib.request.urlopen(r, timeout=150))["elements"]

def outlines(els): # lines of [lat, lon]; the pieces of an outline that several ways share are put together
    out = []
    for e in els:
        some = [[(p["lat"], p["lon"]) for p in g["geometry"] if p] for g in ([e] if "geometry" in e else [m for m in e.get("members", []) if m.get("role") != "inner" and m.get("geometry")])]
        while some:
            p = some.pop()
            while p[0] != p[-1]:
                on = [q for q in some if p[-1] in (q[0], q[-1])]
                if not on:
                    break
                some.remove(on[0])
                p = p + (on[0] if on[0][0] == p[-1] else on[0][::-1])[1:]
            out.append(p)
    return out

def fetch_town(name):
    c = TOWNS[name]
    box = "(%.4f,%.4f,%.4f,%.4f)" % (c["mid"][0] - 0.011, c["mid"][1] - 0.014, c["mid"][0] + 0.011, c["mid"][1] + 0.014)
    els = [e for e in ask("way[highway]" + box) if e["tags"]["highway"].replace("_link", "") in STREETS]
    np.savez_compressed(SRC + "town_" + name + ".npz", lines=np.array([v for e in els for v in [(p["lat"], p["lon"]) for p in e["geometry"]] + [(np.nan, np.nan)]]),
        kinds=np.array([STREETS.index(e["tags"]["highway"].replace("_link", "")) for e in els], np.int8))
    print(name, len(els), "streets")

def fetch(name):
    a, b = M1[name]
    lo, hi = np.minimum(a, b) - 0.02, np.maximum(a, b) + 0.02
    box = "(%.4f,%.4f,%.4f,%.4f)" % (*lo, *hi)
    kinds = {"road": '[highway=motorway][ref~"M-?1$"]', "house": "[building]", "water": "[natural=water]", "river": '[waterway~"^(river|canal)$"]', "wood": '[natural=wood]', "forest": "[landuse=forest]"}
    els = ask(";".join("way%s%s" % (v, box) for v in kinds.values()) + ";relation[natural=water]" + box)
    of = lambda key, some: outlines([e for e in els if e.get("tags", {}).get(key) in some or some == ("*",) and key in e.get("tags", {})])
    ways = of("highway", ("motorway",))
    for p in sorted(ways, key=lambda w: min(math.dist(q, a) for q in w)): # every way is drawn the way one drives: only one carriageway leads away from Islamabad
        road = p[min(range(len(p)), key=lambda i: math.dist(p[i], a)):]
        while True:
            on = [w for w in ways if w[0] == road[-1]]
            if not on or math.dist(road[-1], b) < 0.002:
                break
            road = road + on[0][1:]
        road = road[:min(range(len(road)), key=lambda i: math.dist(road[i], b)) + 1]
        if math.dist(road[-1], b) < 0.003:
            break
    road = np.array(road)
    mid = (road.min(0) + road.max(0)) / 2
    flat = lambda some: np.array([v for p in some for v in p + [(np.nan, np.nan)]], float).reshape(-1, 2)
    near = lambda p: np.hypot(*((road - np.mean(p, 0)) * (1, 0.83)).T).min() < 0.008
    tiles = {}
    def dem(r, c): # rows south from 35 N, columns east from 72 E, in 1/3600 of a degree
        k = r // 3600
        if k not in tiles:
            raw = gzip.decompress(urllib.request.urlopen("https://elevation-tiles-prod.s3.amazonaws.com/skadi/N%d/N%dE072.hgt.gz" % (34 - k, 34 - k), timeout=150).read())
            tiles[k] = np.frombuffer(raw, ">i2").reshape(3601, 3601)
        return tiles[k][r - 3600 * k, c]
    def grid(m, step): # m degrees around the road
        r0, r1 = (int((35 - v) * 3600) // step * step for v in (road[:, 0].max() + m, road[:, 0].min() - m))
        c0, c1 = (int((v - 72) * 3600) // step * step for v in (road[:, 1].min() - m * 1.2, road[:, 1].max() + m * 1.2))
        return np.array([dem(r, np.arange(c0, c1, step)) for r in range(r0, r1, step)], np.int16), np.array((35 - r0 / 3600, 72 + c0 / 3600, step / 3600))
    d, da = grid(0.019, 1)
    f, fa = grid(0.075, 4)
    np.savez_compressed(SRC + name + ".npz", mid=mid, road=road, dem=d, dem_at=da, far=f, far_at=fa, house=flat([p for p in of("building", ("*",)) if near(p)]),
        water=flat(of("natural", ("water",))), river=flat(of("waterway", ("river", "canal"))), wood=flat(of("natural", ("wood",)) + of("landuse", ("forest",))))
    print(name, "%.1f km," % (np.hypot(*(np.diff(road, axis=0) * (110950, 111320 * math.cos(math.radians(mid[0])))).T).sum() / 1e3), len(road), "points, heights", d.shape, f.shape, d.min(), d.max())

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

# ---------------- What leads off the motorway ----------------
# A spur is a road beside the main one: its middle, half its width, and per point bits: a rail on its left (1), on its right (2), a
# bridge (4), one way (8), no lines (16). Its heights come later. Lines start at the motorway, the crossroad's at its far end.
RAMP, DECK, SPAN = 4.25, 7.2, 28.0 # half width of a ramp; m from the motorway up to the crossroad, half its bridge
ON, FULL, OFF, MEET = 420.0, 350.0, 270.0, 95.0 # m before the crossroad: a ramp begins, is a whole lane, leaves the motorway; and how far out it ends
NOSE = 4.0                         # m between two roads that leave room for a rail each

def ease(t):
    t = np.clip(t, 0, 1)
    return t * t * (3 - 2 * t)

def beside(road, i, u): # u m to the left of the road's point i
    t = unit(road[i + 1] - road[i - 1])
    return road[i] + u * np.array((t[1], -t[0]))

def ramp(road, half, gaps, noses, c, v, e): # on side v (1 left) of the motorway, before (e -1) or behind (e 1) the crossroad at point c
    out = dict(p=[], half=[], bits=[], at=[], up=[])
    rail = (1, 2) if v == -e else (2, 1) # the outer, the inner one
    open_ = True
    for k in range(int(ON / STEP), 0, -1):
        a, i = k * STEP, c + e * k
        h = 0.06 + (RAMP - 0.06) * min(1.0, (ON - a) / (ON - FULL))
        u = half[i] + h + (MEET - half[i] - h) * ease((OFF - a) / (OFF - 12.0))
        if open_ and u - h - half[i] >= NOSE:
            open_ = False
            noses.append((i, v * (half[i] + 2.4), e))
        if open_:
            gaps[i, int(v < 0)] = u + h + 1.4
        out["p"].append(beside(road, i, v * u))
        out["half"].append(h)
        out["bits"].append((rail[0] if a > 11 else 0) | (rail[1] if a > 11 and not open_ else 0) | (16 if a > OFF or a < 7 else 8))
        out["at"].append(i)
        out["up"].append(float(ease((OFF - a) / (OFF - 20.0))))
    return {k: np.array(v_) for k, v_ in out.items()}

def crossroad(road, c, side, far): # over the motorway, from the ramps on its other side to the city `far` m away
    w = np.arange(-(MEET + 9.0), far + STEP - 0.1, STEP) # right up to the street
    p = np.array([beside(road, c, side * v) for v in w])
    a = np.abs(w)
    bits = np.where((np.abs(a - MEET) > 9.0) & (w < 170.0), 3, 0) | np.where(a < SPAN, 4, 0)
    return dict(p=p, half=np.full(len(w), 5.0), bits=bits, w=w)

LOT, DEEP_, STRIP = 135.0, 38.0, 10.0 # of a service area: half its length, its depth, m of green between it and the motorway
def rest(road, half, gaps, noses, c, v):
    out = dict(p=[], half=[], bits=[], at=[], up=[])
    way = -v # one drives past on the right
    open_ = [True, True]
    ks = range(-int((LOT + 210) / STEP), int((LOT + 210) / STEP) + 1)
    for k in ks:
        i, a = c + way * k, abs(k) * STEP
        inn = half[i] + STRIP * float(ease((LOT + 140 - a) / 80.0))
        lane = 2 * RAMP * min(1.0, (LOT + 211 - a) / 70.0) + 0.1
        o = inn + lane + (DEEP_ - 2 * RAMP) * float(ease((LOT + 50 - a) / 60.0))
        joined = inn - half[i] < NOSE
        if joined:
            gaps[i, int(v < 0)] = o + 1.4
        out["p"].append(beside(road, i, v * (inn + o) / 2))
        out["half"].append((o - inn) / 2)
        out["bits"].append(2 | (0 if joined else 1) | (16 if a > LOT + 140 else 8)) # one drives past the outer rail on one's right
        out["at"].append(i)
        out["up"].append(0.0)
    joined = [(b & 1) == 0 for b in out["bits"]]
    for k in range(1, len(joined)):
        if joined[k] != joined[k - 1]:
            i = out["at"][k]
            noses.append((i, v * (half[i] + 2.4), way * (1 if joined[k] else -1)))
    return {k: np.array(v_) for k, v_ in out.items()}

PX = 0.5 # m: the plan of a city, on which its houses find their places
class City:
    # Streets as in make_islamabad.py, in m round `mid`; to(): from there into the place, so that the gate lies at `at` and one comes in heading `way`.
    def __init__(self, name, rng):
        self.name, self.c = name, TOWNS[name]
        c = self.c
        src = np.load(SRC + "town_" + name + ".npz")
        kx, ky = 111320.0 * math.cos(math.radians(c["mid"][0])), 110950.0
        ll = src["lines"]
        cut = np.flatnonzero(np.isnan(ll[:, 0]))
        ways = [([(round((b - c["mid"][1]) * kx, 2), round((c["mid"][0] - a) * ky, 2)) for a, b in ll[f:t]], STREETS[k]) for f, t, k in zip(np.r_[0, cut + 1], cut, src["kinds"])]
        parts = [(q, kind, ends) for p, kind in join(ways, []) for q, ends in clip(p, c["box"]) if len(q) > 1]
        # the gate: a large street's end on the edge of the box; whatever cannot be reached from it goes
        big = ("trunk", "primary", "secondary", "tertiary")
        g, k = min(((i, k) for i, (q, kind, ends) in enumerate(parts) if kind in big for k in (0, -1) if ends[k]), key=lambda t: math.dist(parts[t[0]][0][t[1]], c["gate"]))
        # the other half of a dual road comes in beside it: the gate is in the middle of the two
        twin = [(i, e) for i, (q, kind, ends) in enumerate(parts) if kind in big for e in (0, -1) if ends[e] and i != g and math.dist(q[e], parts[g][0][k]) < 16.0]
        at = defaultdict(list)
        for i, (q, _, _) in enumerate(parts):
            for v in q:
                at[v].append(i)
        seen, todo = {g}, [g]
        while todo:
            for v in parts[todo.pop()][0]:
                for j in at[v]:
                    if j not in seen:
                        seen.add(j)
                        todo.append(j)
        nodes = {v: len(set(at[v]) & seen) for v in at}
        self.lines, self.bars, mouths = [], [], []
        for i in sorted(seen):
            q, kind, ends = parts[i]
            p = resample(q, 1.0)
            if p is None or (len(p) < 14 and nodes[q[0]] < 2 and nodes[q[-1]] < 2):
                continue
            p = smooth(p, 6.0 if kind in big else 3.4)
            for e, inner in ((0, 1), (-1, -2)): # under the street it joins
                if nodes[q[e]] > 1 and not ends[e]:
                    d = unit(p[e] - p[inner])
                    p = np.r_[[p[0] + d * 1.8], p] if e == 0 else np.r_[p, [p[-1] + d * 1.8]]
                if (i, e) in twin or twin and (i, e) == (g, k): # up to the road from the motorway
                    mouths.append(p[e])
                    p = np.r_[[p[0] + unit(p[0] - p[4]) * 4.0], p] if e == 0 else np.r_[p, [p[-1] + unit(p[-1] - p[-5]) * 4.0]]
                elif ends[e] and len(p) > 8 and (i, e) != (g, k):
                    d = unit(p[e] - p[4 if e == 0 else -5])
                    self.bars.append((p[e] - d * 6.0, d, HALF[kind]))
            if i == g:
                self.gate = p[k].copy()
                self.way = unit(p[12 if k == 0 else -13] - p[k])
            p = resample(p, 5.0)
            if p is not None:
                self.lines.append((p, HALF[kind], kind in big))
        if twin:
            self.gate = np.mean(mouths, 0)
        x0, z0, x1, z1 = c["box"]
        self.im = Image.new("L", (int((x1 - x0 + 40) / PX), int((z1 - z0 + 40) / PX)))
        d = ImageDraw.Draw(self.im)
        P = self.P
        for p, h, b in self.lines:
            w = h + (2.4 if b else 1.0) # and a footpath
            d.line([P(q) for q in p], fill=255, width=int(2 * w / PX), joint="curve")
            for q in (p[0], p[-1]):
                u, v = P(q)
                d.ellipse((u - w / PX, v - w / PX, u + w / PX, v + w / PX), fill=255)
        sx, sz, r = c["sight"] # the free square closest to where it stands
        used = np.pad((np.array(self.im) > 0).astype(np.int32).cumsum(0).cumsum(1), ((1, 0), (1, 0)))
        n = int(2 * r / PX)
        best = None
        for dx in range(-300, 301, 6):
            for dz in range(-300, 301, 6):
                u, v = (int(t) for t in P((sx + dx - r, sz + dz - r)))
                if u < 45 or v < 45 or u + n >= used.shape[1] - 45 or v + n >= used.shape[0] - 45 or (best and math.hypot(dx, dz) >= best[0]):
                    continue
                if used[v + n, u + n] - used[v, u + n] - used[v + n, u] + used[v, u] == 0:
                    best = (math.hypot(dx, dz), sx + dx, sz + dz)
        assert best, name + ": no room for its sight"
        self.sight = np.array(best[1:])
        near = min((q for p, h, b in self.lines for q in p), key=lambda q: math.dist(q, self.sight))
        d2 = near - self.sight
        self.face = np.array((np.sign(d2[0]), 0.0) if abs(d2[0]) > abs(d2[1]) else (0.0, np.sign(d2[1]))) # it looks at the nearest street
        (u, v), (u1, v1) = P(self.sight - r), P(self.sight + r)
        d.rectangle((u, v, u1, v1), fill=255)
        self.streets = np.array(self.im) > 0
        self.houses = []
        for p, h, b in sorted(self.lines, key=lambda t: -t[1]):
            q = resample(p, 1.0)
            for side in (1, -1):
                s = 3.0
                while s < len(q) - 6 and len(self.houses) < 1400:
                    f = rng.uniform(9, 17) if b else rng.uniform(8, 13)
                    if self._put(q, s, f, side, h + (2.6 if b else 1.2), rng.uniform(8, 13), b, rng) or self._put(q, s, 7.5, side, h + (3.2 if b else 1.8), 6.5, b, rng):
                        s += f + (0.4 if rng.random() < 0.8 else rng.uniform(2, 7))
                    else:
                        s += 4.0

    def P(self, q): # on the plan
        return (q[0] - self.c["box"][0] + 20) / PX, (q[1] - self.c["box"][1] + 20) / PX

    def _put(self, q, s, f, side, off, deep, big, rng):
        i = min(int(s + f / 2), len(q) - 2)
        t = unit(q[min(i + 3, len(q) - 1)] - q[max(i - 3, 0)])
        l = side * np.array((t[1], -t[0]))
        a = q[i] + l * off
        ring = [a - t * f / 2, a + t * f / 2, a + t * f / 2 + l * deep, a - t * f / 2 + l * deep]
        x0, z0, x1, z1 = self.c["box"]
        if any(not (x0 + 2 < v[0] < x1 - 2 and z0 + 2 < v[1] < z1 - 2) for v in ring):
            return False
        px = np.array([self.P(v) for v in ring])
        lo, hi = np.floor(px.min(0)).astype(int) - 1, np.ceil(px.max(0)).astype(int) + 2
        m = Image.new("L", tuple(int(v) for v in hi - lo))
        ImageDraw.Draw(m).polygon([tuple(v - lo) for v in px], fill=255, outline=255)
        here = self.im.crop((*map(int, lo), *map(int, hi)))
        if (np.array(here)[np.array(m) > 0] > 0).any():
            return False
        self.im.paste(255, tuple(map(int, lo)), m)
        shop = big or rng.random() < 0.12
        self.houses.append((np.array(ring), shop, int(rng.choice((2, 3, 3, 4)) if big else rng.choice((1, 2, 2, 3)))))
        return True

    def lay(self, at, way): # into the place
        a = math.atan2(way[1], way[0]) - math.atan2(self.way[1], self.way[0])
        self.turn, self.at = np.array(((math.cos(a), -math.sin(a)), (math.sin(a), math.cos(a)))), np.asarray(at, float)

    def to(self, p):
        return (np.asarray(p) - self.gate) @ self.turn.T + self.at

    def back(self, x, z):
        return (np.stack((x, z), -1) - self.at) @ self.turn + self.gate

    def corners(self):
        x0, z0, x1, z1 = self.c["box"]
        return self.to(np.array(((x0, z0), (x1, z0), (x1, z1), (x0, z1)), float))

def gap_to(lines, x, z): # m from points to the nearest edge of roads [points, half width]
    best = np.full(len(x), 1e9)
    q = np.stack((x, z), -1)
    for p, h in lines:
        lo, hi = p.min(0) - 14, p.max(0) + 14
        i = np.flatnonzero(((q > lo) & (q < hi)).all(1))
        if not len(i):
            continue
        a, d = p[:-1], np.diff(p, axis=0)
        r = q[i][:, None] - a[None]
        u = np.clip((r * d).sum(-1) / np.maximum((d * d).sum(-1), 1e-9), 0, 1)
        best[i] = np.minimum(best[i], np.hypot(*np.moveaxis(r - d * u[..., None], -1, 0)).min(1) - h)
    return best

def build(job): # (name, how far the tunnels at both ends turn), or a piece of make_long.py's road, which knows its line, width and heights
    own = not isinstance(job, tuple)
    name, turn_in, turn_out = (job.c.get("like", job.name), 0, 0) if own else job
    pl = job if own else Place(name)
    c = pl.c
    rng = np.random.default_rng(pl.seed) if own else np.random.default_rng([nm for nm in ORDER if nm not in M1].index(name) + 3 if name not in M1 else 20 + ORDER.index(name)) # the mountains stay as they were before the motorway grew
    if not own:
        pl.line(turn_in, turn_out)
    road, (m0, m1) = pl.road, pl.mouths
    n = len(road)
    motor = c["half"] > 9
    half = pl.half.copy() if own else np.full(n, c["half"])
    s = np.arange(n) * STEP
    for m, way in ((m0, 1), (m1, -1)): # as wide as the tunnel at its mouth
        if own or m == m1 and pl.last:
            continue
        t = np.clip(((s - s[m]) * way - 15) / (260 if motor else 100), 0, 1)
        half = half * (t * t * (3 - 2 * t)) + TUBE * (1 - t * t * (3 - 2 * t))
    # ---------------- Toll plaza, exits, cities, service areas ----------------
    point = lambda m: m0 + round(m / STEP)
    if "toll" in c:
        half = half + 12.5 * ease((130.0 - np.abs(s - s[point(c["toll"])])) / 90.0)
    gaps, noses, spurs, cities = np.zeros((n, 2)), [], [], []
    for nm, m, side in c.get("exits", []):
        i, city = point(m), City(nm, rng)
        far = 240.0
        out = unit(beside(road, i, side) - road[i])
        while True: # as close as its corners allow
            city.lay(road[i] + out * far, out)
            if ((city.corners() - road[i]) @ out).min() > 75:
                break
            far += 15
        cross = crossroad(road, i, side, far)
        cities.append((city, i, side, cross))
        spurs.append(cross)
        spurs += [dict(ramp(road, half, gaps, noses, i, v, e), cross=cross, v=v * side) for v in (1, -1) for e in (1, -1)]
    for m, side in c.get("rests", []):
        spurs.append(rest(road, half, gaps, noses, point(m), side))
    # ---------------- Land ----------------
    lo, hi = road[m0:m1].min(0) - c["side"], road[m0:m1].max(0) + c["side"]
    for city, *_ in cities:
        lo, hi = np.minimum(lo, city.corners().min(0) - 90), np.maximum(hi, city.corners().max(0) + 90)
    at = road[m0] - np.ceil((road[m0] - lo) / 200) * 200
    if own: # all pieces on one grid
        at = pl.grid + np.floor((lo - pl.grid) / 200) * 200
    size = (np.ceil((hi - at) / 200) * TILE + 1).astype(int) # points: x, z
    X, Z = np.meshgrid(at[0] + np.arange(size[0]) * CELL, at[1] + np.arange(size[1]) * CELL)
    real = pl.height(X, Z)
    H = gauss(real, 9.0 if motor else 3.2)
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

    for city, *_ in cities: # streets go up and down gently; what it is known for stands on level ground
        q = city.back(X, Z)
        x0, z0, x1, z1 = city.c["box"]
        out = np.hypot(np.maximum(np.maximum(x0 - q[..., 0], q[..., 0] - x1), 0), np.maximum(np.maximum(z0 - q[..., 1], q[..., 1] - z1), 0))
        w = 1 - ease(out / 80.0)
        H = H * (1 - w) + gauss(H, 24) * w
        d = np.abs(q - city.sight).max(-1) - city.c["sight"][2]
        w = 1 - ease((d - 1.0) / 22.0)
        city.level = float(at_(H, *city.to(city.sight)))
        H = H * (1 - w) + city.level * w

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
    if name in ("abbott", "murree", "nathia") or motor and not c.get("wet"):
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
    near, over = np.zeros(n, bool), np.zeros(n, bool) # near water; on a bridge
    if wet.any(): # never below a flood
        w = at_(np.where(k > 1e-4, level, -1e3), road[:, 0], road[:, 1])
        near = at_(grown(wet, 16 if motor else 5).astype(float), road[:, 0], road[:, 1]) > 0
        hy = np.where(near, np.maximum(hy, w + (8.0 if motor else 4.0)), hy)
        if motor:
            over = at_(grown(wet, 3).astype(float), road[:, 0], road[:, 1]) > 0
            over[:m0 + 30] = over[m1 - 30:] = False
    hy[:m0], hy[m1:] = hy[m0], hy[m1]
    kern = np.hanning(121 if motor else 43)
    kern /= kern.sum()
    for _ in range(3):
        y = no_steeper(hy, STEP, c["steep"])
        y[:m0 + 8], y[m1 - 8:] = y[m0 + 8], y[m1 - 8]
        hy = np.convolve(np.pad(y, len(kern) // 2, mode="edge"), kern, "valid")
    hy[:m0 + 1], hy[m1:] = hy[m0], hy[m1]
    if own:
        hy, over = pl.hy, pl.over
    for city, i, side, cross in cities: # over the motorway, down to the ground, and level into the city
        a = np.abs(cross["w"])
        y = hy[i] + DECK - 0.05 * np.maximum(a - SPAN, 0)
        gate = float(at_(H, *city.at))
        t = np.clip((cross["w"] - MEET - 9) / (cross["w"][-1] - MEET - 9), 0, 1)
        y = np.where(t > 0, (hy[i] + DECK - 0.05 * (MEET + 9 - SPAN)) * (1 - t) + gate * t, y)
        kern = np.hanning(13) / np.hanning(13).sum()
        cross["y"] = np.convolve(np.pad(y, 6, mode="reflect", reflect_type="odd"), kern, "valid")
    for sp in spurs:
        if "up" in sp:
            top = sp["cross"]["y"][np.argmin(np.abs(sp["cross"]["w"] - sp["v"] * MEET))] if "cross" in sp else 0.0
            sp["y"] = hy[sp["at"]] * (1 - sp["up"]) + top * sp["up"]

    # ---------------- Cut and fill ----------------
    # away: m to the middle of the main road; edge: to the nearest edge of any; bank: of those that lie on the ground, so not of bridges
    away, edge, bank_, num, den = np.full(H.shape, 1e9), np.full(H.shape, 1e9), np.full(H.shape, 1e9), np.zeros(H.shape), np.zeros(H.shape)
    lid = np.full(H.shape, 1e9) # where a ramp climbs away beside the motorway, its bank must not lie on the lower one
    r = 34
    here, top = np.full(H.shape, 1e9), np.full(H.shape, 1e9) # the point of the road next to each corner: how far it is, how high
    all_ = [(road[i], half[i], hy[i], bool(over[i]), True) for i in range(m0, m1 + 1)] + [(p, h, y, bool(b & 4), False) for sp in spurs for p, h, y, b in zip(sp["p"], sp["half"], sp["y"], sp["bits"])]
    if own: # the road goes on beyond its ends
        all_ += pl.beyond
    for (x, z), h, y, high, main in all_:
        a, b = int(round((z - at[1]) / CELL)), int(round((x - at[0]) / CELL))
        w = (slice(max(a - r, 0), a + r + 1), slice(max(b - r, 0), b + r + 1))
        d2 = (X[w] - x) ** 2 + (Z[w] - z) ** 2
        d = np.sqrt(d2)
        if main:
            away[w] = np.minimum(away[w], d)
            top[w] = np.where(d - h < 4.0, np.where(d < here[w], y, top[w]), top[w])
            here[w] = np.minimum(here[w], d)
        edge[w] = np.minimum(edge[w], d - h)
        if high:
            if own and main: # no hill under a bridge, whatever the heights from space say
                H[w] = np.minimum(H[w], y - 4.0 + 0.6 * np.maximum(d - h - 5.0, 0))
            continue
        bank_[w] = np.minimum(bank_[w], d - h)
        if spurs:
            lid[w] = np.where(d - h < 7.1, np.minimum(lid[w], y), lid[w])
        g = 1.0 / (d2 + 4.0) ** 3 # between two legs of a hairpin the ground goes evenly from one to the other
        num[w] += g * y
        den[w] += g
    lie = np.where(den > 0, num / np.maximum(den, 1e-30), H)
    if wet.any():
        wet &= bank_ > 9.0
        bank = grown(wet, 6) & ~wet
        shore = gauss(wet.astype(float), 1.6) # 1 in the water: the bank slopes under it evenly, not from square to square
        lie_ = level + np.clip((0.5 - shore) * 6.0, -2.6, 1.0)
        H = np.where(wet, np.minimum(H, lie_), np.where(bank, np.where(shore > 0.02, np.maximum(lie_, H - 6.0), np.maximum(H, level + 0.6)), H))
    t = np.clip((bank_ - 4.5) / np.clip(1.35 * np.abs(lie - H), 14, 75), 0, 1)
    H = np.where(den > 0, lie * (1 - t * t * (3 - 2 * t)) + H * t * t * (3 - 2 * t), H)
    H = np.minimum(H, lid)
    ends = [(m0, -1, range(m0, -1, -1))] * (m0 > 0) + ([] if own or pl.last else [(m1, 1, range(m1, n))])
    for m, _, tube in ends:
        way = -pl.inn if m == m0 else pl.out
        H = tunnel_land(H, X, Z, road[list(tube)], hy[m], way)
    # the cities' streets lie on the ground, both edges of them, so that they fit together where they cross
    town_edge = np.full(H.shape, 1e9)
    roads, bars, homes, sights = [], [], [], []
    for city, i, side, cross in cities:
        lines = [(city.to(p), h, big) for p, h, big in city.lines]
        for k, (p, h, big) in enumerate(lines):
            others = [(q, w) for j, (q, w, _) in enumerate(lines) if j != k] + [(cross["p"], 5.0)]
            t = np.gradient(p, axis=0)
            l = np.c_[t[:, 1], -t[:, 0]] / np.hypot(*t.T)[:, None] * h
            a, b = at_(H, *(p + l).T), at_(H, *(p - l).T)
            roads.append((h, big, p, (a + b) / 2, (a - b) / 2 / h, gap_to(others, *p.T) < h + 0.6))
        q = city.back(X, Z)
        x0, z0, x1, z1 = city.c["box"]
        some = np.flatnonzero(((q > (x0 - 30, z0 - 30)) & (q < (x1 + 30, z1 + 30))).all(-1).ravel())
        for part in np.array_split(some, len(some) // 4000 + 1):
            town_edge.ravel()[part] = np.minimum(town_edge.ravel()[part], gap_to([(p, h) for p, h, _ in lines], X.ravel()[part], Z.ravel()[part]))
        bars += [(*city.to(p), float(at_(H, *city.to(p))), math.atan2(*(d @ city.turn.T)), h) for p, d, h in city.bars]
        for ring, shop, floors in city.houses:
            ring = city.to(ring)
            if area([tuple(v) for v in ring]) < 0:
                ring = ring[::-1]
            homes.append((float(shop), float(floors), float(at_(H, *ring.T).min()) - 0.6, ring))
        face = city.face @ city.turn.T
        sights.append((city, i, side, (*city.to(city.sight), city.level, math.atan2(*face)), float(at_(H, *city.at))))
    bed = 0.35 * np.clip((7.0 - np.minimum(edge, town_edge)) / 5.0, 0, 1)
    q8 = lambda a: np.round(a * 64) / 64 # finer than anybody sees, and packs into a third
    H = H - bed
    if own: # at the end of a bridge the ground went on level where the road came down onto it, and lay on the asphalt
        H = np.minimum(H, top - 0.3)
    H = q8(H)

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
        field = (steep < (0.12 if motor or name == "abbott" else 0.22)) & ~wood & ~wet
        if name in ("naran", "hunza", "passu"): # terraces near the road and the river
            field &= (big > np.quantile(big, 1 - c["field"])) & (np.abs(lie - H) < 40) & (away < 400)
    # ---------------- Houses ----------------
    taken = grown(wet, 2) | (edge < 7.5)
    taken_wet = grown(wet, 1)
    full = np.zeros(H.shape, bool) # built up, down to the last corner
    for city, *_ in cities:
        q = city.back(X, Z)
        u, v = ((q[..., 0] - city.c["box"][0] + 20) / PX).astype(int), ((q[..., 1] - city.c["box"][1] + 20) / PX).astype(int)
        inside = (u >= 0) & (v >= 0) & (u < city.im.size[0]) & (v < city.im.size[1])
        taken |= inside
        plan = np.array(city.im) > 0
        full |= inside & plan[np.where(inside, v, 0), np.where(inside, u, 0)]
        wood &= ~inside
        field &= ~grown(inside & (town_edge < 60), 2)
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
    bazaar = bazaars(c, name, town_of, road, half, hy, m0, m1, H, at_, at, taken_wet, taken, built) if not motor else []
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
                if motor:
                    off = side * rng.uniform(70, 380)
                l = np.array((tan[i, 1], -tan[i, 0]))
                p = road[i] + l * off
                k = t[4]
                shop = k == 0 and row == 0 and name == "abbott"
                hx, hz = rng.uniform(4.2, 7.5), rng.uniform(3.8, 5.5)
                floors = rng.choice((2, 3, 3, 4)) if shop else rng.choice((2, 2, 3)) if name in ("murree", "naran") and row < 2 else rng.choice((1, 2, 2)) if k < 2 else 1
                put(*p, *tan[i], hx, hz, 3 if shop else k, floors)
    # ---------------- Trees and rocks ----------------
    blocked = grown(built, 2) | (edge < 5.0) | grown(wet, 1) | grown(full, 1)
    built |= full & (town_edge > 0)
    for m, _, _ in ends: # what stands in front of a tunnel
        a, b = int(round((road[m, 1] - at[1]) / CELL)), int(round((road[m, 0] - at[0]) / CELL))
        blocked[a - 6:a + 7, b - 6:b + 7] = True
    x = rng.uniform((at[0] + 15, at[1] + 15), (at[0] + size[0] * CELL - 20, at[1] + size[1] * CELL - 20), (int(size[0] * size[1] * 0.42), 2))
    i, j = np.round((x[:, 1] - at[1]) / CELL).astype(int), np.round((x[:, 0] - at[0]) / CELL).astype(int)
    p = rng.random(len(x))
    edge = away[i, j]
    in_town = town_edge[i, j] < 40
    dense = np.where(edge < 45, 0.60, np.where(edge < 110, 0.40, np.where(edge < 170, 0.22, 0.12)))
    free = ~blocked[i, j]
    trees = x[free & wood[i, j] & (p < dense)]
    trees = trees[np.array([np.hypot(*(road[::15] - t).T).min() < 620 for t in trees], bool)] if len(trees) else trees # further off nobody sees them
    deep = away[tuple(np.round((trees[:, ::-1] - at[::-1]) / CELL).astype(int).T)] > 165 if len(trees) else np.zeros(0, bool)
    town = gauss(built.astype(float), 6) > 0.0009
    if motor:
        lone = free & ~wood[i, j] & (p < np.where(in_town, 0.08, np.where(edge < 60, 0.05, 0.012)))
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
    return dict(spurs=spurs, roads=roads, bars=bars, town=homes, sights=sights, gaps=gaps, noses=[(*beside(road, i, u), hy[i], math.atan2(*(e * (road[i + 1] - road[i - 1])))) for i, u, e in noses],
        decks=np.flatnonzero(np.diff(np.r_[False, over, False].astype(int))).reshape(-1, 2), toll=point(c["toll"]) if "toll" in c else -1, rests=[(point(m), side) for m, side in c.get("rests", [])], name=pl.name, pl=pl, road=road, hy=hy, half=half, at=at, size=size, H=H, spans=spans, houses=houses, bazaar=bazaar, mapped=mapped, trees=trees, deep=deep, lone=x[lone], rocks=rocks, water=water,
        far=far, far_at=f0, far_size=fs, pic=pic, snow=c["snow"])

# Shops shoulder to shoulder along the road through the middle of each town: records as those of the houses, the front towards the road.
def bazaars(c, name, town_of, road, half, hy, m0, m1, H, at_, at, wet, taken, built):
    rng = np.random.default_rng(77) # its own, so that nothing else moves
    tan = np.gradient(road, axis=0)
    tan /= np.hypot(*tan.T)[:, None]
    cell = lambda x, z: (int(round((z - at[1]) / CELL)), int(round((x - at[0]) / CELL)))
    out = []
    for side in (-1, 1):
        i, last = m0 + 45, None
        while i < m1 - 45:
            town = next((t for mid, t in town_of if np.hypot(*(road[i] - mid)) < t[2] * (0.62 if name != "babusar" else 0.4)), None)
            f = rng.uniform(7.5, 12.5)
            j = i + int(round(f / 2 / STEP))
            i += 1
            if town is None or j >= m1 - 40 or (last is None and rng.random() < 0.3):
                continue
            t, hz = tan[j], rng.uniform(4.0, 5.2)
            l = np.array((t[1], -t[0])) * side
            mid = road[j] + l * (half[j] + 1.4 + 2.3 + hz)
            if last is not None and np.hypot(*(mid - last[0])) < (f + last[1]) / 2 * 1.01:
                continue
            u = -t * side # with the first side towards the road, see pak.gd
            v = np.array((-u[1], u[0]))
            if v @ l < 0:
                u, v = -u, -v
            k = [mid + a * u * f / 2 + b * v * hz for a, b in ((-1, -1), (1, -1), (1, 1), (-1, 1), (0, 0))]
            y = [float(at_(H, *q)) for q in k]
            ij = [cell(*q) for q in k]
            others = [road[n] for n in range(m0, m1, 2) if abs(n - j) > 12 and np.hypot(*(road[n] - mid)) < half[n] + 12] # a bend comes back
            if max(y) - hy[j] > 2.4 or hy[j] - min(y) > 7.0 or others or any(not (3 < a < H.shape[0] - 4 and 3 < b < H.shape[1] - 4) or wet[a, b] or built[a, b] for a, b in ij):
                last = None
                continue
            floors = int(rng.choice((2, 3, 3, 4) if town[4] == 0 else (1, 2, 2, 3) if town[4] == 1 else (1, 1, 2)))
            foot = max(max(y) + 0.2, hy[j] + 0.1)
            out.append([*mid, *u, f / 2, hz, min(y) - 0.6, foot, float(floors), float(town[4] + 3)])
            last = (mid, f)
            if rng.random() < 0.10: # an alley
                last = (mid, f + 8.0)
            i = j
    for x, z, *_ in out:
        a, b = cell(x, z)
        built[a, b] = True
        taken[a - 2:a + 3, b - 2:b + 3] = True
    return out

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
    for _, big, p, *_ in d["roads"]:
        g.line([P(*q) for q in p], fill=(60, 60, 60) if big else (90, 90, 90), width=2 if big else 1)
    for sp in d["spurs"]:
        for q, h in zip(sp["p"], sp["half"]):
            x, y = P(*q)
            g.ellipse((x - h / CELL, y - h / CELL, x + h / CELL, y + h / CELL), fill=(30, 30, 30))
    for *_, ring in d["town"]:
        g.polygon([P(*q) for q in ring], fill=(220, 90, 60))
    for _, _, _, t, _ in d["sights"]:
        x, y = P(t[0], t[1])
        g.rectangle((x - 5, y - 5, x + 5, y + 5), outline=(255, 255, 0))
    for h in d["houses"] + d["bazaar"]:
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
    if len(d["decks"]):
        print("          bridges:", ", ".join("%d m" % ((b - a) * STEP) for a, b in d["decks"]))
    for city, i, side, t, gate in d["sights"]:
        far = min(np.hypot(*(road - q).T).min() for p, *_ in city.lines for q in city.to(p[::4]))
        steepest = max(np.abs(np.diff(y) / np.hypot(*np.diff(p, axis=0).T)).max() for _, _, p, y, _, _ in d["roads"])
        print("          %s: %.1f km of streets in %d lines, %d closed, %d houses, %.0f m from the motorway, %.0f m above it, streets climb %.0f %%, its sight %.0f m from where it belongs"
            % (city.c["title"], sum(np.hypot(*np.diff(p, axis=0).T).sum() for p, *_ in city.lines) / 1e3, len(city.lines), len(city.bars), len(city.houses), far, gate - hy[i], steepest * 100, math.dist(city.sight, city.c["sight"][:2])))

def jobs(): # where two places run different ways the tunnel between them turns by 90 degrees; else it swings out and back, so that nobody sees through it
    ways = [S] + [PLACES[nm]["go"] for nm in ORDER] + [N]
    turn = [0 if a == b else 1 for a, b in zip(ways, ways[1:])] # all corners turn to the left
    return [(nm, math.radians(45 if turn[i] else 35), math.radians(-45 if turn[i + 1] else 35)) for i, nm in enumerate(ORDER)]

# ---------------- Everything into the game's world ----------------
def write(all_, to="pak"):
    first = re.search(r"const EXIT_AT := Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)", open(HOME + "/scripts/islamabad_data.gd").read())
    x, y, z = map(float, first.groups()) # the border in the tunnel out of Islamabad
    out = "extends RefCounted\n# Made by tools/make_pak.py: do not edit. Map data (c) OpenStreetMap contributors, ODbL 1.0; heights: NASA SRTM.\n\nconst PLACES := {\n"
    for d in all_:
        c = PLACES[d["name"]]
        go, up = np.array((x, z)) - d["road"][0], y - d["hy"][0]
        road, hy = d["road"] + go, d["hy"] + up
        x, y, z = road[-1][0], hy[-1], road[-1][1]
        if "go" in d:
            go, up = d["go"], d["up"]
            road, hy = d["road"] + go, d["hy"] + up
        at, far_at = d["at"] + go, d["far_at"] + go
        flat = lambda p: (np.asarray(p, float).reshape(-1, 2) + go).ravel()
        h, shops = (np.array(d[k], float).reshape(-1, 10) for k in ("houses", "bazaar"))
        for v in (h, shops):
            v[:, :2] += go
            v[:, 6:8] += up
        w = np.array(d["water"], float).reshape(-1, 6)
        w[:, 2:] += up
        parts = {
            "LAND": (d["H"] + up).ravel(),
            "HILL": np.c_[road, hy, d["half"]].ravel(), "HOUSES": h.ravel(), "BAZAAR": shops.ravel(), "WOODS": flat(d["trees"][~d["deep"]]), "DEEP": flat(d["trees"][d["deep"]]), "LONE": flat(d["lone"]), "ROCKS": flat(d["rocks"]),
            "BRANCH": np.concatenate([np.r_[len(sp["p"]), np.c_[sp["p"] + go, sp["y"] + up, sp["half"], sp["bits"]].ravel()] for sp in d["spurs"]] or [[]]), # roads beside the main one: points, each x, z, y, half, bits
            "GAPS": d["gaps"].ravel() if len(d["spurs"]) else np.zeros(0), # per point, left and right: m to the far rail where a ramp runs along
            "ROADS": np.concatenate([np.r_[h, big, len(p), np.c_[p + go, y + up, lean, plain].ravel()] for h, big, p, y, lean, plain in d["roads"]] or [[]]), # as in islamabad_map.bin
            "TOWN": np.concatenate([np.r_[shop, floors, y + up, len(ring), (ring + go).ravel()] for shop, floors, y, ring in d["town"]] or [[]]), "AROUND": np.zeros(0),
            "BARS": np.array([v for x_, z_, y_, a, h in d["bars"] for v in (x_ + go[0], y_ + up, z_ + go[1], a, h)]),
            "NOSES": np.array([v for x_, z_, y_, a in d["noses"] for v in (x_ + go[0], y_ + up, z_ + go[1], a)]),
            "WATER": w.ravel(), "FAR_LAND": (d["far"] + up).ravel(), "SPANS": np.array(d["spans"]) + up, **d.get("parts", {})}
        of, start = {}, 0
        for k, v in parts.items():
            of[k] = (start, len(v))
            start += len(v)
        raw = np.concatenate([np.asarray(v, "<f4") for v in parts.values()]).tobytes()
        with open(HOME + "/assets/%s_%s.bin" % (to, d["name"]), "wb") as f:
            f.write(gzip.compress(raw, 9, mtime=0))
        Image.fromarray(d["pic"], "RGBA").save(HOME + "/assets/%s_%s.png" % (to, d["name"]))
        m0, m1 = d["pl"].mouths
        marks = []
        for lat, lon, nm in c["marks"]:
            q = d["pl"].flat([lat], [lon])[0]
            marks.append((m0 + int(np.argmin(np.hypot(*(d["road"][m0:m1] - q).T))), nm))
        marks = ['[%d, "%s"]' % t for t in sorted(marks + [(i, city.c["title"]) for city, i, *_ in d["sights"]])]
        more = d.get("more", "")
        if d["half"].max() > 9:
            more += "\t\tdecks = [%s], toll = %d, rests = [%s],\n\t\texits = [%s],\n" % (", ".join("[%d, %d]" % tuple(t) for t in d["decks"]), d["toll"],
                ", ".join("[%d, %d]" % t for t in d["rests"]),
                ", ".join('{name = "%s", at = %d, side = %d, gate = Vector3(%.1f, %.2f, %.1f), sight = Vector3(%.1f, %.2f, %.1f), face = %.3f, size = %.1f}' % (city.c["title"], i, side,
                    city.at[0] + go[0], gate + up, city.at[1] + go[1], t[0] + go[0], t[2] + up, t[1] + go[1], t[3], city.c["sight"][2]) for city, i, side, t, gate in d["sights"]))
        real = int(round(float(d["hy"][m0])))
        out += '\t%s = {title = "%s", AT = Vector2(%.2f, %.2f), SIZE = Vector2i(%d, %d), CELL = %.1f, FAR_AT = Vector2(%.2f, %.2f), FAR_SIZE = Vector2i(%d, %d), FAR_CELL = %.1f,\n' % (
            d["name"], c["title"], *at, *d["size"], CELL, *far_at, *d["far_size"], FAR_CELL)
        out += '\t\tmouths = [%d, %d], points = %d, sea = %.1f, snow = %.1f, look = Vector4(%.2f, %.2f, %.2f, %.2f), marks = [%s],\n' % (
            m0, m1 if not d["pl"].last else -1, len(d["road"]), d["hy"][m0] - hy[m0], c["snow"] - (d["hy"][m0] - hy[m0]), c["rocky"], c["steppe"], c["far"], c["field"], ", ".join(marks))
        out += more + "\t\tPARTS = {%s}},\n" % ", ".join("%s = [%d, %d]" % (k, *v) for k, v in of.items())
    out += "}\n\n# x, z of every 12th point of the roads, for the map of the world\nconst ROADS := {\n"
    x, y, z = map(float, first.groups())
    for d in all_:
        road = d["road"] + (d["world"] if "world" in d else np.array((x, z)) - d["road"][0])
        x, z = road[-1]
        out += "\t%s = [%s],\n" % (d["name"], ", ".join("%d" % v for v in np.r_[road[::12], road[-1:]].ravel()))
    out += "}\n# ...and the larger streets of the cities beside the motorway, with the roads to them\nconst STREETS := [\n"
    x, y, z = map(float, first.groups())
    for d in all_:
        go = d["world"] if "world" in d else np.array((x, z)) - d["road"][0]
        x, z = d["road"][-1] + go
        for p in [sp["p"][::8] for sp in d["spurs"] if "w" in sp] + [np.r_[p[::4], p[-1:]] for _, big, p, *_ in d["roads"] if big]:
            out += "\t[%s],\n" % ", ".join("%d" % v for v in (p + go).ravel())
    open(HOME + "/scripts/%s_data.gd" % to, "w").write(out + "]\n")

if __name__ == "__main__":
    want = sys.argv[1:]
    if want and want[0] == "fetch":
        for nm in want[1:]:
            fetch_town(nm[5:]) if nm.startswith("town_") else fetch(nm)
        sys.exit()
    with ProcessPoolExecutor(3) as pool: # each needs about 400 MB, the motorway 700
        all_ = []
        for d in pool.map(build, [j for j in jobs() if not want or j[0] in want]):
            report(d)
            all_.append(d)
    if want:
        for d in all_:
            picture(d).save("/tmp/pak_%s.png" % d["name"])
    else:
        write(all_)
