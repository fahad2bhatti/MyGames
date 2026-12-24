#!/usr/bin/env python3
"""Lays out the road over FALCON PASS and the trail to the peak, shapes the mountain under them, and writes scripts/mountain_data.gd.

    python3 tools/make_mountain.py [picture.png]        needs numpy (and Pillow for the picture)

Change CORNERS and TRAIL (or TOP and PEAK) to move them, run this, then tests/mountain_test.gd. tools/mountain_land.json is the land
as it was before the mountain road: heights every 20 m on main.GRID, and the highway's middle every 10 m.
"""
import json, math, os, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
src = json.load(open(os.path.join(HERE, 'mountain_land.json')))
land = np.array(src['land']).reshape(301, 151)       # from x -1500, z -4500
highway = np.array(src['highway'])                   # x, height, z
NORTH = 1450.0                                       # where the road leaves the highway, m along it from the ring road
VALLEY = np.array([-165.0, 40.07, -802.0])           # its south end, where the short link to the valley road takes over: LINKS in city.gd. Placed so that the points up to the fork kept their places
TOP = 432.0                                          # height of the road at the top
DOWN = 0.10440                                       # slope from the top down past the fork, before the bends ease it
PEAK = 552.0                                         # ...and of the peak, where the trail ends
PX, PZ = -800.0, -1650.0
ROUND = 15.0                                         # radius of the turning place there, ROUND in mountain.gd
STEP = 3.0                                           # m between the road's points, STEP in mountain.gd


def on_highway(s):
    i = min(int(s / 10), len(highway) - 2)
    return highway[i] + (highway[i + 1] - highway[i]) * (s / 10 - i)


n0, n1 = on_highway(NORTH), VALLEY
# x, z and radius of every bend, from the north end to the south end. Hairpins are two bends of 18 m, 42 m apart.
CORNERS = [
    (n0[0], n0[2], 0),
    (-120, -2180, 110), (-300, -2262, 120), (-520, -2275, 140), (-745, -2198, 90),
    (-846, -2150, 19), (-828, -2104, 19),                        # hairpin 1, at the western foot
    (-560, -2085, 160), (-330, -2092, 150),
    (-205, -2062, 18), (-214, -2020, 18),                        # 2, above the tunnel's north mouth
    (-420, -2003, 140), (-610, -1982, 18), (-600, -1940, 18),    # 3
    (-420, -1930, 140), (-262, -1916, 18), (-271, -1874, 18),    # 4
    (-520, -1862, 18), (-511, -1820, 18),                        # 5
    (-300, -1806, 18), (-309, -1764, 18),                        # 6
    (-400, -1738, 60), (-505, -1712, 42), (-556, -1640, 42),     # the top, and round the west side of the peak
    (-480, -1580, 60), (-275, -1572, 18), (-284, -1530, 18),     # 7
    (-420, -1516, 140), (-590, -1512, 18), (-581, -1470, 18),    # 8
    (-400, -1452, 140), (-232, -1446, 18), (-241, -1404, 18),    # 9
    (-430, -1385, 140), (-672, -1372, 18), (-663, -1330, 18),    # 10
    (-430, -1302, 150), (-196, -1296, 18), (-205, -1254, 18),    # 11
    (-400, -1232, 140), (-622, -1215, 18), (-612, -1172, 18),    # 12
    (-400, -1136, 150), (-200, -1140, 90), (-98, -1112, 36), (-108, -1036, 36),  # the shoulder above the south mouth
    (-270, -1012, 120), (-420, -992, 70), (-472, -920, 48), (-392, -864, 60),
    (-210, -918, 45), (n1[0], n1[2], 0)]

# The trail leaves the road at its westernmost bend. Every bend by its angle (0 = east of the peak, 90 = south), its distance
# from the peak and its radius: round the south side, one hairpin in the west, then the other way round and up.
TRAIL = [(3, 142, 40), (50, 152, 80), (100, 155, 100), (150, 152, 60), (178, 141, 18), (180, 101, 18),
         (130, 101, 50), (75, 101, 60), (20, 100, 55), (-35, 92, 50), (-90, 86, 50), (-145, 73, 42), (163, 58, 32), (108, 54, 30), (50, 44, 20)]


# ---------------- The road ----------------
def centreline(corners):
    """Straights joined by arcs, a point about every metre."""
    p = np.array([r[:2] for r in corners], float)
    ends = [(p[0], p[0])]
    for i in range(1, len(p) - 1):
        a, b = p[i - 1] - p[i], p[i + 1] - p[i]
        a, b = a / np.hypot(*a), b / np.hypot(*b)
        th = math.pi - math.acos(np.clip(a @ b, -1, 1))
        t = corners[i][2] * math.tan(th / 2)
        ends.append((p[i] + a * t, p[i] + b * t, a, b, th, corners[i][2], t))
    ends.append((p[-1], p[-1]))
    pts = [p[0]]
    for i in range(1, len(p)):
        s0, e0 = ends[i - 1][1], ends[i][0]
        d = p[i] - p[i - 1]
        gap = (e0 - s0) @ d / np.hypot(*d)
        assert gap >= 0, 'bends overlap before corner %d %s by %.1f m' % (i, corners[i][:2], -gap)
        n = max(1, int(gap))
        pts += [s0 + (e0 - s0) * k / n for k in range(1, n + 1)]
        if i < len(p) - 1:
            _, _, a, b, th, r, t = ends[i]
            if th > 1e-3:
                mid = p[i] + (a + b) / np.hypot(*(a + b)) * math.hypot(r, t)
                v, w = ends[i][0] - mid, ends[i][1] - mid
                turn = np.sign(v[0] * w[1] - v[1] * w[0]) * th
                n = max(1, int(r * th))
                for k in range(1, n + 1):
                    c, s = math.cos(turn * k / n), math.sin(turn * k / n)
                    pts.append(mid + np.array([v[0] * c - v[1] * s, v[0] * s + v[1] * c]))
    return np.array(pts)


def resample(p, step):
    d = np.r_[0, np.cumsum(np.hypot(*np.diff(p, axis=0).T))]
    s = np.linspace(0, d[-1], round(d[-1] / step) + 1)
    return np.c_[np.interp(s, d, p[:, 0]), np.interp(s, d, p[:, 1])], s


def smooth(a, n):
    return np.convolve(np.pad(a, (n // 2, n // 2), mode='edge'), np.ones(n) / n, mode='valid')


def heading(c):
    return np.unwrap(np.arctan2(np.gradient(c[:, 1]), np.gradient(c[:, 0])))


raw = centreline(CORNERS)
c, _ = resample(raw, 1.0)
c = np.c_[smooth(c[:, 0], 9), smooth(c[:, 1], 9)]    # eases into the bends
c[0], c[-1] = raw[0], raw[-1]
c, s = resample(c, 1.0)
k0 = np.abs(np.gradient(heading(c)))
near = np.array([k0[max(0, i - 55):i + 56].max() for i in range(len(k0))])
sway = smooth(np.clip((1 / 26 - near) / (1 / 26 - 1 / 60), 0, 1), 81) * np.clip((np.minimum(s, s[-1] - s) - 70) / 80, 0, 1)
# spurs and gullies: on one face every leg swings out and in at the same x
c[:, 1] += sway * (11 * np.sin(c[:, 0] / 33 + 0.6) + 8 * np.sin(c[:, 0] / 21 + 2.1))
c, s = resample(c, STEP)
length = s[-1]
curve = np.abs(np.gradient(heading(c))) / STEP
top = int(np.argmin(np.hypot(c[:, 0] + 425, c[:, 1] + 1731)))
# the slope: gentler in the hairpins, none at the junctions and on the top
w = 1 - 0.45 * smooth(np.clip(curve * 18, 0, 1), 15)
w *= np.clip((np.minimum(s, length - s) - 30) / 60, 0, 1) * np.clip((np.abs(s - s[top]) - 45) / 50, 0, 1) * (1 + 0.12 * np.sin(s / 170))
up = s < s[top]
g = np.zeros_like(s)
g[up] = w[up] * (TOP - n0[1]) / (w[up].sum() * STEP)
late = np.clip((s[~up] - s[top] - 600) / 600, 0, 1)   # the first part down, past the fork, keeps its slope: the lower part takes what is left
more = ((TOP - n1[1]) / STEP - DOWN * w[~up].sum()) / (w[~up] * late).sum()
g[~up] = -w[~up] * (DOWN + more * late)
y = smooth(n0[1] + np.r_[0, np.cumsum((g[1:] + g[:-1]) * STEP / 2)], 9)
y[0], y[-1] = n0[1], n1[1]

# ---------------- The trail ----------------
fork = int(np.argmin(np.hypot(c[:, 0] + 541, c[:, 1] + 1640)))
raw = centreline([(*c[fork], 0)] + [(PX + r * math.cos(math.radians(a)), PZ + r * math.sin(math.radians(a)), bend) for a, r, bend in TRAIL] + [(PX, PZ, 0)])
tc, ts = resample(raw, 1.0)
wind = np.clip((ts - 40) / 40, 0, 1) * np.clip((ts[-1] - ts - 45) / 40, 0, 1)
th = heading(tc)
tc += (np.c_[np.sin(th), -np.cos(th)].T * wind * (1.3 * np.sin(ts / 10) + 0.5 * np.sin(ts / 6.3 + 1))).T
tc = np.r_[raw[:1], np.c_[smooth(tc[:, 0], 9), smooth(tc[:, 1], 9)][1:-1], raw[-1:]]
tc, ts = resample(tc, STEP)
tcurve = np.abs(np.gradient(heading(tc))) / STEP
# level at the fork, down to a saddle, then up in steps; level again on the peak
w = np.interp(ts, [0, 14, 30, 65, 90, 115], [0, 0, -0.4, -0.4, 0.7, 1]) * (1 - 0.35 * smooth(np.clip(tcurve * 18, 0, 1), 9)) * (1 + 0.3 * np.sin(ts / 23) * np.clip((ts - 100) / 60, 0, 1))
w *= np.clip((ts[-1] - ts - ROUND) / 20, 0, 1)
g = w * (PEAK - y[fork]) / (w.sum() * STEP)
ty = smooth(y[fork] + np.r_[0, np.cumsum((g[1:] + g[:-1]) * STEP / 2)], 5)

# ---------------- The mountain ----------------
# A smooth surface through the road (least squares on the 20 m grid), tied to the old land further away, with ridges on top.
CELL = 20.0
X0, Z0, X1, Z1 = -1300, -2460, 340, -800
nx, nz = int((X1 - X0) / CELL) + 1, int((Z1 - Z0) / CELL) + 1
xs, zs = X0 + np.arange(nx) * CELL, Z0 + np.arange(nz) * CELL
XX, ZZ = np.meshgrid(xs, zs)
# the range is lowered so that nothing stands above the top: mountain.gd shape() does the same outside this box
rows, cols = np.arange(301) * 20 - 4500, np.arange(151) * 20 - 1500
edge = np.clip((1150 - np.abs(cols)) / 150, 0, 1)[None, :]
low = np.where(land > 150, 150 + (land - 150) * 0.42, land)
base = np.where(((rows >= -2300) & (rows <= -1000))[:, None], land * (1 - edge) + low * edge, land)
base = base[(Z0 + 4500) // 20:(Z1 + 4500) // 20 + 1, (X0 + 1500) // 20:(X1 + 1500) // 20 + 1]
from_peak = np.hypot(XX - PX, ZZ - PZ)
base = 25 * np.logaddexp(base / 25, (PEAK - 10 - 0.85 * from_peak) / 25)  # the new mountain: rises out of the old land without an edge


def distance(points):
    d = np.full(XX.shape, 1e9)
    for q in points:
        d = np.minimum(d, (XX - q[0]) ** 2 + (ZZ - q[1]) ** 2)
    return np.sqrt(d)


from_trail = distance(tc)
from_road = np.minimum(distance(c[::2]), from_trail)
from_highway = distance([q[[0, 2]] for q in highway if not -1900 < q[2] < -1180])  # over the tunnel the hill may grow
# how far the hill stands above (+) or below (-) the road's middle: walls and drops come and go
cut = 1.2 + 1.6 * np.sin(s / 47) + 1.3 * np.sin(s / 91 + 1)
cut *= np.clip((np.minimum(s, length - s) - 60) / 60, 0, 1) * np.clip((np.abs(s - s[top]) - 40) / 60, 0, 1) * np.clip((np.abs(s - s[fork]) - 25) / 40, 0, 1)
use = np.minimum(s, length - s) > 35
tcut = (1.0 + 1.3 * np.sin(ts / 31) + 0.9 * np.sin(ts / 53 + 1)) * np.clip((ts - 120) / 40, 0, 1) * np.clip((ts[-1] - ts - 45) / 40, 0, 1)


def cubic(x, z):
    """Node numbers and Catmull-Rom weights, as mountain.gd _carve() reads the heights."""
    gx, gz = (np.asarray(x) - X0) / CELL, (np.asarray(z) - Z0) / CELL
    i, j = np.clip(gx.astype(int), 1, nx - 3), np.clip(gz.astype(int), 1, nz - 3)
    def cr(t): return [-0.5 * t + t * t - 0.5 * t ** 3, 1 - 2.5 * t * t + 1.5 * t ** 3, 0.5 * t + 2 * t * t - 1.5 * t ** 3, -0.5 * t * t + 0.5 * t ** 3]
    wx, wz = cr(gx - i), cr(gz - j)
    return [((j + b - 1) * nx + i + a - 1, wx[a] * wz[b]) for b in range(4) for a in range(4)]


def ground(h, x, z):
    return sum(w * h.ravel()[k] for k, w in cubic(x, z))


stations = cubic(*np.r_[c[use], tc[6:]].T)
pull = 0.002 + 0.05 * np.clip((from_road - 90) / 120, 0, 1) ** 2 + np.clip((from_road - 200) / 100, 0, 1) ** 2
border = np.minimum(np.minimum(XX - X0, X1 - XX), np.minimum(ZZ - Z0, Z1 - ZZ))
pull += 3 * np.clip(1 - border / 40, 0, 1) + 3 * np.clip((72 - from_highway) / 20, 0, 1)
target = base.copy()
f = c[top + 4] - c[top - 4]
f /= np.hypot(*f)
left = np.array([f[1], -f[0]])
rock = c[top] + left * 66                            # beside the road, higher than anything else around
from_rock = np.hypot(XX - rock[0], ZZ - rock[1])
m = from_rock < 34
pull[m] += 2
target[m] = TOP + 60 - from_rock[m] * 0.95
m = from_peak < ROUND + 2
pull[m] += 20
target[m] = PEAK - 0.6
along = (XX - c[top][0]) * f[0] + (ZZ - c[top][1]) * f[1]
right = -((XX - c[top][0]) * left[0] + (ZZ - c[top][1]) * left[1])
m = (np.abs(along) < 42) & (right > 0) & (right < 24)  # the car park
pull[m] += 2
target[m] = TOP


def bend(h):
    r = np.zeros_like(h)
    r[1:-1, :] += h[:-2, :] - 2 * h[1:-1, :] + h[2:, :]
    r[:, 1:-1] += h[:, :-2] - 2 * h[:, 1:-1] + h[:, 2:]
    return r


def bend_t(t):
    h = np.zeros_like(t)
    a = np.zeros_like(t); a[1:-1, :] = t[1:-1, :]
    h[:-2, :] += a[1:-1, :]; h[1:-1, :] -= 2 * a[1:-1, :]; h[2:, :] += a[1:-1, :]
    a = np.zeros_like(t); a[:, 1:-1] = t[:, 1:-1]
    h[:, :-2] += a[:, 1:-1]; h[:, 1:-1] -= 2 * a[:, 1:-1]; h[:, 2:] += a[:, 1:-1]
    return h


def stretch(h):
    r = np.zeros_like(h)
    a = h[1:] - h[:-1]; r[1:] += a; r[:-1] -= a
    a = h[:, 1:] - h[:, :-1]; r[:, 1:] += a; r[:, :-1] -= a
    return r


def spread(v):
    r = np.zeros(nx * nz)
    for k, w in stations:
        np.add.at(r, k, w * v)
    return r.reshape(nz, nx)


def solve(h):
    def apply(h): return bend_t(bend(h)) + 0.25 * stretch(h) + 4 * spread(sum(w * h.ravel()[k] for k, w in stations)) + pull * h
    b = 4 * spread(np.r_[(y + cut)[use], (ty + tcut)[6:]]) + pull * target
    r = b - apply(h)
    p, rs, stop = r.copy(), (r * r).sum(), (b * b).sum() * 1e-14
    while rs > stop:                                 # conjugate gradients
        ap = apply(p)
        a = rs / (p * ap).sum()
        h, r = h + a * p, r - a * ap
        rn = (r * r).sum()
        p, rs = r + rn / rs * p, rn
    return h


h = base.copy()
for _ in range(5):                                   # press down what still stands above the top
    h = solve(h)
    h[from_peak < 60] = np.minimum(h[from_peak < 60], PEAK - 0.6)
    over = (h > TOP - 9) & (from_rock > 75) & (np.abs(along) > 60) & (from_trail > 60) & (from_peak > 200)
    pull[over] += 0.05
    target[over] = TOP - 16


def noise(cell, seed):
    r = np.random.default_rng(seed).random((400, 400))
    u, v = XX / cell + 100, ZZ / cell + 300
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    a, b = u - i, v - j
    a, b = a * a * (3 - 2 * a), b * b * (3 - 2 * b)
    i, j = i % 399, j % 399
    return (r[j, i] * (1 - a) + r[j, i + 1] * a) * (1 - b) + (r[j + 1, i] * (1 - a) + r[j + 1, i + 1] * a) * b


crag = sum(k * (1 - np.abs(2 * noise(size, seed) - 1) * 2) for k, size, seed in [(1.0, 130, 1), (0.55, 62, 2), (0.3, 33, 3)])
h += crag * 13 * np.clip((from_road - 24) / 70, 0, 1) * np.clip((h - 60) / 90, 0, 1) * np.clip(border / 60, 0, 1) * np.clip((from_highway - 90) / 60, 0, 1)
u = np.clip((from_highway - 45) / 30, 0, 1)          # beside the highway the ground stays as it was made for it
h = base + (h - base) * u * u * (3 - 2 * u)


# ---------------- Out ----------------
def table(v, per, fmt):
    return ',\n\t\t'.join(','.join(fmt % x for x in v[i:i + per]) for i in range(0, len(v), per))


open(os.path.join(HERE, '..', 'scripts', 'mountain_data.gd'), 'w').write('''# The mountain road and the ground under it, made by tools/make_mountain.py: change it there, not here.
const TOP := %d # road point at the top
const FORK := %d # ...and where the trail to the peak leaves it
# centreline (x, z, height) every %d m, from the highway north of the mountains to the highway south of them
static func road() -> PackedFloat32Array:
	return PackedFloat32Array([%s])
# the trail, from there to the middle of the turning place on the peak
static func trail() -> PackedFloat32Array:
	return PackedFloat32Array([%s])
# ground heights every 20 m, %d x %d from (%d, %d), row by row from the north
const BOX := Rect2i(%d, %d, %d, %d) # its cells on main.GRID
static func hills() -> PackedFloat32Array:
	return PackedFloat32Array([%s])
''' % (top, fork, STEP, table(np.c_[c, y].ravel(), 30, '%.2f'), table(np.c_[tc, ty].ravel(), 30, '%.2f'), nx, nz, X0, Z0, (X0 + 1500) // 20, (Z0 + 4500) // 20, nx, nz, table(h.ravel(), 40, '%.1f')))

slope = np.abs(np.gradient(y, STEP))
print('road %.0f m, top at %.0f m, steepest %.1f %%, up %.1f %%, down %.1f %% on average, tightest radius %.1f m'
      % (length, s[top], slope.max() * 100, (TOP - n0[1]) / s[top] * 100, (TOP - n1[1]) / (length - s[top]) * 100, 1 / curve.max()))
legs = min(np.where(np.abs(s - s[i]) > 90, np.hypot(*(c - c[i]).T), 1e9).min() for i in range(0, len(c), 4))
t = np.gradient(c, axis=0)
t /= np.hypot(*t.T)[:, None]
side = np.c_[t[:, 1], -t[:, 0]] * 14
a, b = ground(h, *(c + side).T) - y, ground(h, *(c - side).T) - y
hi = np.unravel_index(h.argmax(), h.shape)
print('legs at least %.0f m apart; 14 m beside the road the ground is %.0f m higher to %.0f m lower; highest ground %.0f m at (%d, %d)'
      % (legs, np.maximum(a, b).max(), -np.minimum(a, b).min(), h.max(), xs[hi[1]], zs[hi[0]]))
tslope = np.gradient(ty, STEP)
tlegs = min([np.where(np.abs(ts - ts[i]) > 75, np.hypot(*(tc - tc[i]).T), 1e9).min() for i in range(len(tc))]
            + [np.hypot(*(c - q).T).min() for q in tc[ts > 45]])
print('trail %.0f m from road point %d (%.0f m high), %.1f %% on average, steepest %.1f %%, tightest radius %.1f m, legs at least %.0f m apart'
      % (ts[-1], fork, y[fork], (PEAK - y[fork]) / ts[-1] * 100, tslope.max() * 100, 1 / tcurve.max(), tlegs))
away = (from_road > 25) & (from_peak < 330)
gz, gx = np.gradient(h, CELL)
print('the new mountain: steepest %.0f deg, half of it above %.0f deg' % tuple(np.degrees(np.arctan(np.percentile(np.hypot(gx, gz)[away], [100, 50])))))

if len(sys.argv) > 1:
    from PIL import Image, ImageDraw
    gz, gx = np.gradient(h, CELL)
    light = np.clip((0.5 * gx + 0.7 + 0.5 * gz) / np.sqrt(gx ** 2 + gz ** 2 + 1), 0, 1)[..., None]
    snow = np.clip((h - 30) / 300, 0, 1)[..., None]
    img = (np.array([90, 140, 70]) * (1 - snow) + np.array([225, 225, 230]) * snow) * (0.35 + 0.75 * light)
    img = Image.fromarray(img.clip(0, 255).astype(np.uint8)).resize((nx * 16, nz * 16), Image.BICUBIC)
    draw = ImageDraw.Draw(img)
    for line, colour in ((c, (30, 30, 40)), (tc, (150, 80, 20)), (highway[:, [0, 2]], (200, 40, 40))):
        draw.line([((q[0] - X0) * 0.8, (q[1] - Z0) * 0.8) for q in line], fill=colour, width=6)
    img.save(sys.argv[1])

assert slope.max() < 0.17 and 1 / curve.max() > 16 and legs > 42, 'too steep, too tight or too close'
assert tslope.max() < 0.2 and 1 / tcurve.max() > 15 and tlegs > 33 and h.max() < PEAK + 1, 'the trail is too steep, too tight, too close or not the highest'
