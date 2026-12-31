#!/usr/bin/env python3
# LONG DRIVE: the real road from Islamabad to Babusar Top, every kilometre of it, north up and in one piece: Srinagar Highway, M-1, Hazara
# Motorway (M-15), Karakoram Highway (N-35), and the N-15 through Balakot and Naran. It is cut into the places of scripts/long.gd, which lie on one map and need no tunnel
# between them. make_pak.py does the land, houses and woods of each, so what is new there comes to these places as well.
# Source: tools/pak/long.npz and long_north.npz, from the same maps as there ((c) OpenStreetMap contributors, ODbL 1.0; heights: NASA SRTM).
#   python3 tools/make_long.py          (all)
#   python3 tools/make_long.py line     (only how the road runs and where it is cut)
#   python3 tools/make_long.py fetch [long_north]    (gets the source from the net again)
import gzip, heapq, json, math, multiprocessing, os, re, sys, time, urllib.error, urllib.parse, urllib.request
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
import numpy as np
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_pak as mp
from make_pak import CELL, HOME, SRC, STEP, TUBE, outlines, steer, straight, unit
from make_islamabad import no_steeper, open_bends, radius, resample, smooth, tunnel_line

LEGS = { # file: from, to, the box they lie in, the kinds of road
    "long": ((33.6917, 73.0609), (34.1879, 73.2330), "(33.55,72.52,34.24,73.32)", "motorway|trunk"), # Zero Point, and the north end of Abbottabad
    "long_north": ((34.1500, 73.2175), (35.1475, 74.0465), "(34.13,73.10,35.20,74.12)", "trunk|primary")} # Abbottabad, Babusar Top
COST = {"motorway": 1.0, "motorway_link": 1.2, "trunk": 2.0, "trunk_link": 2.4, "primary": 2.6, "primary_link": 3.1}

def metres(a, b):
    return math.hypot((a[0] - b[0]) * 110950, (a[1] - b[1]) * 92300)

def ask(q): # patiently: the server is shared, and says in a remark when it gave up half way
    for wait in (30, 75, 120, 0):
        try:
            r = urllib.request.Request("https://overpass-api.de/api/interpreter", urllib.parse.urlencode({"data": "[out:json][timeout:100];(%s;);out geom qt;" % q}).encode(), {"User-Agent": "osm-extract/1.0"})
            got = json.load(urllib.request.urlopen(r, timeout=130))
            if "remark" not in got:
                return got["elements"]
            why = got["remark"]
        except urllib.error.HTTPError as e:
            if e.code not in (429, 504):
                raise
            why = e
        print("  waiting:", why, flush=True)
        time.sleep(wait)
    raise SystemExit("the map server does not answer: try again later")

def fetch(leg):
    FROM, TO, BOX, kinds = LEGS[leg]
    ways = [e for e in ask('way[highway~"^(%s)(_link)?$"]' % kinds + BOX) if len(e["nodes"]) > 1]
    at, on = {}, defaultdict(list)
    for e in ways:
        t = e["tags"]
        kind = 1 if "motorway" in t["highway"] else 0
        tag = kind | (2 if t.get("bridge", "no") != "no" else 0) | (4 if t.get("tunnel", "no") != "no" else 0)
        p = [(q["lat"], q["lon"]) for q in e["geometry"]]
        at.update(zip(e["nodes"], p))
        for a, b in zip(e["nodes"], e["nodes"][1:]):
            d = metres(at[a], at[b])
            on[a].append((b, d * COST[t["highway"]], tag))
            if t.get("oneway", "yes" if kind else "no") != "yes":
                on[b].append((a, d * COST[t["highway"]], tag))
    first, last = (min((n for n in at if n in on), key=lambda n: metres(at[n], q)) for q in (FROM, TO))
    best, back, todo = {first: 0.0}, {}, [(0.0, first)]
    while todo:
        c, n = heapq.heappop(todo)
        if n == last:
            break
        if c > best[n]:
            continue
        for m, d, tag in on[n]:
            if c + d < best.get(m, 1e18):
                best[m], back[m] = c + d, (n, tag)
                heapq.heappush(todo, (c + d, m))
    road, tags, n = [at[last]], [0], last
    while n != first:
        n, tag = back[n]
        road.append(at[n])
        tags.append(tag)
    road, tags = np.array(road[::-1]), np.array(tags[::-1], np.int8) # tags: of the piece that begins at each point
    s = np.r_[0, np.cumsum([metres(a, b) for a, b in zip(road, road[1:])])]
    print("%.1f km, %d points, starts %s, ends %s" % (s[-1] / 1e3, len(road), road[0], road[-1]))
    els = {}
    k = 0
    while k < s[-1]: # what stands and flows along it, 12 km at a time
        some = road[(s >= k - 600) & (s <= k + 12600)]
        box = "(%.4f,%.4f,%.4f,%.4f)" % (*(some.min(0) - 0.006), *(some.max(0) + 0.007))
        got = ask(";".join(w + box for w in ("way[building]", "way[natural=water]", 'way[waterway~"^(river|canal)$"]', "relation[natural=water]", "way[natural=wood]", "way[landuse=forest]")))
        for e in got:
            p = np.array([(q["lat"], q["lon"]) for g in ([e] if "geometry" in e else e.get("members", [])) for q in g.get("geometry", []) if q])
            if len(p) and np.hypot((p[::3, None, 0] - some[None, :, 0]) * 110950, (p[::3, None, 1] - some[None, :, 1]) * 92300).min() < (450 if "building" in e.get("tags", {}) else 800):
                els[e["type"], e["id"]] = e
        print("  km %d: %d outlines, %d so far" % (k / 1000, len(got), len(els)), flush=True)
        k += 12000
        time.sleep(4)
    els = list(els.values())
    of = lambda key, some: outlines([e for e in els if e.get("tags", {}).get(key) in some or some == ("*",) and key in e.get("tags", {})])
    flat = lambda some: np.array([v for p in some for v in p + [(np.nan, np.nan)]], float).reshape(-1, 2)
    tiles = {}
    def dem(r, c): # rows south from 35 N, columns east from 72 E, in 1/3600 of a degree
        out = np.zeros((len(r), len(c)), np.int16)
        for j in np.unique(r // 3600):
            for i in np.unique(c // 3600):
                if (j, i) not in tiles:
                    raw = gzip.decompress(urllib.request.urlopen("https://elevation-tiles-prod.s3.amazonaws.com/skadi/N%d/N%dE%03d.hgt.gz" % (34 - j, 34 - j, 72 + i), timeout=150).read())
                    tiles[j, i] = np.frombuffer(raw, ">i2").reshape(3601, 3601)
                a, b = np.flatnonzero(r // 3600 == j), np.flatnonzero(c // 3600 == i)
                out[np.ix_(a, b)] = tiles[j, i][np.ix_(r[a] % 3600, c[b] % 3600)]
        return out
    r0, r1 = (int((35 - v) * 900) * 4 for v in (road[:, 0].max() + 0.08, road[:, 0].min() - 0.08))
    c0, c1 = (int((v - 72) * 900) * 4 for v in (road[:, 1].min() - 0.10, road[:, 1].max() + 0.10))
    rows, cols = np.arange(r0, r1), np.arange(c0, c1)
    fine = dem(rows, cols)
    fine = np.where(fine < -100, np.median(fine), fine).astype(np.int16)
    far = fine[::4, ::4]
    keep = np.zeros(far.shape, bool) # the fine heights are needed near the road only
    i, j = ((35 - road[:, 0]) * 900 - r0 / 4).astype(int), ((road[:, 1] - 72) * 900 - c0 / 4).astype(int)
    for a, b in set(zip(i, j)):
        keep[max(a - 16, 0):a + 17, max(b - 18, 0):b + 19] = True
    big = np.repeat(np.repeat(keep, 4, 0), 4, 1)
    fine = np.where(big, fine, 0).astype(np.int16)
    np.savez_compressed(SRC + leg + ".npz", road=road, tags=tags, dem=fine, far=far, at=np.array((35 - r0 / 3600, 72 + c0 / 3600)), house=flat(of("building", ("*",))),
        water=flat(of("natural", ("water",))), river=flat(of("waterway", ("river", "canal"))), wood=flat(of("natural", ("wood",)) + of("landuse", ("forest",))))
    print("%.1f MB, heights %s %d..%d" % (os.path.getsize(SRC + leg + ".npz") / 1e6, fine.shape, far.min(), far.max()))

# ---------------- The road ----------------
LAT0, LON0 = 33.95, 72.85
KX, KY = 111320.0 * math.cos(math.radians(LAT0)), 110950.0
WIDE, NARROW, SMALL = 14.5, 6.0, 4.8 # half the road: three lanes a side with a barrier, one a side, the same without a shoulder
IN = np.array((-1.0, 0.0)) # out of the tunnel from Islamabad one drives west

def flat(lat, lon): # m east and south of LAT0, LON0
    return np.stack(((np.asarray(lon, float) - LON0) * KX, (LAT0 - np.asarray(lat, float)) * KY), -1)

def widen(p, r): # the ramps between two motorways are far tighter than the road drawn here: cut their corners
    for _ in range(200):
        bad = np.flatnonzero(radius(p, 5) < r) + 5
        bad = bad[(bad > 12) & (bad < len(p) - 12)]
        if not len(bad):
            break
        w = np.zeros(len(p))
        w[bad] = 1
        w = np.clip(np.convolve(w, np.hanning(301), "same"), 0, 1)[:, None]
        p = resample(p * (1 - w) + smooth(p, 40) * w, STEP)
    return p

def join(a, b): # the end of one line and the beginning of the next, without a kink where they meet
    mid = unit(unit(a[-1] - a[-8]) + unit(b[7] - b[0]))
    t = np.linspace(0, 1, 60)[:, None] ** 2
    a[-60:] += t * (a[-1] - 3 * np.arange(59, -1, -1)[:, None] * mid - a[-60:])
    b[:60] += t[::-1] * (b[0] + 3 * np.arange(60)[:, None] * mid - b[:60])
    return np.r_[a, b[1:]]

EXIT = (34.0929, 73.1601) # Shah Maqsood: here the motorway is left
MANDIAN = (34.1720, 73.2265) # in the north of Abbottabad: from here on the second source is used, for the land as well
N15 = (34.34196, 73.21324) # behind Mansehra: here the Karakoram Highway is left for the narrow road to Babusar Top
TUNNEL = (34.84460, 73.55570) # south of Naran the real road goes 490 m through a spur: here it goes round it, where the river has left room
class Run:
    def __init__(self):
        self.src = [np.load(SRC + leg + ".npz") for leg in LEGS]
        ll, tags = self.src[0]["road"], self.src[0]["tags"]
        p = flat(*ll.T)
        first = np.flatnonzero(np.hypot(*(p - p[0]).T) < 450)[-1] # it turns round once before it sets off
        p, tags = p[first:], tags[first:]
        end = int(np.argmin(np.hypot(*(p - flat(*EXIT)).T)))
        a, b = (resample(smooth(resample(q, 1.0), sigma), STEP) for q, sigma in ((p[:end + 1], 45), (p[end:], 9)))
        a, b = widen(a, 260), open_bends(b, 34)
        back = [i for i in range(max(len(b) - 200, 0), len(b) - 25) if np.hypot(*(b[i + 25:] - b[i]).T).min() < 30]
        if back: # the route turns round at its end and comes back beside itself
            b = b[:back[0]]
        line = join(a, b)
        head = steer(line[0], unit(line[0] - line[3]), -IN, 300.0)
        head += straight(head[-1], -IN, 40)
        road = resample(np.r_[np.array(head[::-1]), line], STEP)
        self.corner = road.min(0) - 600 # of the picture of the water in heights()
        # on to Babusar Top: the same road in the other source, so all but the same line where one takes over from the other
        q, more = flat(*self.src[1]["road"].T), self.src[1]["tags"]
        turn = int(np.argmin(np.hypot(*(q - flat(*N15)).T)))
        a, b = (open_bends(resample(smooth(resample(v, 1.0), sigma), STEP), r) for v, sigma, r in ((q[:turn + 1], 9, 34), (q[turn:], 5, 16)))
        north = join(a, b)
        t = np.gradient(north, axis=0)
        by = np.abs(np.arange(len(north)) - np.argmin(np.hypot(*(north - flat(*TUNNEL)).T))) / 80.0
        north = resample(north + np.c_[t[:, 1], -t[:, 0]] / np.hypot(*t.T)[:, None] * (28 * mp.ease(1 - by))[:, None], STEP)
        i, j = (int(np.argmin(np.hypot(*(v - flat(*MANDIAN)).T))) for v in (road, north))
        j += int(np.argmin(np.hypot(*(north[j - 5:j + 6] - road[i]).T))) - 5
        north = north[j:]
        north[:100] += (road[i] - north[0]) * (1 - mp.ease(np.arange(100) / 99.0))[:, None]
        road = np.r_[road[:i], north] # what lies before it stays as it was, to the last point
        tube = tunnel_line(road[0], -IN, math.radians(-55))[::-1] # from where Islamabad's half of it ends
        self.m0, self.mouth = len(tube), road[0]
        self.road = np.r_[tube, road]
        self.n = len(self.road)
        self.change, self.narrow = self.near(p[end]), self.near(q[turn]) # the last point of the motorway, and of the Karakoram Highway
        self.deck, self.tunnels = np.zeros(self.n, bool), []
        for p, tags in ((p, tags), (q, more)):
            for k in np.flatnonzero(tags & 2):
                if k + 1 < len(p):
                    self.deck[self.near(p[k]):self.near(p[k + 1]) + 1] = True
            self.tunnels += [(self.near(p[k]), self.near(p[k + 1])) for k in np.flatnonzero(tags & 4) if k + 1 < len(p)]

    def near(self, q): # the point of the road nearest to q
        return int(np.argmin(np.hypot(*(self.road - q).T)))

    def km(self, i):
        return (i - self.m0) * STEP / 1e3

# ---------------- The places it is cut into ----------------
# km where each begins (it is cut at the straightest spot near by), its name on boards and in the menu. What stands there, in km of the whole road:
# toll, exits [city of make_pak.py's TOWNS, km, side: 1 left], rests [km, side], towns [km, m round it, houses for every 100 m of road, kind].
FIELDS = dict(half=WIDE, steep=0.04, side=560, snow=9000, wood=0.06, far=0.25, field=1.0, noise=0, steppe=0.35, rocky=0.0, wet=True, marks=[])
CITY = dict(FIELDS, wood=0.10, field=0.5)
HILLS = dict(FIELDS, wood=0.16, far=0.45, steppe=0.25)
ABBOTT = dict(mp.PLACES["abbott"], like="abbott", side=560)
KKH = dict(ABBOTT, marks=[], wood=0.30)
PINES = dict(mp.PLACES["nathia"], like="nathia", side=560, marks=[], wood=0.55, far=0.6, field=0.25, steppe=0.2, wet=False) # the ridge between Mansehra and Balakot
NARAN = dict(mp.PLACES["naran"], like="naran", side=600, marks=[])
KUNHAR = dict(NARAN, wood=0.62, far=0.62, steppe=0.18, rocky=0.22, noise=2.5) # deep and green, the river below
HIGH = dict(mp.PLACES["babusar"], like="babusar", side=600, marks=[]) # above the last tree
CUTS = [
    (0.0, "SRINAGAR HIGHWAY", dict(CITY, towns=[(2, 2600, 9), (6.5, 2200, 7)])),
    (8.6, "GOLRA", dict(CITY, towns=[(10, 1800, 7), (14.5, 1600, 5)])),
    (17.0, "HAKLA", dict(FIELDS, towns=[(18.5, 900, 4)])),
    (24.2, "TAXILA", dict(FIELDS, toll=25.9, exits=[("taxila", 28.4, 1)], towns=[(30.8, 800, 4)])),
    (33.0, "FATEH JANG", dict(FIELDS, rests=[(36.6, -1), (37.0, 1)], towns=[(34.3, 700, 4), (39.5, 700, 4)])),
    (41.2, "HASAN ABDAL", dict(FIELDS, exits=[("hasan", 44.5, 1)], towns=[(47.5, 700, 4)])),
    (49.3, "HARO", dict(FIELDS, towns=[(51.0, 700, 4), (54.0, 700, 3)])),
    (56.3, "BURHAN", dict(FIELDS, towns=[(60.5, 800, 5)])),
    (65.0, "HATTAR", dict(FIELDS, towns=[(67.0, 700, 4), (71.0, 800, 5)])),
    (73.3, "JARI KAS", dict(FIELDS, rests=[(78.3, -1), (78.7, 1)], towns=[(75.6, 900, 6), (80.5, 600, 4)])),
    (82.0, "HARIPUR", dict(FIELDS, exits=[("haripur", 87.9, 1)], towns=[(84.5, 800, 5), (90.0, 700, 5)])),
    (91.5, "SARAI SALEH", dict(HILLS, towns=[(93.0, 900, 6), (97.5, 700, 4)])),
    (100.4, "SHAH MAQSOOD", dict(HILLS, towns=[(104.5, 700, 4), (107.5, 700, 4)])),
    (109.0, "HAVELIAN", dict(HILLS, towns=[(112.5, 800, 5), (116.2, 1300, 8), (118.5, 700, 6)])),
    (None, "KARAKORAM HIGHWAY", dict(ABBOTT, marks=[], towns=[(120.6, 900, 12), (124.0, 700, 9)])), # from where the motorway ends
    (126.9, "ABBOTTABAD", ABBOTT),
    (135.2, "QALANDARABAD", dict(KKH, towns=[(142.0, 900, 9)])),
    (144.0, "MANSEHRA ROAD", dict(KKH, towns=[(147.5, 600, 6)])),
    (151.0, "MANSEHRA", dict(KKH, towns=[(154.6, 1700, 15)])),
    (159.8, "MANSEHRA HILLS", dict(PINES, towns=[(162.5, 500, 5, 1)])),
    (167.8, "ATTAR SHISHA", dict(PINES, towns=[(170.6, 600, 9, 1)])),
    (176.2, "BALAKOT ROAD", dict(PINES, towns=[(180.0, 350, 5, 1)])),
    (185.0, "BALAKOT", dict(KUNHAR, towns=[(190.8, 1100, 17, 1)])),
    (195.0, "KUNHAR VALLEY", dict(KUNHAR, towns=[(199.5, 350, 5, 1)])),
    (204.5, "KAWAI", dict(KUNHAR, towns=[(210.5, 450, 10, 1)])),
    (213.6, "PARAS", dict(KUNHAR, towns=[(216.5, 450, 9, 1)])),
    (222.0, "JARED", dict(KUNHAR, towns=[(224.5, 350, 7, 1)])),
    (230.0, "MAHANDRI", dict(KUNHAR, towns=[(231.5, 450, 10, 1)])),
    (240.0, "KAGHAN", dict(KUNHAR, towns=[(246.8, 550, 12, 1)])),
    (250.0, "KAGHAN VALLEY", dict(NARAN, towns=[(255.0, 300, 4, 1)])),
    (258.0, "NARAN ROAD", dict(NARAN, towns=[(261.5, 250, 4, 1)])),
    (265.5, "NARAN", dict(NARAN, towns=[(269.4, 900, 20, 1), (272.5, 300, 6, 1)])),
    (275.0, "UPPER KUNHAR", dict(NARAN, wood=0.30, towns=[(278.5, 250, 4, 1)])),
    (283.0, "BATTAKUNDI", dict(NARAN, wood=0.22, towns=[(283.8, 400, 9, 1)])),
    (292.0, "BURAWAI", dict(NARAN, wood=0.08, far=0.0, steppe=0.4, towns=[(298.3, 350, 7, 2)])),
    (301.0, "JALKHAD", dict(HIGH, towns=[(303.5, 250, 5, 2)])),
    (309.5, "BESAL", dict(HIGH, towns=[(311.7, 300, 7, 2)])),
    (316.0, "LULUSAR", dict(HIGH, towns=[(322.5, 200, 3, 2)])),
    (325.0, "BABUSAR TOP", dict(HIGH, towns=[(331.9, 320, 10, 2)])),
]
BLOCK = 10000.0 # m: each place counts its metres from the nearest corner of such squares, see scripts/long.gd
MARGIN = 500    # points of the road beyond a place's ends that its land knows of

def bilinear(g, r, c):
    r, c = np.clip(r, 0, g.shape[0] - 1.001), np.clip(c, 0, g.shape[1] - 1.001)
    i, j = r.astype(int), c.astype(int)
    f, h = r - i, c - j
    return (g[i, j] * (1 - h) + g[i, j + 1] * h) * (1 - f) + (g[i + 1, j] * (1 - h) + g[i + 1, j + 1] * h) * f

class Land: # what the map knows of the ground
    def __init__(self, run):
        self.dem, self.low, self.corner = [], [], [src["at"] for src in run.src] # one of each source
        self.lines = defaultdict(list)
        for src in run.src:
            far = src["far"].astype(np.float32)
            dem = src["dem"].astype(np.float32)
            self.dem.append(np.where(dem == 0, np.repeat(np.repeat(far, 4, 0), 4, 1)[:dem.shape[0], :dem.shape[1]], dem))
            low = self.dem[-1].copy() # the lowest within 90 m
            for ax in (0, 1):
                all_ = low
                for k in (-3, -2, -1, 1, 2, 3):
                    low = np.minimum(low, np.roll(all_, k, ax))
            self.low.append(low)
            for key in ("water", "river", "wood", "house"):
                d = src[key]
                cut = np.flatnonzero(np.isnan(d[:, 0]))
                some = [flat(*d[a:b].T) for a, b in zip(np.r_[0, cut + 1].astype(int), cut)]
                self.lines[key] += [p for p in some if (p[:, 1].mean() < self.SPLIT) == (src is run.src[1])] # both know Abbottabad

    SPLIT = float(flat(*MANDIAN)[1]) # south of it the first source, north of it the second

    def at(self, g, x, z):
        x, z = np.asarray(x), np.asarray(z)
        a, b = (bilinear(v, (top - LAT0 + z / KY) * 3600, (LON0 + x / KX - left) * 3600) for v, (top, left) in zip(g, self.corner))
        return np.where(z < self.SPLIT, b, a)

def heights(run, land): # of the road, and where it is on a bridge
    road, n, c = run.road, run.n, run.change
    t = np.gradient(road, axis=0)
    l = np.c_[t[:, 1], -t[:, 0]] / np.hypot(*t.T)[:, None]
    lo = run.corner + np.floor((road.min(0) - 600 - run.corner) / 10) * 10
    size = ((road.max(0) - lo + 600) / 10).astype(int)
    im = mp.Image.new("L", tuple(int(v) for v in size))
    g = mp.ImageDraw.Draw(im)
    for key, wide in (("water", 0), ("river", 3)):
        for p in land.lines[key]:
            q = [tuple(v) for v in (p - lo) / 10]
            if wide or len(q) < 3:
                g.line(q, fill=255, width=3)
            else:
                g.polygon(q, fill=255)
    wet = np.array(im) > 0
    hit = lambda far: np.any([wet[tuple(((road + l * a + unit_t * b - lo) / 10).astype(int).T[::-1])] for a in np.arange(-far, far + 1, 10) for b in (-10, 0, 10)], 0)
    unit_t = np.c_[-l[:, 1], l[:, 0]]
    cross, near = hit(10), hit(70)
    side = np.array([land.at(land.dem, *(road + l * a).T) for a in range(-50, 51, 10)])
    y = np.where(np.arange(n) < c, side.mean(0), side[4:7].mean(0))
    over = np.zeros(n, bool)
    runs = lambda m: np.flatnonzero(np.diff(np.r_[False, m, False].astype(int))).reshape(-1, 2)
    for a, b in runs(cross & (np.arange(n) < c)): # as long as the water is wide, and some more
        over[max(a - 9, 0):b + 9] = True
    for a, b in runs(run.deck & (np.arange(n) < c)):
        if b - a >= 15:
            over[a:b] = True
    over[:run.m0 + 100] = over[c - 60:] = False
    for a, b in runs(over):
        w = slice(max(a - 12, 0), b + 12)
        y[w] = np.maximum(y[w], np.percentile(side[:, w], 30) + 7.0)
    y = np.where(near & (np.arange(n) < c), np.maximum(y, side.min(0) + 5.0), y)
    # the bridges of the smaller road: from bank to bank, and nowhere in the flood of a river beside it
    y = np.where(hit(30) & (np.arange(n) >= run.narrow), np.maximum(y, side.min(0) + 4.0), y)
    for a, b in runs(run.deck & (np.arange(n) >= run.narrow)):
        if b - a >= 8:
            over[a:b] = True
            a, b = max(a - 4, 0), min(b + 4, n - 1)
            y[a:b] = np.maximum(y[a:b], np.linspace(y[a], y[b], b - a))
    for a, b, most, wide in ((0, c + 1, 0.035, 141), (c, run.narrow + 1, 0.09, 43), (run.narrow, n, 0.09, 121)):
        kern, soft = np.hanning(wide) / np.hanning(wide).sum(), 14 if a == c else 60
        h = y[a:b].copy()
        for _ in range(3):
            if a:
                h[:soft] = y[a]
            else:
                h[:run.m0 + 30] = h[run.m0 + 30]
            h = no_steeper(h, STEP, most)
            h = np.convolve(np.pad(h, wide // 2, mode="edge"), kern, "valid")
        if a:
            h[:soft] = y[a] + (h[soft] - y[a]) * mp.ease(np.arange(soft) / soft)
        else:
            h[:run.m0 + 1] = h[run.m0]
        y[a:b] = h
    return y, over

def widths(run):
    i, c = np.arange(run.n), run.change
    t = np.clip((i - run.narrow) * STEP / 100, 0, 1)
    half = np.where(i < c, WIDE, NARROW + (SMALL - NARROW) * mp.ease(t))
    for m, way, far in ((run.m0, 1, 260), (c, -1, 260), (c, 1, 100)): # as wide as a tunnel where another kind of road begins
        t = mp.ease(((i - m) * way * STEP - 15) / far)
        half = np.where((i - m) * way >= 0, half * t + TUBE * (1 - t), half) if way > 0 or m == c else half
    half[:run.m0 + 1] = TUBE
    return half

class Piece: # as make_pak.py's Place
    def __init__(self, run, land, half, hy, over, no, a, b, title, c):
        m = lambda km: (km - run.km(a)) * 1e3 - (run.m0 - a) * STEP * (no == 0)
        self.name, self.title, self.no, self.a, self.b, self.seed = "l%02d" % (no + 1), title, no, a, b, 300 + no
        self.run, self.land = run, land
        self.c = c = dict(c, title=title)
        if "toll" in c:
            c["toll"] = m(c["toll"])
        c["exits"] = [(nm, m(km), side) for nm, km, side in c.get("exits", [])]
        c["rests"] = [(m(km), side) for km, side in c.get("rests", [])]
        c["towns"] = [(*self.back(run.road[run.m0 + int(t[0] * 1e3 / STEP)]), t[1], t[2], t[3] if len(t) > 3 else 0) if len(t) < 5 else t for t in c["towns"]]
        self.road, self.half, self.hy, self.over = (v[a:b + 1] for v in (run.road, half, hy, over))
        self.mouths, self.last = (run.m0 if no == 0 else 0, b - a), b == run.n - 1
        self.inn = IN
        self.grid = run.mouth
        self.beyond = [(run.road[i], half[i], hy[i], bool(over[i]), True) for i in [*range(max(a - MARGIN, 0), a), *range(b + 1, min(b + 1 + MARGIN, run.n))]]
        self.origin = np.round(self.road.mean(0) / BLOCK) * BLOCK

    def back(self, q):
        return LAT0 - q[1] / KY, LON0 + q[0] / KX

    def flat(self, lat, lon):
        return flat(lat, lon).reshape(-1, 2)

    def height(self, x, z, far=False):
        return self.land.at(self.land.dem, x, z)

    def polys(self, key):
        lo, hi = self.road.min(0) - 1500, self.road.max(0) + 1500
        return [p for p in self.land.lines[key] if (p.max(0) > lo).all() and (p.min(0) < hi).all()]

def pieces(run, land):
    hy, over = heights(run, land)
    half = widths(run)
    r = radius(run.road, 40) # over 240 m
    r = np.r_[r[:1].repeat(40), r, r[-1:].repeat(40)]
    cuts = []
    for km, *_ in CUTS[1:]:
        if km is None:
            cuts.append(run.change)
            continue
        i = run.m0 + int(km * 1e3 / STEP)
        some = np.arange(i - 180, i + 180)
        ok = np.array([not over[k - 40:k + 40].any() for k in some])
        cuts.append(int(some[np.argmax(np.where(ok, np.minimum(r[some], 2e4) - np.abs(some - i), -1e9))]))
    cuts = [0] + cuts + [run.n - 1]
    return [Piece(run, land, half, hy, over, k, a, b, title, c) for k, (a, b, (_, title, c)) in enumerate(zip(cuts, cuts[1:], CUTS))]

T = mp.TILE * CELL # m: a drawn square of land.gd
def make(no):
    pl = all_[no] # not handed over but there since the fork
    d = mp.build(pl)
    run, at, size, H = pl.run, d["at"], d["size"], d["H"]
    # own: the squares this place draws: those round its piece of the road, and its cities
    nx, nz = (size - 1) // mp.TILE
    mid = at + np.stack(np.meshgrid(np.arange(nx), np.arange(nz)), -1) * T + T / 2
    some = np.arange(max(pl.a - 3000, 0) // 5 * 5, min(pl.b + 3000, run.n), 5) # the same points for all places, or two of them take one square
    far = np.hypot(*np.moveaxis(mid[:, :, None] - run.road[some][None, None], -1, 0))
    who, near = some[far.argmin(-1)], far.min(-1)
    own = (near < 600) & (who >= pl.a) & (who < pl.b if not pl.last else True)
    for city, *_ in d["sights"]:
        q = city.back(mid[..., 0], mid[..., 1])
        x0, z0, x1, z1 = city.c["box"]
        own |= (q[..., 0] > x0 - 190) & (q[..., 0] < x1 + 190) & (q[..., 1] > z0 - 190) & (q[..., 1] < z1 + 190)
    mine = lambda q: own[tuple(np.clip((np.asarray(q)[:, :2] - at) // T, 0, (nx - 1, nz - 1)).astype(int).T[::-1])] if len(q) else np.zeros(0, bool)
    keep = mine(d["trees"])
    d["trees"], d["deep"] = d["trees"][keep], d["deep"][keep]
    for k in ("lone", "rocks"):
        d[k] = d[k][mine(d[k])]
    for k in ("houses", "bazaar"):
        if k in d:
            d[k] = [h for h, m in zip(d[k], mine(d[k])) if m]
    w = np.array(d["water"], float).reshape(-1, 6)
    d["water"] = w[own[(w[:, 1] // 10).astype(int).clip(0, nz - 1), (w[:, 0] // 10).astype(int).clip(0, nx - 1)]].ravel().tolist()
    # the wide land around: below everything that some place draws in detail
    f0, fs, cell = d["far_at"], d["far_size"], mp.FAR_CELL
    GX, GZ = np.meshgrid(f0[0] + np.arange(fs[0]) * cell, f0[1] + np.arange(fs[1]) * cell)
    wide = pl.land.at(pl.land.low, GX, GZ) - 1.0
    some = np.arange(max(pl.a - 6000, 0), min(pl.b + 6000, run.n), 12)
    for k in range(GX.shape[0]):
        e = np.hypot(GX[k][:, None] - run.road[some, 0], GZ[k][:, None] - run.road[some, 1])
        i, e = some[e.argmin(1)], e.min(1)
        wide[k] = np.where(e < 750, np.minimum(wide[k] - 6.0, pl.allhy[i] - 3.0 + np.maximum(e - 150, 0) * 0.25), wide[k])
    J, I = ((GX - at[0]) / CELL).round().astype(int), ((GZ - at[1]) / CELL).round().astype(int)
    r = int(cell / CELL)
    for a, b in zip(*np.nonzero((I >= 0) & (J >= 0) & (I < size[1]) & (J < size[0]))):
        i, j = I[a, b], J[a, b]
        wide[a, b] = min(wide[a, b], H[max(i - r, 0):i + r + 1, max(j - r, 0):j + r + 1].min() - 1.0)
    d["far"] = np.round(wide * 8) / 8
    inside = np.repeat(np.repeat(own, mp.TILE, 0), mp.TILE, 1)
    seen = np.zeros(H.shape, bool)
    seen[:-1, :-1] = inside
    seen = mp.grown(seen, 12) # the edge of a square asks its neighbours
    d["H"] = np.where(seen, H, np.floor(H[seen].min()) - 300.0) # below any road of the places beside it: it is solid
    d["parts"] = {"OWN": own.astype(float).ravel()}
    d["go"], d["world"] = pl.shift - pl.origin, pl.shift
    d["up"] = pl.up
    d["more"] = "\t\torigin = Vector2(%.0f, %.0f), along = %.1f, motor = %s,\n" % (*pl.origin, run.km(pl.a) * 1e3, str("like" not in pl.c).lower())
    if "like" in pl.c:
        d["more"] += '\t\tlike = "%s",%s\n' % (pl.c["like"], " decks = [%s]," % ", ".join("[%d, %d]" % tuple(t) for t in d["decks"]) if len(d["decks"]) else "")
    pl.run = pl.land = pl.beyond = pl.allhy = None # it goes back through a pipe
    return d

def meet(a, b): # two neighbours know the same 120 m of ground where they meet: from the heights of the one softly to those of the other
    off = np.round((b["at"] - a["at"]) / CELL).astype(int)
    lo, hi = np.maximum(off, 0), np.minimum(a["size"], off + b["size"])
    va, vb = a["H"][lo[1]:hi[1], lo[0]:hi[0]], b["H"][lo[1] - off[1]:hi[1] - off[1], lo[0] - off[0]:hi[0] - off[0]]
    own = np.zeros((b["size"][1], b["size"][0]))
    own[:-1, :-1] = np.repeat(np.repeat(b["parts"]["OWN"].reshape((b["size"][1] - 1) // mp.TILE, -1), mp.TILE, 0), mp.TILE, 1)
    w = mp.boxes(own, 12)[lo[1] - off[1]:hi[1] - off[1], lo[0] - off[0]:hi[0] - off[0]]
    both = (va != a["H"].min()) & (vb != b["H"].min())
    off_by = np.abs(va - vb)[both].max()
    va[both] = vb[both] = (va * (1 - w) + vb * w)[both]
    return off_by

def show(run):
    r = radius(run.road, 5)
    print("%.1f km, motorway until km %.1f, tightest there %.0f m, behind it %.0f m, from km %.1f on %.0f m" % (run.km(run.n), run.km(run.change), r[:run.change - 20].min(), r[run.change + 20:run.narrow - 20].min(), run.km(run.narrow), r[run.narrow + 20:].min()))
    print("reach: x %.0f..%.0f, z %.0f..%.0f" % (*np.sort(run.road[:, 0])[[0, -1]], *np.sort(run.road[:, 1])[[0, -1]]))
    print("tunnels at km", [round(run.km(a), 1) for a, b in run.tunnels])
    gaps = np.flatnonzero(np.diff(np.r_[False, run.deck, False].astype(int))).reshape(-1, 2)
    print("bridges at km", ", ".join("%.1f (%d m)" % (run.km(a), (b - a) * 3) for a, b in gaps if b - a > 15))
    for nm, la, lo in (("M-1 joins", 33.5943, 72.8669), ("toll", 33.6545, 72.8240), ("exit N-5", 33.6523, 72.8274), ("exit Brahma Bahtar", 33.7440, 72.7043), ("Burhan", 33.8461, 72.6215), ("exit Jari Kas", 33.9132, 72.7799),
            ("exit Haripur", 33.9348, 72.9065), ("Haripur", 33.9960, 72.9340), ("Shah Maqsood", 34.0929, 73.1601), ("Havelian", 34.0530, 73.1570), ("Salhad", 34.1405, 73.2135), ("Abbottabad", 34.1560, 73.2205), ("Mandian", 34.1810, 73.2300)):
        q = flat(la, lo)
        i = run.near(q)
        print("  %-20s km %6.1f, %5.0f m away" % (nm, run.km(i), np.hypot(*(run.road[i] - q))))
    t = np.unwrap(np.arctan2(*np.gradient(run.road, axis=0).T[::-1]))
    for k in range(0, run.n, 1000):
        print("  km %5.1f  x %7.0f z %7.0f  heading %4.0f" % (run.km(k), *run.road[k], math.degrees(t[k]) % 360), end="\n" if k // 1000 % 3 == 2 else "  |")

if __name__ == "__main__":
    if sys.argv[1:2] == ["fetch"]:
        for leg in sys.argv[2:] or LEGS:
            fetch(leg)
        sys.exit()
    run = Run()
    if sys.argv[1:] == ["line"]:
        show(run)
        sys.exit()
    land = Land(run)
    x, y, z = map(float, re.search(r"const EXIT_AT := Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)", open(HOME + "/scripts/islamabad_data.gd").read()).groups())
    all_ = pieces(run, land)
    for pl in all_:
        pl.shift, pl.up = np.array((x, z)) - run.road[0], y - all_[0].hy[0]
        pl.origin = np.round((pl.road.mean(0) + pl.shift) / BLOCK) * BLOCK
        pl.allhy = np.concatenate([q.hy[:-1] for q in all_] + [all_[-1].hy[-1:]])
    want = sys.argv[1:]
    out = []
    with ProcessPoolExecutor(3, mp_context=multiprocessing.get_context("fork")) as pool:
        for d in pool.map(make, [pl.no for pl in all_ if not want or pl.name in want]):
            mp.report(d)
            out.append(d)
            if want:
                mp.picture(d).save("/tmp/long_%s.png" % d["name"])
    if not want:
        print("neighbours were off by", ", ".join("%.1f" % meet(a, b) for a, b in zip(out, out[1:])), "m")
        for d in out:
            H, size = d["H"], d["size"]
            d["spans"] = [v for a in range(0, size[1] - 1, mp.TILE) for b in range(0, size[0] - 1, mp.TILE) for q in [H[a:a + mp.TILE + 1, b:b + mp.TILE + 1]] for v in (q.min(), q.max())]
            mp.PLACES[d["name"]] = d["pl"].c
        mp.write(out, "long")
