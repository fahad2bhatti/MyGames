#!/usr/bin/env python3
"""The northern road: a highway from the city, three mountains, each starting where the last one ends, a long highway down to
the edge of the desert, and the land around it all.

    python3 tools/make_north.py [picture.png]        needs numpy (and Pillow for the picture)

Change MOUNTAINS to move things. Writes assets/north_land.bin (ground heights) and scripts/north_data.gd (road, river, places).
x: across, z: the way north is -z, metres. All of this is worked out round 0, 0 and moved to its place in the world (SHIFT) when it is
written.
"""
import math, os, sys
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
STEP = 3.0                 # m between the road's points
CELL = 5.0                 # m between ground heights
WIDE = 1100.0              # the land reaches from -WIDE to WIDE
START = 40.0               # height of the first valley
SLOPE = 0.078              # wanted climb
RADIUS = 24.0              # of a hairpin
# foot: valley road before the climb, m; top: height of the pass; end: height of the next valley; legs: [half width, distance between legs] up, down
MOUNTAINS = [
    dict(name='CHEENAR PASS', foot=700, top=255, end=115, up=(300, 84), down=(270, 80), at=-60, seed=3),   # green: long easy legs
    dict(name='SHEESHA PASS', foot=1000, top=390, end=215, up=(215, 74), down=(240, 76), at=110, seed=8),  # rock: a long run by the lake, then narrow and tight
    dict(name='BARFANI TOP', foot=600, top=545, end=250, up=(400, 104), down=(370, 100), at=-40, seed=5),  # snow: wide sweeps
]


SOUTH = 3600.0             # m of highway from the city to the first valley (it runs at z > 0, the mountains at z < 0)
NORTH = 8750.0             # ...and from the last valley to the desert
SAND = 92.0                # height of the road where the desert begins
WIDER = 4.0                # m that a highway is wider on each side than the mountain road
SHIFT = np.array([-105.0, -8000.0])  # x, z: the road then starts straight before the northern gate of the city
BORDER = -4500.0           # z in the world where this land ends and that of the city begins
HOME = np.array([          # the city's northern row of ground heights, every 20 m from x = -1500 in the world (_new_land() in scripts/city.gd)
    279.1, 282.2, 304.3, 300.9, 267.0, 243.6, 241.6, 242.4, 230.5, 208.8, 205.4, 206.9, 197.2, 183.1, 167.6, 165.3, 175.3, 191.1, 227.9, 263.7, 260.7,
    241.7, 208.3, 172.1, 162.5, 156.2, 145.9, 136.7, 119.1, 108.8, 116.1, 119.6, 131.9, 168.5, 194.9, 210.7, 236.0, 267.6, 299.1, 314.0, 288.8, 257.4,
    241.7, 224.3, 210.3, 207.4, 222.1, 238.1, 241.4, 220.4, 188.0, 175.1, 185.4, 173.5, 133.6, 97.6, 67.3, 47.3, 55.4, 67.3, 62.6, 57.9, 55.5, 57.7,
    57.3, 62.0, 82.4, 108.6, 135.9, 166.7, 200.4, 219.4, 243.1, 287.1, 313.6, 326.9, 346.4, 351.3, 348.2, 341.1, 324.3, 312.2, 304.7, 296.3, 273.7,
    238.9, 222.9, 223.8, 210.5, 210.4, 222.3, 208.3, 171.4, 140.4, 128.2, 121.7, 124.3, 139.9, 161.0, 189.1, 208.7, 206.8, 203.4, 210.7, 225.7, 231.6,
    231.3, 242.9, 263.9, 271.6, 255.5, 243.0, 244.5, 252.3, 262.5, 255.2, 240.0, 250.9, 261.7, 253.0, 241.4, 234.1, 237.3, 236.8, 217.4, 207.6, 213.6,
    230.8, 252.4, 268.9, 277.3, 268.5, 291.0, 340.0, 374.8, 377.2, 360.8, 346.2, 338.8, 342.4, 352.0, 357.1, 332.5, 290.6, 263.6, 241.9, 223.8, 219.4,
    236.6, 265.3, 272.1])
JOIN = np.array([-85.0, -24982.2])  # x, z in the world: where the way into the desert meets the desert's ring (scripts/desert.gd, AT)...
JOIN_Y = 14.24             # ...and the height of the ring there
EDGE = np.array([          # the desert's southern row of ground heights, every 10 m from x = -1210 in the world; it begins where this land ends
    29.51, 29.35, 29.21, 29.05, 28.86, 28.67, 28.50, 28.43, 28.45, 28.44, 28.41, 28.35, 28.34, 28.35, 28.30, 28.22, 28.15, 28.12, 28.13, 28.14, 28.11,
    28.00, 27.82, 27.64, 27.54, 27.55, 27.65, 27.70, 27.76, 27.86, 28.03, 28.33, 28.83, 29.62, 30.78, 32.31, 34.13, 36.07, 37.89, 39.34, 40.26, 40.53,
    40.64, 40.71, 40.76, 40.71, 40.50, 40.14, 39.75, 39.32, 38.80, 38.17, 37.38, 36.39, 35.23, 34.00, 32.79, 31.67, 30.65, 29.76, 29.05, 28.53, 28.17,
    27.96, 27.79, 27.65, 27.68, 27.85, 28.20, 28.65, 29.22, 29.90, 30.65, 31.38, 32.00, 32.49, 32.95, 33.34, 33.67, 33.96, 34.27, 34.61, 34.90, 35.15,
    35.39, 35.69, 36.05, 36.39, 36.68, 36.93, 37.15, 37.35, 37.47, 37.53, 37.59, 37.67, 37.78, 37.94, 38.14, 38.34, 38.50, 38.48, 38.19, 37.55, 36.64,
    35.65, 34.76, 34.03, 33.40, 32.91, 32.74, 32.84, 33.09, 33.36, 33.46, 33.29, 32.73, 31.82, 30.75, 29.74, 28.78, 27.93, 27.28, 26.90, 26.70, 26.55,
    26.33, 26.10, 25.95, 25.81, 25.68, 25.55, 25.44, 25.40, 25.36, 25.33, 25.31, 25.40, 25.67, 26.12, 26.73, 27.45, 28.32, 29.23, 30.09, 30.90, 31.71,
    32.46, 33.07, 33.49, 33.83, 34.19, 34.52, 34.72, 34.33, 33.38, 32.13, 30.79, 29.60, 28.63, 27.96, 27.50, 27.29, 27.23, 27.21, 27.14, 27.03, 26.98,
    27.01, 27.23, 27.49, 27.77, 28.10, 28.53, 29.05, 29.63, 30.21, 30.77, 31.33, 31.82, 32.19, 32.51, 32.85, 33.25, 33.66, 34.06, 34.43, 34.75, 34.95,
    35.01, 34.91, 34.67, 34.30, 33.86, 33.43, 33.04, 32.72, 32.50, 32.40, 32.36, 32.33, 32.25, 32.19, 32.17, 32.20, 32.25, 32.25, 32.22, 32.19, 32.18,
    32.20, 32.27, 32.37, 32.46, 32.50, 32.55, 32.68, 32.92, 33.23, 33.58, 33.98, 34.41])
BAY = 24.0                 # ...and the forecourt of a petrol station, on its side of the road
STATIONS = [(0, 0.45, -1), (1, 0.16, -1), (1, 0.52, 1), (1, 0.86, -1)]  # highway, share of its length, side (1: left on the way north)


def step01(a, b, x):
    k = np.clip((x - a) / (b - a), 0, 1)
    return k * k * (3 - 2 * k)


# ---------------- The road ----------------
def layout():
    """Bends [x, z, radius], and marks [bend number, height]: between two marks the road climbs evenly."""
    p, marks = [(-120.0, SOUTH, 0.0)], [(0, START)]
    rnd = np.random.default_rng(1)
    n = 5
    for k in range(1, n):                            # long bends
        p.append((-60 + (150 + 60 * rnd.random()) * (-1) ** k, SOUTH * (1 - k / n), 430.0))
    p.append((0.0, 0.0, 160.0))
    marks.append((len(p) - 1, START))
    z = -60.0
    x, low = 0.0, START
    for m in MOUNTAINS:
        rnd = np.random.default_rng(m['seed'])
        n = max(2, round(m['foot'] / 210))
        for k in range(n):                           # winding along the river
            z -= m['foot'] / n
            x = m['at'] * (k + 1) / n + (70 + 35 * rnd.random()) * (-1) ** k
            p.append((x, z, 95.0))
        marks.append((len(p) - 1, low))
        for way, rise in (('up', m['top'] - low), ('down', m['top'] - m['end'])):
            half, gap = m[way]
            legs = max(3, round(rise / (SLOPE * (2 * half + gap * 0.6))))
            side = 1 if x < m['at'] else -1
            z -= 115
            for k in range(legs):
                reach = half * (0.82 + 0.3 * rnd.random())
                x = m['at'] + side * reach
                tilt = 14 * rnd.random()
                p.append((x, z - tilt, RADIUS))
                p.append((x + side * 6, z - gap - tilt, RADIUS))
                z -= gap
                side = -side
            z -= 60
            x = m['at'] + side * 60
            if way == 'up':                          # over the pass
                p.append((x, z - 70, 55.0))
                marks.append((len(p) - 1, m['top']))
                z -= 260
                x = m['at'] + side * 20
                p.append((x, z, 55.0))
            else:
                p.append((x, z - 70, 55.0))
                marks.append((len(p) - 1, m['end']))
                z -= 130
        low = m['end']
    p.append((x * 0.3, z - 260, 300.0))
    marks.append((len(p) - 1, low))
    x, z, n = x * 0.3, z - 260, 11
    for k in range(1, n):
        p.append((x * (1 - k / n) + (190 + 90 * rnd.random()) * (-1) ** k, z - NORTH * k / n, 480.0))
    p.append((60.0, z - NORTH, 0.0))
    marks.append((len(p) - 1, SAND))
    return p, marks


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
        assert gap >= 0, 'bends overlap before corner %d %s by %.1f m' % (i, corners[i], -gap)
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


def warp(q):
    """Bends the whole plan, so that legs above each other follow the same spurs and gullies and keep their distance."""
    x, z = q[:, 0], q[:, 1]
    calm = 1 - (1 - step01(120, -120, z)) - (1 - step01(LAST - 250, LAST, z))  # not on the highways
    z2 = z + calm * (46 * np.sin(x / 118 + z / 900) + 17 * np.sin(x / 47 + z / 520 + 1))
    return np.c_[x + calm * (48 * np.sin(z / 210 + 0.5) + 20 * np.sin(z / 95)), z2]


corners, marks = layout()
LAST = corners[marks[-2][0]][1]                      # z where the long highway begins
raw = centreline(corners)
bends = warp(np.array([q[:2] for q in corners]))
raw = warp(raw)
c, s = resample(np.c_[smooth(raw[:, 0], 9), smooth(raw[:, 1], 9)], 1.0)
k0 = np.abs(np.gradient(heading(c)))
near = np.array([k0[max(0, i - 55):i + 56].max() for i in range(len(k0))])
sway = smooth(np.clip((1 / 34 - near) / (1 / 34 - 1 / 70), 0, 1), 81) * step01(40, -120, c[:, 1]) * step01(LAST - 120, LAST + 40, c[:, 1])
c[:, 1] += sway * (9 * np.sin(c[:, 0] / 41 + 0.6) + 6 * np.sin(c[:, 0] / 23 + 2.1))  # spurs and gullies: every leg of a face swings alike
for _ in range(400):                                 # open up what the warp made too tight
    k0 = np.abs(np.gradient(heading(c)))
    tight = smooth(np.where(k0 > 1 / 21, 1.0, 0.0), 41) > 0
    if not tight.any():
        break
    f = smooth(tight.astype(float), 31)[:, None]
    c = c * (1 - f) + np.c_[smooth(c[:, 0], 21), smooth(c[:, 1], 21)] * f
    c, s = resample(c, 1.0)
c, s = resample(c, STEP)
length = s[-1]
curve = np.abs(np.gradient(heading(c))) / STEP
at = [0]                                             # marks as road points
for k, _ in marks[1:]:
    q = bends[k]
    d = np.hypot(*(c - q).T)
    d[:at[-1]] = 1e9
    at.append(int(np.argmin(d)))
y = np.zeros(len(s))
ease = 1 - 0.4 * smooth(np.clip(curve * 20, 0, 1), 15)
for (a, b), (ya, yb) in zip(zip(at, at[1:]), zip([m[1] for m in marks], [m[1] for m in marks][1:])):
    w = ease[a:b + 1] * np.clip(np.minimum(s[a:b + 1] - s[a], s[b] - s[a:b + 1]) / 70, 0.02, 1)
    y[a:b + 1] = ya + (yb - ya) * np.r_[0, np.cumsum((w[1:] + w[:-1]) / 2)] / ((w[1:] + w[:-1]) / 2).sum()
flat = [i for i, (m0, m1) in enumerate(zip(marks, marks[1:])) if m0[1] == m1[1]]
for i in flat:                                       # valley roads roll a little
    a, b = at[i], at[i + 1]
    swell, long = (5.5, 150) if i == flat[0] else (2.5, 55)
    y[a:b + 1] += swell * np.sin((s[a:b + 1] - s[a]) / long) * np.clip(np.minimum(s[a:b + 1] - s[a], s[b] - s[a:b + 1]) / 80, 0, 1)
a, b = at[-2], at[-1]                                # the long highway falls evenly, over long swells
y[a:b + 1] += 7 * np.sin((s[a:b + 1] - s[a]) / 210) * np.clip(np.minimum(s[a:b + 1] - s[a], s[b] - s[a:b + 1]) / 200, 0, 1)
y = smooth(y, 15)
ways = [(0, at[1]), (at[-2], at[-1])]                # the highways, as road points
n = np.arange(len(c))
wider = WIDER * np.maximum(step01(ways[0][1], ways[0][1] - 60, n), step01(ways[1][0], ways[1][0] + 60, n))
stations = [(int(ways[w][0] + share * (ways[w][1] - ways[w][0])), side) for w, share, side in STATIONS]
for i, _ in stations:                                # level at a petrol station; the rest of its highway makes up for it
    a, b = next(w for w in ways if w[0] <= i <= w[1])
    level = step01(48, 24, np.abs(n[a:b] - i))
    rest = np.prod([1 - step01(48, 24, np.abs(n[a:b] - k)) for k, _ in stations], axis=0) * step01(0, 60, np.minimum(n[a:b] - a, b - n[a:b]))
    g = np.diff(y[a:b + 1])
    y[a + 1:b] += np.cumsum(rest * (g * level).sum() / rest.sum() - g * level)[:-1]
flat = [i for i in flat if i > 0]                    # from here on: the valleys

# ---------------- The land ----------------
Z0 = math.floor((c[:, 1].min() - 350) / 40) * 40.0
Z1 = SOUTH + 360.0
COARSE = 10.0
nx, nz = int(2 * WIDE / COARSE) + 1, int((Z1 - Z0) / COARSE) + 1
XX, ZZ = np.meshgrid(-WIDE + np.arange(nx) * COARSE, Z0 + np.arange(nz) * COARSE)


def distance(points, X, Z, reach=1e9):
    """To the nearest of the points, and which one that is. Works in strips, so far strips never look at far points."""
    best, who = np.full(X.shape, 1e9), np.zeros(X.shape, int)
    for r0 in range(0, X.shape[0], 16):
        zs = Z[r0:r0 + 16]
        idx = np.where((points[:, 1] > zs.min() - reach) & (points[:, 1] < zs.max() + reach))[0]
        for part in np.array_split(idx, max(1, len(idx) // 128)):
            if len(part):
                d = (X[r0:r0 + 16, :, None] - points[part, 0]) ** 2 + (zs[:, :, None] - points[part, 1]) ** 2
                k = d.argmin(2)
                v = np.take_along_axis(d, k[..., None], 2)[..., 0]
                m = v < best[r0:r0 + 16]
                best[r0:r0 + 16][m] = v[m]
                who[r0:r0 + 16][m] = part[k][m]
    return np.sqrt(best), who


def noise(cell, seed, X, Z):
    """Smooth random hills, 0 to 1: slopes chosen at the corners of a grid that is turned differently for every seed."""
    r = np.random.default_rng(seed).random((256, 256)) * math.tau
    c, s = math.cos(seed * 1.3 + 0.4), math.sin(seed * 1.3 + 0.4)
    u, v = (X * c - Z * s) / cell + 1000, (X * s + Z * c) / cell + 1000
    i, j = np.floor(u).astype(int), np.floor(v).astype(int)
    a, b = u - i, v - j
    dot = lambda di, dj: np.cos(r[(j + dj) % 256, (i + di) % 256]) * (a - di) + np.sin(r[(j + dj) % 256, (i + di) % 256]) * (b - dj)
    p, q = a ** 3 * (a * (a * 6 - 15) + 10), b ** 3 * (b * (b * 6 - 15) + 10)
    n = (dot(0, 0) * (1 - p) + dot(1, 0) * p) * (1 - q) + (dot(0, 1) * (1 - p) + dot(1, 1) * p) * q
    return np.clip(0.5 + n * 0.75, 0, 1)


def fill(known, value):
    """A smooth surface through the known cells: first from coarser and coarser averages, then relaxed."""
    w, v = [known.astype(float)], [np.where(known, value, 0.0)]
    while min(w[-1].shape) > 2:
        a = np.pad(w[-1], ((0, w[-1].shape[0] % 2), (0, w[-1].shape[1] % 2)))
        b = np.pad(v[-1], ((0, v[-1].shape[0] % 2), (0, v[-1].shape[1] % 2)))
        q = lambda t: t[::2, ::2] + t[1::2, ::2] + t[::2, 1::2] + t[1::2, 1::2]
        tot = q(a)
        val = np.where(tot > 0, q(b) / np.maximum(tot, 1e-9), 0)
        w.append(np.minimum(tot, 1)); v.append(val * w[-1])
    out = v[-1] / np.maximum(w[-1], 1e-9)
    for lw, lv in zip(w[-2::-1], v[-2::-1]):
        up = np.repeat(np.repeat(out, 2, 0), 2, 1)[:lw.shape[0], :lw.shape[1]]
        mean = lv / np.maximum(lw, 1e-9)
        out = np.where(lw >= 1, mean, lw * mean + (1 - lw) * up)
        for _ in range(60):
            e = np.pad(out, 1, mode='edge')
            avg = (e[:-2, 1:-1] + e[2:, 1:-1] + e[1:-1, :-2] + e[1:-1, 2:]) / 4
            out = np.where(lw >= 1, mean, avg)
    return out


from_road, who = distance(c[::2], XX, ZZ)
known = from_road < COARSE * 0.75
value = y[::2][who].copy()
# the river runs beside the valley roads, on the side away from the next climb, and leaves the map to the west
rivers = []
for i in flat:
    a, b = at[i], at[i + 1]
    if b - a < 40:
        continue
    t = np.arange(a, b, 4)
    f = np.gradient(c, axis=0)[t]
    f /= np.hypot(*f.T)[:, None]
    mid = np.array([smooth(c[:, 0], 121)[t], c[t, 1]]).T
    line = mid + np.array([-150.0, 0])
    line = np.r_[[[-WIDE, line[0, 1] + 60]], line, [[-WIDE, line[-1, 1] - 60]]]
    line, _ = resample(np.c_[line[:, 0], line[:, 1]], 5.0)
    line[:, 0], line[:, 1] = smooth(line[:, 0], 61), smooth(line[:, 1], 61)
    rivers.append((line, np.full(len(line), y[a:b].min() - 11.0)))
from_river = np.full(XX.shape, 1e9)
water = np.zeros(XX.shape)
for line, h in rivers:
    d, k = distance(line, XX, ZZ)
    m = d < from_river
    from_river[m], water[m] = d[m], h[k][m]
wet = (from_river < 14) & (from_road > 45)
known |= wet
value[wet] = water[wet] - 2.5
rim = (np.abs(XX) > WIDE - 15) | (ZZ < Z0 + 15) | (ZZ > Z1 - 15)
wild = np.minimum(1 - 0.86 * step01(-150, 2200, ZZ), 1 - 0.88 * step01(LAST - 900, LAST - 5600, ZZ))  # hills by the city, dunes by the desert
climb = np.interp(-ZZ, -c[::-1, 1][::-1], np.maximum.accumulate(y) * 0 + y)  # height of the road at about this z
peaks = 170 + 300 * noise(420, 21, XX, ZZ) + 150 * noise(190, 22, XX, ZZ)
rim &= from_river > 60
known |= rim
value[rim] = (climb + peaks * wild)[rim]
h = fill(known, value)
crag = sum(k * (1 - np.abs(2 * noise(size, seed, XX, ZZ) - 1) * 2.4) for k, size, seed in [(1.0, 230, 1), (0.5, 110, 2), (0.25, 52, 3)])
far = np.clip((from_road - 35) / 260, 0, 1) * np.clip((from_river - 25) / 120, 0, 1)
h += wild * far * (60 * crag + 90 * np.clip((from_road - 150) / 400, 0, 1))

sandy = 1 - step01(LAST - 6600, LAST - 4200, ZZ)     # dunes, steep on one side
u = (XX * 0.8 + ZZ * 0.6) / 170 + 2.2 * noise(420, 61, XX, ZZ)
u -= np.floor(u)
h += sandy * np.clip((from_road - 30) / 130, 0, 1) * np.where(u < 0.72, u / 0.72, (1 - u) / 0.28) ** 1.3 * 17 * noise(260, 62, XX, ZZ)
MOUTH = 34                                           # road point where the tunnel from the city ends: a hill stands over it
h += 46 * step01(c[MOUTH, 1] - 25, c[MOUTH, 1] + 60, ZZ) * step01(520, 200, np.abs(XX - c[MOUTH, 0]))

# to 5 m, then the road's bed is cut into it
fx, fz = int(2 * WIDE / CELL) + 1, int((Z1 - Z0) / CELL) + 1
X, Z = np.meshgrid(-WIDE + np.arange(fx) * CELL, Z0 + np.arange(fz) * CELL)
for _ in range(1):
    a = np.empty((fz, nx)); a[::2] = h; a[1::2] = (h[:-1] + h[1:]) / 2
    H = np.empty((fz, fx)); H[:, ::2] = a; H[:, 1::2] = (a[:, :-1] + a[:, 1:]) / 2
d5, w5 = distance(c, X, Z, 90)
way = np.gradient(c, axis=0)
way /= np.hypot(*way.T)[:, None]
left = (X - c[w5, 0]) * way[w5, 1] - (Z - c[w5, 1]) * way[w5, 0]
bay = np.zeros((2, len(c)))                          # left, right
for i, side in stations:
    bay[int(side < 0)] = np.maximum(bay[int(side < 0)], BAY * step01(46, 18, np.abs(n - i)))
d5 = np.maximum(d5 - wider[w5] - np.where(left > 0, bay[0][w5], bay[1][w5]), 0)
small = (noise(24, 5, X, Z) - 0.5) * 5 + (noise(11, 6, X, Z) - 0.5) * 2
H += small * np.clip((d5 - 14) / 30, 0, 1)
t = np.clip((d5 - 11.5) / 13, 0, 1)
t = t * t * (3 - 2 * t)
# the lake: the second valley's river, widened
line, level = rivers[1]
mid = line[np.argmin(np.abs(line[:, 1] - (c[at[flat[1]], 1] + c[at[flat[1] + 1], 1]) / 2 + 0 * line[:, 0]) + (line[:, 0] < -WIDE / 3) * 1e6)]
LAKE = (mid[0] - 40, mid[1], 105.0, 190.0)
r5 = np.hypot((X - LAKE[0]) / LAKE[2], (Z - LAKE[1]) / LAKE[3])
r5 += (noise(70, 41, X, Z) - 0.5) * 0.3
m = np.clip((1.35 - r5) / 0.35, 0, 1) * np.clip((d5 - 14) / 20, 0, 1)
H = H * (1 - m) + np.minimum(H, level[0] + np.clip((r5 - 1) * 60, -5, 9)) * m

# waterfalls: where the road runs straight below a slope with nothing else near, a cliff is cut and a basin at its foot
turn = np.abs(np.gradient(heading(c)))
FALLS = []


def cliffs(a, b, count):
    found = []
    for i in range(a + 90, b - 20, 4):
        if turn[i - 8:i + 9].max() > 0.05:                # radians per point: a radius of 60 m
            continue
        f = c[i + 1] - c[i - 1]
        f /= np.hypot(*f)
        for side in (1, -1):                              # 1: left of the way north, as north.gd counts
            o = np.array([f[1], -f[0]]) * side
            q = c - c[i]
            u, v = q @ f, q @ o
            if ((np.abs(u) < 45) & (v > 11) & (v < 95)).any():
                continue
            e = c[i] + o * 58
            if np.abs(e[0]) > WIDE - 330:
                continue
            up = H[int((e[1] - Z0) / CELL), int((e[0] + WIDE) / CELL)] - y[i]
            found.append((up, i, side))
    for up, i, side in sorted(found, reverse=True):
        if all(abs(i - g[0]) > 250 for g in FALLS) and count:
            FALLS.append((i, side, float(np.clip(up * 0.9, 20, 38))))
            count -= 1


for k, count in ((0, 2), (1, 1), (2, 2)):
    cliffs(at[flat[k]], at[flat[k + 1]], count)
for i, side, tall in FALLS:
    f = c[i + 1] - c[i - 1]
    f /= np.hypot(*f)
    o = np.array([f[1], -f[0]]) * side
    u, v = (X - c[i, 0]) * f[0] + (Z - c[i, 1]) * f[1], (X - c[i, 0]) * o[0] + (Z - c[i, 1]) * o[1]
    ragged = (noise(17, 50 + i, X, Z) - 0.5)
    m = np.clip((38 + 14 * ragged - np.abs(u)) / 16, 0, 1) * np.clip((v - 11.5) / 4, 0, 1) * np.clip((105 - v) / 40, 0, 1)
    wall = 24 + 0.012 * u * u + 7 * ragged                # a bay in the rock, the water in its middle
    want = np.where(v < wall, y[i] - 1.7 + np.clip((np.abs(u) - 9) / 9, 0, 1) * 1.6, np.maximum(y[i] + tall + 5 * ragged + 0.02 * np.abs(u) * 10, H * (np.abs(u) > 6)))
    H = H * (1 - m) + want * m

jj, ii = np.mgrid[0:fz, 0:fx]                        # the land falls away to its border, or its edge shows as a sheer wall
rim = np.clip(np.minimum(np.minimum(ii, fx - 1 - ii), fz - 1 - jj) * CELL / 280, 0, 1)
H = 16 + (H - 16) * (0.05 + 0.95 * rim * rim * (3 - 2 * rim))
edge = np.interp(X[0] + SHIFT[0], -1210 + 10 * np.arange(len(EDGE)), EDGE)
H = edge + (H - edge) * step01(0, 280, Z - Z0)       # in the north down to the desert's
home = np.interp(X[0] + SHIFT[0], -1500 + 20 * np.arange(len(HOME)), HOME)
H = home + (H - home) * step01(0, 420, BORDER - SHIFT[1] - Z)       # in the south up to the city's
H = np.where(d5 < 60, (y[w5] - 0.25) * (1 - t) + H * t, H)

# the way into the desert: from the end of the road over the border to the desert's ring; desert.gd makes its half of the bed the same way
aim = JOIN - SHIFT
f = (c[-1] - c[-3]) / np.hypot(*(c[-1] - c[-3]))
u = np.linspace(0, 1, 400)[:, None]                  # a bend that leaves in the road's direction and runs due north from the border on
bend = (1 - u) ** 3 * c[-1] + 3 * (1 - u) ** 2 * u * (c[-1] + f * 110) + 3 * (1 - u) * u * u * np.array([aim[0], Z0 + 170]) + u ** 3 * np.array([aim[0], Z0 + 60])
out, so = resample(np.r_[bend, [aim]], STEP)
ease = np.cumsum(np.clip(np.minimum(so, so[-1] - so) / 120, 0.02, 1))
out_y = y[-1] + (JOIN_Y - y[-1]) * (ease - ease[0]) / (ease[-1] - ease[0])
do, wo = distance(out, X, Z, 130)


def bed(h, d, road):                                 # 15 m of it are flat, then it runs out into the land, wider where it stands higher
    b = np.maximum(20, 2.5 * np.abs(road - h))
    return h + (road - 0.35 - h) * (1 - step01(15, 15 + b, d))


beyond = (Z < c[-1, 1]) & (do < 120)
H = np.where(beyond, bed(H, do, out_y[wo]), H)
H[0, 2:-1:2] = (H[0, 1:-2:2] + H[0, 3::2]) / 2       # the desert has a point every 10 m
print('into the desert: %.0f m, steepest %.1f %%, %.1f m at the border' % (so[-1], np.abs(np.gradient(out_y, STEP)).max() * 100, np.interp(-Z0, -out[:, 1], out_y)))

# ---------------- Check, write ----------------
grade = np.abs(np.gradient(y, STEP))
legs = min(np.where(np.abs(s - s[i]) > 130, np.hypot(*(c - c[i]).T), 1e9).min() for i in range(0, len(c), 4))
gz, gx = np.gradient(H, CELL)
steep = np.degrees(np.arctan(np.hypot(gx, gz)))
print('road %.1f km, steepest %.1f %%, tightest radius %.1f m, legs at least %.0f m apart' % (length / 1000, grade.max() * 100, 1 / curve.max(), legs))
for m, i in zip(MOUNTAINS, [k for k, q in enumerate(marks) if q[1] in [m['top'] for m in MOUNTAINS]]):
    print('  %s: %.1f km up to %d m, %.1f km down' % (m['name'], (s[at[i]] - s[at[i - 1]]) / 1000, y[at[i]], (s[at[i + 1]] - s[at[i]]) / 1000))
print('falls', [(i, side, round(tall, 1)) for i, side, tall in FALLS])
print('land %d x %d m, %d x %d heights, %.0f to %.0f m; beside the road (15-40 m) half is steeper than %.0f deg, worst tenth %.0f deg'
      % (2 * WIDE, Z1 - Z0, fx, fz, H.min(), H.max(), *np.percentile(steep[(d5 > 15) & (d5 < 40)], [50, 90])))
if len(sys.argv) > 1:
    from PIL import Image, ImageDraw
    light = np.clip((0.6 * gx + 0.7 + 0.4 * gz) / np.sqrt(gx ** 2 + gz ** 2 + 1), 0, 1)[..., None]
    zone = np.interp(Z, [c[at[i], 1] for i in range(len(at) - 1, -1, -1)], [marks_i for marks_i in np.linspace(3, 0, len(at))])
    tint = np.where((zone < 1)[..., None], [92, 132, 70], np.where((zone < 2)[..., None], [158, 136, 110], [225, 230, 238]))
    img = Image.fromarray((tint * (0.3 + 0.85 * light)).clip(0, 255).astype(np.uint8))
    draw = ImageDraw.Draw(img)
    to = lambda q: [((p[0] + WIDE) / CELL, (p[1] - Z0) / CELL) for p in q]
    for line, _ in rivers:
        draw.line(to(line), fill=(60, 150, 170), width=5)
    draw.line(to(c), fill=(20, 20, 25), width=3)
    for i, q in enumerate(at):
        u = to([c[q]])[0]
        draw.ellipse([u[0] - 5, u[1] - 5, u[0] + 5, u[1] + 5], fill=(230, 40, 40))
    img.save(sys.argv[1])

print('from the desert end: highway', ways, 'stations', stations)
assert grade.max() < 0.12 and 1 / curve.max() > 18 and legs > 34, 'too steep, too tight or too close'
H = H[:int((BORDER - SHIFT[1] - Z0) / CELL) + 1]      # the city's land begins here
fz = len(H)
c, out, LAKE = c + SHIFT, out + SHIFT, (LAKE[0] + SHIFT[0], LAKE[1] + SHIFT[1], *LAKE[2:])
rivers = [(line + SHIFT, h) for line, h in rivers]
TILE = 40                                            # cells along one side of a drawn square, TILE in north.gd; the southernmost row laps over the next
spans = [v for j in [min(j, fz - 1 - TILE) for j in range(0, fz - 1, TILE)] for i in range(0, fx - 1, TILE)
         for v in (H[j:j + TILE + 1, i:i + TILE + 1].min(), H[j:j + TILE + 1, i:i + TILE + 1].max())]
H.astype('<f4').tofile(os.path.join(HERE, '..', 'assets', 'north_land.bin'))


def table(v):
    return ',\n\t\t'.join(','.join('%.2f' % x for x in v[i:i + 30]) for i in range(0, len(v), 30))


passes = [at[i] for i, q in enumerate(marks) if q[1] in [m['top'] for m in MOUNTAINS]]
feet = [at[i] for i in flat]
open(os.path.join(HERE, '..', 'scripts', 'north_data.gd'), 'w').write('''# The northern road and its rivers, made by tools/make_north.py: change it there, not here.
const NAMES := [%s]
const PASSES := [%s] # road point at the top of each mountain
const FEET := [%s] # ...and where each valley begins; the last one is the end of the road
const FALLS := [%s] # waterfalls: road point, side (1: left), m from the road to the lip
const LAKE := Vector4(%.1f, %.1f, %.1f, %.1f) # x, z, half width, half length; its water is the second river's
const HIGHWAYS := [%s] # first and last point of each
const STATIONS := [%s] # petrol stations: road point, side (1: left)
const WIDER := %.1f # m that a highway is wider on each side
const BAY := %.1f # ...and a forecourt
const MOUTH := %d # road point where the tunnel from the city ends
const STEP := %.1f # m between the road's points
# ground heights in assets/north_land.bin: 32 bit floats, row by row from the north-west corner
const AT := Vector2(%.1f, %.1f)
const SIZE := Vector2i(%d, %d)
const CELL := %.1f
# lowest and highest ground of every square of 40 x 40 cells, in the same order
static func spans() -> PackedFloat32Array:
	return PackedFloat32Array([%s])
# x, z, height of the middle of the road, from south to north
static func road() -> PackedFloat32Array:
	return PackedFloat32Array([%s])
# the same for the way from the end of it to the desert's ring
static func out() -> PackedFloat32Array:
	return PackedFloat32Array([%s])
# the same for each river's water
static func rivers() -> Array[PackedFloat32Array]:
	return [%s]
''' % (', '.join('"%s"' % m['name'] for m in MOUNTAINS), ', '.join(map(str, passes)), ', '.join(map(str, feet)), ', '.join('Vector3(%d, %d, %.1f)' % g for g in FALLS), *LAKE, ', '.join('Vector2i(%d, %d)' % w for w in ways), ', '.join('Vector2i(%d, %d)' % g for g in stations), WIDER, BAY, MOUTH, STEP, -WIDE + SHIFT[0], Z0 + SHIFT[1], fx, fz, CELL, table(spans),
       table(np.c_[c, y].ravel()), table(np.c_[out, out_y].ravel()), ',\n\t\t'.join('PackedFloat32Array([%s])' % table(np.c_[l[::4], v[::4]].ravel()) for l, v in rivers)))
