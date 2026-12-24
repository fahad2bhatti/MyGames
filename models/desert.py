# The desert map.  blender -b --factory-startup -P models/desert.py [-- draft]
# Writes assets/desert.glb, assets/desert_{rock,sand,mask}.png and scripts/desert_data.gd. "draft" skips the occlusion bake.
# All sums are in game space (x east, y up, z south); to_blender() turns points for the export.
# Vertex colour = albedo x baked occlusion, UV = (rock, salt) on the ground and (m from the centreline, m along it) on the road.
import math
import os
import sys
import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, noise

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.dont_write_bytecode = True
import desert_town as town
ASSETS = os.path.join(HERE, "..", "assets")
DRAFT = "draft" in sys.argv
rng = np.random.default_rng(5)

STEP = 6.0       # m between road samples
CELL = 10.0      # m between ground points
HALF = 1500.0    # half width of the map
N = int(2 * HALF / CELL) + 1
BED = 0.25       # the ground lies this far below the asphalt
CANYON = (0.262, 0.468)  # share of the lap
RAIL = 11.0      # m from the centreline to where the canyon holds the car
POND = (-1078.0, 52.0, 60.0, 40.0)  # x, z, radii
SALT = (-225.0, -935.0, 780.0, 250.0)

SAND = np.array([0.66, 0.285, 0.095])
SAND_PALE = np.array([0.74, 0.42, 0.20])
RED = np.array([0.46, 0.135, 0.055])
CREAM = np.array([0.66, 0.36, 0.19])
SALT_COL = np.array([0.74, 0.67, 0.58])
STRATA = [RED, RED * 0.72, CREAM * 0.8, RED * 1.1, np.array([0.55, 0.2, 0.08]), CREAM, RED * 0.85, np.array([0.6, 0.24, 0.1])]


# ---------------- Maths ----------------
def smooth(a, b, x):
    t = np.clip((x - a) / (b - a), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def lattice(ix, iz, seed):
    h = (ix.astype(np.int64) * 374761393 + iz.astype(np.int64) * 668265263 + seed * 974711) & 0xFFFFFFFF
    h = ((h ^ (h >> 13)) * 1274126177) & 0xFFFFFFFF
    return ((h ^ (h >> 16)) & 0xFFFF) / 65535.0


def vnoise(x, z, seed=0, wrap=None):  # 0..1
    x, z = np.asarray(x, float), np.asarray(z, float)
    ix, iz = np.floor(x).astype(np.int64), np.floor(z).astype(np.int64)
    fx, fz = x - ix, z - iz
    u, v = fx * fx * fx * (fx * (fx * 6 - 15) + 10), fz * fz * fz * (fz * (fz * 6 - 15) + 10)
    w = (lambda k: k % wrap) if wrap else (lambda k: k)
    a, b = lattice(w(ix), w(iz), seed), lattice(w(ix + 1), w(iz), seed)
    c, d = lattice(w(ix), w(iz + 1), seed), lattice(w(ix + 1), w(iz + 1), seed)
    return (a * (1 - u) + b * u) * (1 - v) + (c * (1 - u) + d * u) * v


def fbm(x, z, octaves=4, seed=0, wrap=None):
    total, amp, norm = 0.0, 1.0, 0.0
    for k in range(octaves):
        f = 2 ** k
        total = total + amp * vnoise(np.asarray(x) * f, np.asarray(z) * f, seed + k, wrap * f if wrap else None)
        norm += amp
        amp *= 0.5
    return total / norm


def gauss(v, sigma):  # along a closed line; sigma in samples
    n = len(v)
    k = np.arange(n)
    k = np.minimum(k, n - k)
    g = np.exp(-0.5 * (k / sigma) ** 2)
    g = np.fft.fft(g / g.sum())
    if v.ndim == 1:
        return np.fft.ifft(np.fft.fft(v) * g).real
    return np.stack([gauss(v[:, i], sigma) for i in range(v.shape[1])], 1)


# ---------------- The road ----------------
CORNERS = [(-330, 1010), (60, 1020), (420, 985), (720, 860), (820, 640), (1010, 470), (1180, 250), (1130, 20), (930, -90), (740, -40),
           (600, -190), (690, -390), (900, -470), (960, -670), (800, -800), (610, -770), (520, -930), (330, -1070), (0, -1090), (-400, -1085),
           (-780, -1060), (-1030, -900), (-1110, -640), (-1010, -400), (-1080, -180), (-1150, 60), (-1060, 330), (-1080, 600), (-960, 850), (-700, 980)]


def road_line():
    p = np.array(CORNERS, float) * 0.86
    out = []
    n = len(p)
    for i in range(n):
        a, b, c, d = p[i - 1], p[i], p[(i + 1) % n], p[(i + 2) % n]
        for t in np.linspace(0, 1, 200, endpoint=False):
            out.append(0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t ** 3))
    fine = even(np.array(out), 1.0)
    fine = gauss(fine, 22.0)
    line = even(fine, STEP)
    return line


def even(p, step):
    q = np.vstack([p, p[:1]])
    s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(q, axis=0).T))])
    n = int(round(s[-1] / step))
    at = np.linspace(0, s[-1], n, endpoint=False)
    return np.stack([np.interp(at, s, q[:, 0]), np.interp(at, s, q[:, 1])], 1)


LINE = road_line()
M = len(LINE)
TAN = np.roll(LINE, -1, 0) - np.roll(LINE, 1, 0)
TAN /= np.hypot(*TAN.T)[:, None]
LEFT = np.stack([TAN[:, 1], -TAN[:, 0]], 1)  # as in main.gd: + = left of travel
cross = TAN[:, 0] * np.roll(TAN, -1, 0)[:, 1] - TAN[:, 1] * np.roll(TAN, -1, 0)[:, 0]
RADIUS = STEP / np.maximum(np.abs(gauss(np.arcsin(np.clip(cross, -1, 1)), 1.0)), 1e-6)
LAP = np.arange(M) / M
IN = smooth(CANYON[0], CANYON[0] + 0.02, LAP) * (1 - smooth(CANYON[1] - 0.02, CANYON[1], LAP))  # 1 inside the canyon


def nearest(x, z):  # distance to the road, fractional sample
    x, z = np.ravel(x), np.ravel(z)
    d, idx = np.empty(len(x)), np.empty(len(x))
    nxt = np.roll(LINE, -1, 0)
    for k in range(0, len(x), 4000):
        q = np.stack([x[k:k + 4000], z[k:k + 4000]], 1)
        i = ((q[:, None] - LINE[None]) ** 2).sum(2).argmin(1)
        best, at = np.full(len(q), 1e9), np.zeros(len(q))
        for j in (i - 1, i):
            j = j % M
            seg = nxt[j] - LINE[j]
            t = np.clip(((q - LINE[j]) * seg).sum(1) / (seg ** 2).sum(1), 0, 1)
            dist = np.hypot(*(q - LINE[j] - seg * t[:, None]).T)
            better = dist < best
            best = np.where(better, dist, best)
            at = np.where(better, j + t, at)
        d[k:k + 4000], idx[k:k + 4000] = best, at
    return d, idx


def along(v, i):  # a value per road sample, at fractional sample i
    j = np.floor(i).astype(int) % M
    f = i - np.floor(i)
    return v[j] * (1 - f) + v[(j + 1) % M] * f


# ---------------- The ground ----------------
def dunes(x, z):
    warp = 90 * (fbm(x / 420, z / 420, 3, 11) - 0.5) * 2
    size = fbm(x / 520 + 7, z / 520, 2, 21)
    p = (x * 0.24 + z + warp) / 150.0
    t = p - np.floor(p)
    crest = 0.68  # long windward side, short steep lee side
    shape = np.where(t < crest, 0.5 - 0.5 * np.cos(np.pi * t / crest), 0.5 + 0.5 * np.cos(np.pi * (t - crest) / (1 - crest)))
    return shape ** 1.25 * (5 + 15 * size) * smooth(0.18, 0.5, fbm(x / 300, z / 300, 2, 31))


def oval(x, z, o):  # 0 in the middle, 1 on the edge
    return np.hypot((x - o[0]) / o[2], (z - o[1]) / o[3])


def open_ground(x, z):  # without the canyon's rock and before the road is cut in
    h = 12 + 16 * (fbm(x / 900, z / 900, 3, 41) - 0.5) * 2 + 2.0 * (fbm(x / 130, z / 130, 3, 51) - 0.5)
    dune = np.maximum(smooth(1050, 680, np.hypot(x - 655, (z - 800) * 1.15)), 0.25 * smooth(500, 900, z))
    far = smooth(1180, 1480, np.maximum(np.abs(x), np.abs(z)))
    h = h + dunes(x, z) * np.maximum(dune, 0.85 * far) + 20 * far
    salt = oval(x, z, SALT) + 0.25 * (fbm(x / 160, z / 160, 3, 61) - 0.5)
    h = h * smooth(0.8, 1.35, salt) + 2.0 * (1 - smooth(0.8, 1.35, salt))
    pond = oval(x, z, POND) + 0.16 * (fbm(x / 26, z / 26, 2, 71) - 0.5)
    h = h * smooth(1.6, 4.5, pond) + 6.0 * (1 - smooth(1.6, 4.5, pond))
    return h, salt, pond


ROAD_Y = open_ground(LINE[:, 0], LINE[:, 1])[0]
ROAD_Y = gauss(ROAD_Y, 7.0)
calm = gauss(ROAD_Y, 24.0)
ROAD_Y = gauss(calm * IN + ROAD_Y * (1 - IN), 3.0)
WATER = 6.0 - 0.9
town.use(globals())
town.plan()


def mesa(x, z):  # height of the canyon's rock above its road
    return 36 + 16 * (fbm(x / 170, z / 170, 3, 81) - 0.35)


def ground(x, z):
    shape = np.shape(x)
    x, z = np.ravel(x).astype(float), np.ravel(z).astype(float)
    h, salt, pond = open_ground(x, z)
    d, i = nearest(x, z)
    ry = along(ROAD_Y, i)
    inside = along(IN, i)
    edge = 150 + 90 * (fbm(x / 110, z / 110, 3, 91) - 0.5) * 2
    rock = inside * (1 - smooth(0, 26, d - edge)) * smooth(21.0 + 20 * (1 - inside), 31.0 + 30 * (1 - inside), d)
    apron = inside * (1 - smooth(26, 120, d - edge)) * 9 * (0.4 + fbm(x / 45, z / 45, 3, 95))  # rubble at the foot of the cliffs
    side = smooth(21, 36 + 45 * smooth(0, 8, np.abs(h - ry)), d)
    h = (ry - BED) * (1 - side) + (h + apron) * side
    h = h * (1 - rock) + (ry + mesa(x, z)) * rock
    dip = smooth(1.12, 0.35, pond) * smooth(18, 28, d)
    h = town.cut(x, z, h - dip * 3.3, d)
    return h.reshape(shape), rock.reshape(shape), salt.reshape(shape), pond.reshape(shape), d.reshape(shape), i.reshape(shape)


print("road %d samples, %.0f m, tightest bend %.0f m, steepest %.1f %%" % (M, M * STEP, RADIUS.min(), 100 * np.abs(np.diff(ROAD_Y)).max() / STEP))
for a, b, nm in [(0, CANYON[0], "camp+dunes"), (CANYON[0], CANYON[1], "canyon"), (CANYON[1], 1, "salt+oasis")]:
    k = (LAP >= a) & (LAP < b)
    print("  %-11s x %.0f..%.0f z %.0f..%.0f y %.1f..%.1f radius %.0f" % (nm, LINE[k, 0].min(), LINE[k, 0].max(), LINE[k, 1].min(), LINE[k, 1].max(), ROAD_Y[k].min(), ROAD_Y[k].max(), RADIUS[k].min()))

gx, gz = np.meshgrid(np.linspace(-HALF, HALF, N), np.linspace(-HALF, HALF, N))
H, ROCK, SALTY, PONDY, DIST, AT = ground(gx, gz)


def solid(x, z):  # the ground as the game's heightfield has it: linear between the points
    u, v = (np.asarray(x) + HALF) / CELL, (np.asarray(z) + HALF) / CELL
    i, j = np.clip(np.floor(u).astype(int), 0, N - 2), np.clip(np.floor(v).astype(int), 0, N - 2)
    f, g = u - i, v - j
    a, b, c, d = H[j, i], H[j, i + 1], H[j + 1, i], H[j + 1, i + 1]
    return np.where(f + g < 1, a + (b - a) * f + (c - a) * g, d + (c - d) * (1 - f) + (b - d) * (1 - g))


worst = max((solid(*(LINE + LEFT * o).T) - ROAD_Y).max() for o in (-9, -6, -3, 0, 3, 6, 9))
print("ground under the road: highest point %.2f m from the asphalt" % worst)
assert worst < -0.05, "the ground pokes through the road"
worst = max((solid(*(p + np.stack([t[:, 1], -t[:, 0]], 1) * o).T) - y)[town.town(*p.T) < 0.5].max() for _, p, y in town.STREETS[:2] for t in [town.tangents(p)] for o in (-5, 0, 5))
print("ground under the town's roads: highest point %.2f m" % worst)
assert worst < -0.05, "the ground pokes through the town's roads"


# ---------------- Meshes ----------------
def to_blender(p):
    p = np.asarray(p, float)
    return np.stack([p[..., 0], -p[..., 2], p[..., 1]], -1)


def material(name):
    return bpy.data.materials.get(name) or bpy.data.materials.new(name)


def mesh(name, verts, faces, mat, col, uv=None, normals=None, flat=False):
    me = bpy.data.meshes.new(name)
    me.from_pydata([tuple(v) for v in to_blender(verts)], [], [tuple(int(i) for i in f) for f in faces])
    me.materials.append(material(mat))
    c = me.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
    col = np.broadcast_to(np.asarray(col, float), (len(verts), 3))
    c.data.foreach_set("color", np.hstack([col, np.ones((len(verts), 1))]).astype(np.float32).ravel())
    if uv is not None:
        layer = me.uv_layers.new(name="UVMap")
        idx = np.empty(len(me.loops), int)
        me.loops.foreach_get("vertex_index", idx)
        uv = np.asarray(uv, float).copy()
        uv[:, 1] = 1.0 - uv[:, 1]  # the exporter turns v round
        layer.data.foreach_set("uv", uv[idx].astype(np.float32).ravel())
    me.polygons.foreach_set("use_smooth", np.full(len(me.polygons), not flat))
    me.update()
    if normals is not None:
        me.normals_split_custom_set_from_vertices([tuple(v) for v in to_blender(normals)])
    ob = bpy.data.objects.new(name, me)
    bpy.context.collection.objects.link(ob)
    return ob


def ground_colour(x, z, rock, salt, pond, d):
    n = fbm(x / 210, z / 210, 4, 101)
    c = SAND * (1 - n[..., None]) + SAND_PALE * n[..., None]
    c = c * (0.86 + 0.28 * fbm(x / 47, z / 47, 3, 111))[..., None]
    red = smooth(0.0, 1.0, np.clip(rock * 1.4 + 0.5 * smooth(420, 120, d) * smooth(900, 300, np.hypot(x - 730, z + 345)), 0, 1))
    c = c * (1 - red[..., None]) + RED * 1.15 * red[..., None]
    s = 1 - smooth(0.72, 1.12, salt)
    c = c * (1 - s[..., None]) + SALT_COL * s[..., None]
    wet = (1 - smooth(1.0, 1.35, pond))[..., None]
    c = c * (1 - 0.55 * wet)
    green = (smooth(1.02, 1.25, pond) * (1 - smooth(1.5, 2.6, pond)) * (0.35 + 0.65 * fbm(x / 14, z / 14, 2, 121)))[..., None]
    c = c * (1 - 0.8 * green) + np.array([0.10, 0.16, 0.035]) * 0.8 * green
    return c, s


def build_ground():
    dy, dx = np.gradient(H, CELL)
    nrm = np.stack([-dx, np.ones_like(H), -dy], -1)
    nrm /= np.linalg.norm(nrm, axis=-1)[..., None]
    col, salt = ground_colour(gx, gz, ROCK, SALTY, PONDY, DIST)
    steep = smooth(0.80, 0.62, nrm[..., 1]) * smooth(0.02, 0.2, ROCK)
    uv = np.stack([np.maximum(steep, smooth(0.5, 0.95, ROCK) * 0.75), salt], -1)
    trodden = town.town(gx, gz)  # u < 0: no ripples
    uv[..., 0] = np.where(trodden > 0, -trodden, uv[..., 0])
    hollow = H - blur(H, 3)
    col = col * np.clip(1 + hollow * 0.05, 0.62, 1.12)[..., None]  # gaps between dunes are darker
    P = np.stack([gx, H, gz], -1)
    out = []
    size = 30
    for cz in range(0, N - 1, size):
        for cx in range(0, N - 1, size):
            s = np.s_[cz:cz + size + 1, cx:cx + size + 1]
            w = P[s].shape[1]
            f = []
            for r in range(P[s].shape[0] - 1):
                for c in range(w - 1):
                    a = r * w + c
                    f += [(a, a + w, a + 1), (a + 1, a + w, a + w + 1)]  # split like Godot's heightfield
            out.append(mesh("Ground_%d_%d" % (cx // size, cz // size), P[s].reshape(-1, 3), f, "Sand", col[s].reshape(-1, 3), uv[s].reshape(-1, 2), nrm[s].reshape(-1, 3)))
    return out


def blur(a, r):
    for ax in (0, 1):
        a = sum(np.roll(a, k, ax) for k in range(-r, r + 1)) / (2 * r + 1)
    return a


def ROCK_AT(x, z):  # as on the ground points around it
    return ROCK[np.clip(np.round((z + HALF) / CELL).astype(int), 0, N - 1), np.clip(np.round((x + HALF) / CELL).astype(int), 0, N - 1)]


def ribbon(name, i0, i1, offs, drops, mat, col):
    k = np.arange(i0, i1 + 1)
    j = k % M
    v, uv = [], []
    for o, dr in zip(offs, drops):
        q = LINE[j] + LEFT[j] * o
        v.append(np.stack([q[:, 0], ROAD_Y[j] + dr, q[:, 1]], 1))
        uv.append(np.stack([np.full(len(k), o), k * STEP], 1))
    v, uv = np.stack(v, 1).reshape(-1, 3), np.stack(uv, 1).reshape(-1, 2)
    w = len(offs)
    if mat == "Shoulder":  # the colours of the land beside it
        _, rock, salt, pond, d, _ = ground(v[:, 0], v[:, 2])
        col, white = ground_colour(v[:, 0], v[:, 2], ROCK_AT(v[:, 0], v[:, 2]), salt, pond, d)
        uv = np.stack([0 * white, white], 1)
    f = [(r * w + c, r * w + c + 1, (r + 1) * w + c + 1, (r + 1) * w + c) for r in range(len(k) - 1) for c in range(w - 1)]
    if offs[0] < offs[-1]:
        f = [t[::-1] for t in f]
    return mesh(name, v, f, mat, col, uv)


def build_road():
    parts = 12
    for p in range(parts):
        a, b = p * M // parts, (p + 1) * M // parts
        ribbon("Road_%d" % p, a, b, [6.0, 3.0, 0.0, -3.0, -6.0], [0, 0.02, 0.04, 0.02, 0], "Road", (0.125, 0.112, 0.10))
        ribbon("ShoulderL_%d" % p, a, b, [10.5, 7.8, 6.0], [-0.42, -0.06, 0], "Shoulder", None)
        ribbon("ShoulderR_%d" % p, a, b, [-6.0, -7.8, -10.5], [0, -0.06, -0.42], "Shoulder", None)


def strata(y, x=0.0, z=0.0):
    """colour of the rock at height y, bent a little across the land"""
    y = np.asarray(y, float) + 3.5 * (fbm(np.asarray(x) / 95.0, np.asarray(z) / 95.0, 2, 131) - 0.5) * 2
    lay = vnoise(y / 2.6, np.zeros_like(y), 7) * 7.99
    k = np.floor(lay).astype(int)
    f = smooth(0.35, 0.65, lay - k)[..., None]
    pal = np.array(STRATA)
    return pal[k] * (1 - f) + pal[np.minimum(k + 1, 7)] * f


def build_canyon():
    i0, i1 = int(CANYON[0] * M) - 1, int(CANYON[1] * M) + 2
    fine = np.arange(i0, i1, 0.5)
    rows = 27
    out = []
    for side in (1, -1):
        P = np.zeros((len(fine), rows + 2, 3))
        for a, i in enumerate(fine):
            c = LINE[int(i) % M] * (1 - i % 1) + LINE[(int(i) + 1) % M] * (i % 1)
            l = LEFT[int(i) % M] * (1 - i % 1) + LEFT[(int(i) + 1) % M] * (i % 1)
            t = float(np.interp(i, np.arange(i0 - 5, i1 + 5), IN[np.arange(i0 - 5, i1 + 5) % M]))
            ry = ROAD_Y[int(i) % M]
            s = i * STEP
            foot = 13.2 + 26 * (1 - t) + 2.6 * float(fbm(s / 34.0, side * 9.0, 3, 141)) ** 1.0
            back = c + l * side * (foot + 13)
            top = ry + float(mesa(np.array([back[0]]), np.array([back[1]]))[0]) * t - 1.5 * (1 - t)
            for r in range(rows):
                v = r / (rows - 1)
                y = ry - 1.5 + (top - ry + 1.5) * v
                bench = 4.6 * (np.floor(v * 4 + 0.25 * math.sin(s / 41.0)) / 4)  # ledges
                bump = 3.0 * (float(vnoise(s / 11.0, y / 9.0 + side * 40, 151)) - 0.5) + 1.7 * (float(vnoise(s / 4.5, y / 3.1 + side * 40, 161)) - 0.5)
                cleft = -2.8 * max(0.0, 1 - abs(float(vnoise(s / 17.0, side * 5.0, 171)) - 0.5) * 9) * -1
                o = foot + bench + (bump + cleft) * min(1.0, 0.25 + v * 3) + 1.5 * v
                q = c + l * side * max(o, 12.4)
                P[a, r] = (q[0], y, q[1])
            for e, (extra, down) in enumerate([(5.0, 0.6), (13.0, 3.5)]):
                q = c + l * side * (foot + 7.5 + extra)
                P[a, rows + e] = (q[0], top + 0.9 - down, q[1])
        col = strata(P[..., 1], P[..., 0], P[..., 2]) * (0.85 + 0.3 * vnoise(np.arange(len(fine))[:, None] / 3.0, P[..., 1] / 2.0, 181))[..., None]
        w = rows + 2
        for k in range(0, len(fine) - 1, 40):
            pts = P[k:k + 41]
            f = [(r * w + c, r * w + c + 1, (r + 1) * w + c + 1, (r + 1) * w + c) for r in range(len(pts) - 1) for c in range(w - 1)]
            if side == 1:
                f = [t[::-1] for t in f]
            base = np.repeat(np.array([ROAD_Y[int(i) % M] for i in fine[k:k + 41]])[:, None], w, 1)
            out.append(mesh("Canyon_%s%d" % ("L" if side == 1 else "R", k // 40), pts.reshape(-1, 3), f, "Cliff", col[k:k + 41].reshape(-1, 3),
                            np.stack([pts[..., 1] - base, np.zeros_like(base)], -1).reshape(-1, 2)))
    return out


def rocky(ob, amount, scale, seed, sharp=0.5):
    off = Vector((seed * 13.7, seed * 5.1, seed * 9.3))
    for v in ob.data.vertices:
        n = v.co.normalized()
        p = v.co * scale + off
        d = noise.noise(p) * 0.7 + (noise.cell(p * 1.6) - 0.5) * sharp + noise.noise(p * 3.1) * 0.25
        v.co += n * d * amount


def paint(ob, fn):
    me = ob.data
    c = me.color_attributes.get("Color") or me.color_attributes.new("Color", "FLOAT_COLOR", "POINT")
    co = np.empty(len(me.vertices) * 3)
    me.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    col = np.clip(fn(co), 0, 1)
    c.data.foreach_set("color", np.hstack([np.broadcast_to(col, (len(co), 3)), np.ones((len(co), 1))]).astype(np.float32).ravel())


def adopt(name, mat):
    ob = bpy.context.object
    ob.name = ob.data.name = name
    ob.data.materials.clear()
    ob.data.materials.append(material(mat))
    return ob


def arch():
    # between the two walls, where the canyon is at its deepest
    i = int((CANYON[0] * 0.45 + CANYON[1] * 0.55) * M)
    c, l, ry = LINE[i], LEFT[i], ROAD_Y[i]
    ring, tube = 40, 16
    v = []
    for a in range(ring + 1):
        t = a / ring
        ang = math.pi * t
        reach = 21.0 * math.cos(ang)
        high = 9.0 + 14.5 * math.sin(ang) ** 0.7
        thick = 3.6 + 3.2 * abs(math.cos(ang)) + 1.6 * (float(vnoise(a / 3.0, 0.0, 191)) - 0.5)
        for b in range(tube):
            q = 2 * math.pi * b / tube
            r = thick * (1 + 0.45 * (float(vnoise(a / 2.2, b / 2.0, 201, 8)) - 0.5))
            up = high + r * math.sin(q) * (1.0 + 0.3 * math.sin(ang))
            out = reach + r * math.cos(q) * math.cos(ang) * 0.8
            fwd = r * math.cos(q) * 1.05
            f = TAN[i]
            p = c + l * out + f * fwd
            v.append((p[0], ry + up, p[1]))
    f = [(a * tube + b, a * tube + (b + 1) % tube, (a + 1) * tube + (b + 1) % tube, (a + 1) * tube + b) for a in range(ring) for b in range(tube)]
    v = np.array(v)
    ob = mesh("Canyon_Arch", v, f, "Cliff", strata(v[:, 1], v[:, 0], v[:, 2]), np.stack([v[:, 1] - ry, np.zeros(len(v))], 1))
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()
    return ob


def lib_rocks():
    for k in range(4):
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=4, radius=1.0)
        ob = adopt("Lib_Boulder%d" % k, "Rock")
        ob.scale = [(1, 0.82, 0.72), (1.1, 0.7, 0.95), (0.8, 1.0, 0.6), (1.25, 0.9, 0.5)][k]
        bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
        rocky(ob, 0.42, 1.25, k + 1, 0.75)
        for v in ob.data.vertices:
            v.co.z = max(v.co.z, -0.45)
        thin(ob, 420)
        paint(ob, lambda co: RED * 1.25 + (CREAM - RED) * 0.55 * smooth(0.0, 0.9, co[:, 2:3] + 0.3 * np.sin(co[:, :1] * 5)))
    for k in range(2):  # hoodoos: layered towers with a hard cap
        h = [11.0, 8.0][k]
        rows, seg = 22, 14
        v = []
        for r in range(rows):
            y = h * r / (rows - 1)
            wide = 1.5 + 0.55 * math.sin(y * 1.9 + k) + 0.35 * math.sin(y * 4.3) - 0.06 * y + (1.0 if r in (rows - 4, rows - 3, rows - 2) else 0) + max(0, 1.4 - y) * 0.8
            if r == rows - 1:
                wide = 0.5
            for s in range(seg):
                a = 2 * math.pi * s / seg
                w = wide * (1 + 0.35 * (float(vnoise(s / 2.0, r / 3.0, 211 + k, 7)) - 0.5))
                v.append((w * math.cos(a) + 0.35 * math.sin(y * 0.5), y - 0.6, w * math.sin(a)))
        v.append((0.2, h - 0.3, 0))
        f = [(r * seg + s, (r + 1) * seg + s, (r + 1) * seg + (s + 1) % seg, r * seg + (s + 1) % seg) for r in range(rows - 1) for s in range(seg)]
        f += [((rows - 1) * seg + s, len(v) - 1, (rows - 1) * seg + (s + 1) % seg) for s in range(seg)]
        v = np.array(v)
        mesh("Lib_Hoodoo%d" % k, v, f, "Rock", strata(v[:, 1] * 2.2 + k * 9))
    for k in range(3):  # buttes: a cliff on a skirt of rubble
        seg, prof = 72, [(2.1, -0.06), (1.75, 0.10), (1.42, 0.24), (1.16, 0.36), (1.02, 0.42), (1.0, 0.55), (0.965, 0.57), (0.95, 0.72), (0.90, 0.74), (0.88, 0.9), (0.84, 0.985), (0.7, 1.0), (0.35, 1.01)]
        v = []
        for r, (w, y) in enumerate(prof):
            for s in range(seg):
                a = 2 * math.pi * s / seg
                rib = float(fbm(s / 6.0, 0.0, 3, 221 + k, 12)) - 0.5
                fine = float(vnoise(s / 1.5, r / 2.0, 231 + k, 48)) - 0.5
                deep = 0.55 * rib + (0.16 if y > 0.38 else 0.05) * fine
                e = [1.0, 1.55, 0.75][k]
                v.append((w * (1 + deep) * math.cos(a) * e, y * (1 + 0.10 * rib * (y > 0.9)), w * (1 + deep) * math.sin(a)))
        v.append((0, 1.0, 0))
        n = len(prof)
        f = [(r * seg + s, (r + 1) * seg + s, (r + 1) * seg + (s + 1) % seg, r * seg + (s + 1) % seg) for r in range(n - 1) for s in range(seg)]
        f += [((n - 1) * seg + s, len(v) - 1, (n - 1) * seg + (s + 1) % seg) for s in range(seg)]
        v = np.array(v)
        c = strata(v[:, 1] * 38 + k * 13)
        skirt = smooth(0.42, 0.3, v[:, 1])[:, None]
        mesh("Lib_Butte%d" % k, v, f, "Cliff", c * (1 - skirt) + SAND * 0.85 * skirt, np.stack([v[:, 1] * 100, np.zeros(len(v))], 1))


def thin(ob, tris):
    bpy.context.view_layer.objects.active = ob
    m = ob.modifiers.new("d", "DECIMATE")
    m.ratio = min(1.0, tris / max(1, sum(len(p.vertices) - 2 for p in ob.data.polygons)))
    bpy.ops.object.modifier_apply(modifier=m.name)
    ob.data.polygons.foreach_set("use_smooth", np.ones(len(ob.data.polygons), bool))


def far_copy(name, tris):  # the same thing for the distance
    ob = bpy.data.objects["Lib_" + name].copy()
    ob.data = ob.data.copy()
    ob.name = ob.data.name = "Lib_%sFar" % name
    bpy.context.collection.objects.link(ob)
    thin(ob, tris)


class Build:
    """Collects tubes, boxes and blades into one vertex-coloured mesh per material."""
    def __init__(self):
        self.v, self.f, self.c, self.uv = [], [], [], []

    def add(self, v, f, c, uv=(0, 0)):
        k = len(self.v)
        self.v += [tuple(p) for p in v]
        self.f += [tuple(i + k for i in t) for t in f]
        self.c += [tuple(c)] * len(v) if np.ndim(c) == 1 else [tuple(q) for q in c]
        self.uv += [tuple(uv)] * len(v) if np.ndim(uv) == 1 else [tuple(q) for q in uv]
        return self

    def tube(self, path, radii, seg, col, uv=(0, 0), cap=True, rib=0.0):
        path = [Vector(p) for p in path]
        v = []
        side = None
        for i, p in enumerate(path):
            d = (path[min(i + 1, len(path) - 1)] - path[max(i - 1, 0)]).normalized()
            if side is None:
                side = d.cross(Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))).normalized()
            side = (side - d * side.dot(d)).normalized()
            up = d.cross(side)
            for s in range(seg):
                a = 2 * math.pi * s / seg
                r = radii[i] * (1 + (rib if s % 2 else -rib))
                v.append(p + side * math.cos(a) * r + up * math.sin(a) * r)
        f = [(r * seg + s, r * seg + (s + 1) % seg, (r + 1) * seg + (s + 1) % seg, (r + 1) * seg + s) for r in range(len(path) - 1) for s in range(seg)]
        if cap:
            f += [tuple(reversed(range(seg))), tuple((len(path) - 1) * seg + s for s in range(seg))]
        self.add(v, f, col, uv)
        return v

    def box(self, at, size, col, uv=(0, 0), turn=None):
        x, y, z = (s / 2 for s in size)
        v = [Vector((sx * x, sy * y, sz * z)) for sx in (-1, 1) for sy in (-1, 1) for sz in (-1, 1)]
        if turn:
            v = [turn @ p for p in v]
        f = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
        self.add([p + Vector(at) for p in v], f, col, uv)

    def done(self, name, mat, flat=False):
        ob = mesh(name, np.array(self.v), self.f, mat, np.array(self.c), np.array(self.uv), flat=flat)
        bm = bmesh.new()
        bm.from_mesh(ob.data)
        if mat != "Plant":
            bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        bm.to_mesh(ob.data)
        bm.free()
        return ob


GREEN = np.array([0.085, 0.15, 0.05])
SPINE = np.array([0.80, 0.66, 0.42])


def lib_plants():
    # saguaro: ribbed trunk and arms; UV.x = 1 marks spines
    for far in (False, True):
        b = Build()
        limbs = [([(0, -0.3, 0), (0.02, 1.5, 0), (0, 3.2, 0.03), (0, 4.9, 0), (0, 5.4, 0)], [0.26, 0.29, 0.30, 0.25, 0.07]),
                 ([(0.15, 2.0, 0), (0.75, 2.05, 0.05), (1.0, 2.35, 0.05), (1.02, 3.2, 0.05), (1.0, 3.9, 0.05), (1.0, 4.1, 0.05)], [0.15, 0.17, 0.19, 0.19, 0.16, 0.05]),
                 ([(-0.15, 2.7, 0), (-0.62, 2.75, -0.1), (-0.85, 3.0, -0.12), (-0.86, 3.6, -0.12), (-0.86, 4.4, -0.12), (-0.86, 4.6, -0.12)], [0.14, 0.15, 0.17, 0.17, 0.15, 0.05])]
        for path, rad in limbs:
            seg = 6 if far else 16
            fine, frad = [], []
            for a in range(len(path) - 1):
                for t in ([0] if far else (0, 0.5)):
                    fine.append(Vector(path[a]).lerp(Vector(path[a + 1]), t))
                    frad.append(rad[a] * (1 - t) + rad[a + 1] * t)
            fine.append(Vector(path[-1]))
            frad.append(rad[-1])
            v = b.tube(fine, frad, seg, GREEN, rib=0 if far else 0.13)
            cols = np.array(b.c[-len(v):])
            if not far:
                for s in range(len(v)):
                    cols[s] = GREEN * (1.25 if s % 2 else 0.5)  # dark grooves
                b.c[-len(v):] = [tuple(q) for q in cols]
                for a in range(len(fine) - 1):
                    for s in range(1, seg, 2):
                        for t in (0.15, 0.5, 0.85):
                            p = v[a * seg + s].lerp(v[(a + 1) * seg + s], t)
                            o = (p - fine[a].lerp(fine[a + 1], t)).normalized()
                            for tilt in (0.55, -0.45):
                                tip = p + (o + Vector((0, tilt, 0))) * 0.095
                                w = o.cross(Vector((0, 1, 0))).normalized() * 0.007 if abs(o.y) < 0.95 else Vector((0.007, 0, 0))
                                b.add([p - w, p + w, tip], [(0, 1, 2)], SPINE, (1, 0))
        b.done("Lib_Cactus" + ("Far" if far else ""), "Plant")
    b = Build()  # barrel cactus
    path = [(0, -0.1, 0), (0, 0.15, 0), (0, 0.4, 0), (0, 0.62, 0), (0, 0.72, 0)]
    rad = [0.24, 0.36, 0.38, 0.25, 0.05]
    v = b.tube(path, rad, 20, GREEN * 1.1, rib=0.12)
    for a in range(1, 4):
        for s in range(1, 20, 2):
            for t in (0.0, 0.5):
                p = v[a * 20 + s].lerp(v[(a + 1) * 20 + s], t)
                o = (p - Vector((0, 0.3, 0))).normalized()
                for tilt in (0.5, -0.5):
                    w = o.cross(Vector((0, 1, 0))).normalized() * 0.006
                    b.add([p - w, p + w, p + (o + Vector((0, tilt, 0))) * 0.11], [(0, 1, 2)], SPINE, (1, 0))
    b.done("Lib_Barrel", "Plant")
    for k in range(2):  # dry scrub
        b = Build()
        r = np.random.default_rng(40 + k)
        for s in range(46):
            a, lean = r.uniform(0, 6.28), r.uniform(0.25, 1.1)
            h = r.uniform(0.35, 0.85)
            d = Vector((math.cos(a) * lean, 1, math.sin(a) * lean)).normalized()
            w = Vector((-math.sin(a), 0, math.cos(a))) * r.uniform(0.012, 0.03)
            p0 = Vector((math.cos(a), 0, math.sin(a))) * 0.06
            mid = p0 + d * h * 0.55
            tip = p0 + d * h + Vector((math.cos(a), -0.5, math.sin(a))) * 0.12
            c = np.array([0.42, 0.29, 0.12]) * r.uniform(0.6, 1.2) if k == 0 else np.array([0.20, 0.21, 0.10]) * r.uniform(0.7, 1.3)
            b.add([p0 - w, p0 + w, mid - w, mid + w, tip], [(0, 1, 3, 2), (2, 3, 4)], c)
        b.done("Lib_Scrub%d" % k, "Plant")
    for k in range(2):  # date palms
        b = Build()
        r = np.random.default_rng(60 + k)
        h = [7.5, 5.6][k]
        lean = [0.9, -0.7][k]
        path = [(lean * (t ** 2), -0.4 + (h + 0.4) * t, 0.3 * math.sin(t * 2)) for t in np.linspace(0, 1, 13)]
        rad = [0.26 - 0.09 * t + (0.025 if j % 2 else 0) for j, t in enumerate(np.linspace(0, 1, 13))]
        v = b.tube(path, rad, 8, np.array([0.21, 0.125, 0.065]))
        b.c = [tuple(np.array(c) * (1.15 if (i // 8) % 2 else 0.65)) for i, c in enumerate(b.c)]
        top = Vector(path[-1])
        for s in range(17):
            a = s * 2.399 + r.uniform(-0.2, 0.2)
            up = [0.95, 0.6, 0.25, -0.15][s % 4]
            out = Vector((math.cos(a), 0, math.sin(a)))
            side = Vector((-math.sin(a), 0, math.cos(a)))
            ln = r.uniform(2.3, 3.0)
            dry = s % 4 == 3
            c = np.array([0.30, 0.19, 0.07]) if dry else np.array([0.075, 0.14, 0.03]) * r.uniform(0.8, 1.35)
            spine = [top + out * ln * t + Vector((0, up * ln * t * 0.75 - ln * 0.75 * t * t * (1.25 - 0.4 * up), 0)) for t in np.linspace(0.02, 1, 17)]
            for j in range(16):  # leaflets hang to both sides like a rib cage
                p, q = spine[j], spine[j + 1]
                w = 0.60 * math.sin(math.pi * min(1.0, 0.18 + j / 17.0)) + 0.05
                for sg in (-1, 1):
                    q2 = p.lerp(q, 0.62)
                    e = q2 + side * sg * w + (q - p) * 1.7 - Vector((0, w * 0.55, 0))
                    b.add([p, q2, e], [(0, 1, 2)], c * (0.75 if sg < 0 else 1.1), (0, 1))
        b.done("Lib_Palm%d" % k, "Plant")


RUST = np.array([0.24, 0.075, 0.025])
STEEL = np.array([0.55, 0.55, 0.57])


def lib_camp():
    # UV.x of "Metal": 0 = rust, 1 = polished; UV.y: 1 = glowing hot
    b = Build()  # oil drum
    b.tube([(0, 0, 0), (0, 0.02, 0), (0, 0.29, 0), (0, 0.31, 0), (0, 0.33, 0), (0, 0.58, 0), (0, 0.6, 0), (0, 0.62, 0), (0, 0.88, 0), (0, 0.9, 0)],
           [0.29, 0.305, 0.29, 0.31, 0.29, 0.29, 0.31, 0.29, 0.29, 0.305], 14, RUST)
    b.done("Lib_Drum", "Metal")
    b = Build()  # tyre lying flat
    seg, prof = 18, [(0.2, 0.03), (0.33, 0.0), (0.345, 0.05), (0.345, 0.17), (0.33, 0.22), (0.2, 0.19)]
    v = [(r * math.cos(2 * math.pi * s / seg), y, r * math.sin(2 * math.pi * s / seg)) for s in range(seg) for r, y in prof]
    n = len(prof)
    b.add(v, [(s * n + k, s * n + (k + 1) % n, ((s + 1) % seg) * n + (k + 1) % n, ((s + 1) % seg) * n + k) for s in range(seg) for k in range(n)], (0.018, 0.017, 0.016))
    b.done("Lib_Tyre", "Rubber")
    b = Build()  # V8 on a stand with a turbo that glows
    b.box((0, 0.78, 0), (0.46, 0.34, 0.72), RUST * 1.1)
    for sx in (-1, 1):
        t = Matrix.Rotation(-sx * 0.75, 3, "Z")
        b.box((sx * 0.25, 1.02, 0), (0.2, 0.32, 0.68), STEEL * 0.8, (0.75, 0), t)
        b.box((sx * 0.38, 1.17, 0), (0.17, 0.07, 0.62), STEEL, (1, 0), t)
        for k in range(4):  # headers
            z = -0.24 + k * 0.16
            b.tube([(sx * 0.4, 0.98, z), (sx * 0.56, 0.95, z), (sx * 0.62, 0.8, z + 0.02), (sx * 0.62, 0.66, 0.3)], [0.032] * 4, 8, STEEL * 0.9, (0.9, 0))
    b.box((0, 1.17, 0), (0.24, 0.1, 0.52), STEEL * 0.9, (0.9, 0))
    b.tube([(0, 1.2, 0.05), (0, 1.36, 0.05)], [0.2, 0.2], 18, STEEL, (1, 0))
    b.tube([(0, 0.78, -0.36), (0, 0.78, -0.42)], [0.13, 0.13], 16, STEEL * 0.8, (0.8, 0))
    b.tube([(0.16, 0.98, -0.36), (0.16, 0.98, -0.41)], [0.07, 0.07], 12, STEEL * 0.8, (0.8, 0))
    for x, z in ((-0.28, -0.3), (0.28, -0.3), (-0.28, 0.3), (0.28, 0.3)):
        b.box((x, 0.31, z), (0.06, 0.62, 0.06), RUST)
    b.box((0, 0.6, -0.3), (0.62, 0.05, 0.06), RUST)
    b.box((0, 0.6, 0.3), (0.62, 0.05, 0.06), RUST)
    spiral = [(0.62 + (0.17 - 0.013 * k) * math.cos(k * 0.55), 0.98 + (0.17 - 0.013 * k) * math.sin(k * 0.55), 0.5) for k in range(12)]
    b.tube(spiral, [0.085 - 0.0045 * k for k in range(12)], 10, np.array([0.30, 0.10, 0.05]), (0.2, 1))  # turbine housing
    b.tube([(0.62, 0.98, 0.5), (0.62, 0.98, 0.72)], [0.07, 0.07], 12, STEEL * 0.5, (0.4, 0.35))
    comp = [(0.62 + (0.18 - 0.013 * k) * math.cos(k * 0.55 + 2), 0.98 + (0.18 - 0.013 * k) * math.sin(k * 0.55 + 2), 0.78) for k in range(12)]
    b.tube(comp, [0.08 - 0.004 * k for k in range(12)], 10, STEEL, (1, 0))
    b.tube([(0.62, 0.98, 0.78), (0.62, 0.98, 0.95)], [0.075, 0.095], 14, STEEL, (1, 0), cap=False)
    b.tube([(0.62, 0.70, 0.3), (0.62, 0.72, 0.45), (0.62, 0.82, 0.5)], [0.05, 0.055, 0.06], 10, np.array([0.3, 0.12, 0.06]), (0.3, 0.7))
    b.done("Lib_Engine", "Metal")
    b = Build()  # scrap gate over the road: two lattice towers, a beam, spikes
    for sx in (-1, 1):
        x = sx * 9.6
        legs = [(x - 0.5, -0.5), (x + 0.5, -0.5), (x + 0.5, 0.5), (x - 0.5, 0.5)]
        for lx, lz in legs:
            b.tube([(lx, -0.6, lz), (lx, 7.4, lz)], [0.07, 0.06], 6, RUST)
        for k in range(6):
            y = 0.2 + k * 1.2
            for a in range(4):
                p, q = legs[a], legs[(a + 1) % 4]
                b.tube([(p[0], y, p[1]), (q[0], y + 1.2, q[1])], [0.035, 0.035], 5, RUST * 0.8, cap=False)
        for k in range(5):  # spikes
            a = 0.5 + k * 0.55
            b.tube([(x, 7.2, 0), (x + sx * math.cos(a) * 1.9, 7.2 + math.sin(a) * 1.9, 0.3 * (-1) ** k)], [0.07, 0.006], 6, STEEL * 0.7, (0.6, 0))
    for y in (6.3, 7.3):
        for z in (-0.35, 0.35):
            b.tube([(-9.6, y, z), (9.6, y, z)], [0.06, 0.06], 6, RUST)
    for k in range(16):
        x = -9.6 + k * 1.2
        b.tube([(x, 6.3, -0.35), (x + 1.2, 7.3, -0.35)], [0.03, 0.03], 5, RUST * 0.8, cap=False)
        b.tube([(x, 7.3, 0.35), (x + 1.2, 6.3, 0.35)], [0.03, 0.03], 5, RUST * 0.8, cap=False)
    for k in range(13):
        x = -9 + k * 1.5
        b.tube([(x, 7.3, 0), (x + 0.15, 8.1 + 0.35 * (k % 3), 0)], [0.05, 0.004], 5, STEEL * 0.7, (0.6, 0))
    b.done("Lib_Gate", "Metal")
    b = Build()  # sheet hung from the beam
    b.box((0, 6.8, 0.42), (9.5, 1.5, 0.04), RUST * 1.3)
    b.done("Lib_Sign", "Metal")
    b = Build()  # flag pole
    b.tube([(0, -0.4, 0), (0, 9.2, 0)], [0.07, 0.045], 8, STEEL * 0.6, (0.45, 0))
    b.tube([(0, 9.2, 0), (0, 9.45, 0)], [0.09, 0.01], 8, STEEL, (1, 0))
    b.done("Lib_Pole", "Metal")
    b = Build()  # the flag: x = along it
    w, h = 24, 10
    v = [(0.06 + 3.6 * a / w, 9.05 - 2.1 * c / h, 0) for a in range(w + 1) for c in range(h + 1)]
    uv = [(a / w, c / h) for a in range(w + 1) for c in range(h + 1)]
    f = [(a * (h + 1) + c, a * (h + 1) + c + 1, (a + 1) * (h + 1) + c + 1, (a + 1) * (h + 1) + c) for a in range(w) for c in range(h)]
    b.add(v, f, (0.6, 0.03, 0.02), uv)
    b.done("Lib_Flag", "Flag")
    b = Build()  # shade roof: cloth over four poles
    for x, z, y in ((-2.6, -2, 2.6), (2.6, -2, 2.9), (2.6, 2, 2.4), (-2.6, 2, 2.75)):
        b.tube([(x, -0.3, z), (x, y, z)], [0.05, 0.04], 6, RUST)
    b.done("Lib_TentPoles", "Metal")
    b = Build()
    n = 10
    v, c = [], []
    for i in range(n + 1):
        for j in range(n + 1):
            u, w = i / n, j / n
            y = (2.6 * (1 - u) * (1 - w) + 2.9 * u * (1 - w) + 2.4 * u * w + 2.75 * (1 - u) * w) - 0.55 * math.sin(math.pi * u) * math.sin(math.pi * w) + 0.02
            v.append((-2.6 + 5.2 * u, y, -2 + 4 * w))
            c.append(np.array([0.52, 0.40, 0.25]) * (1.0 if (i // 2) % 2 else 0.6))
    f = [(i * (n + 1) + j, i * (n + 1) + j + 1, (i + 1) * (n + 1) + j + 1, (i + 1) * (n + 1) + j) for i in range(n) for j in range(n)]
    b.add(v, f, np.array(c), [(0, 0)] * len(v))
    b.done("Lib_Tent", "Cloth")
    b = Build()  # spiked barrier
    b.tube([(-1.5, 0.75, 0), (1.5, 0.75, 0)], [0.07, 0.07], 8, RUST)
    for x in (-1.2, 1.2):
        b.tube([(x, 0, -0.5), (x, 1.1, 0.3)], [0.05, 0.05], 6, RUST * 0.8)
        b.tube([(x, 0, 0.5), (x, 1.1, -0.3)], [0.05, 0.05], 6, RUST * 0.8)
    for k in range(9):
        x = -1.35 + k * 0.34
        b.tube([(x, 0.75, 0), (x, 1.35, -0.75 if k % 2 else -0.5)], [0.035, 0.003], 6, STEEL * 0.8, (0.8, 0))
    b.done("Lib_Spikes", "Metal")


def horizon():  # low dunes, then two ranks of mesas; drawn hazed by their own shader
    seg = 480
    rows = [(1.0, -1.0, 0), (1.25, 4.0, 0), (1.7, 12.0, 0), (2.0, 8.0, 0), (2.10, 8.0, 0.18), (2.17, 8.0, 0.40), (2.185, 8.0, 0.62), (2.20, 8.0, 0.66), (2.21, 8.0, 0.94), (2.225, 8.0, 1.0), (2.5, 8.0, 1.02),
            (2.62, 8.0, 0.0)]
    v, c = [], []
    for s in range(seg):
        a = 2 * math.pi * s / seg
        square = 1 / max(abs(math.cos(a)), abs(math.sin(a)))
        h = float(fbm(s / 20.0, 0.0, 3, 241, 24))
        step = float(np.round(vnoise(s / 17.0, 3.0, 251) * 3) / 3)
        flat = float(smooth(0.49, 0.53, np.array(h))) * (0.5 + 0.5 * step) + 0.07 + 0.05 * float(vnoise(s / 4.0, 0, 261))
        rib = (float(fbm(s / 5.0, 5.0, 3, 262)) - 0.5) * 0.28
        for r, (k, y, m) in enumerate(rows):
            sq = square * (1 - min(1, (k - 1) * 1.2)) + min(1, (k - 1) * 1.2)
            rad = HALF * (k + rib * (m > 0) * (0.4 + 0.6 * m)) * sq
            x, z = rad * math.cos(a), rad * math.sin(a)
            yy = y + m * 300 * flat
            if r == 0:
                x, z = np.clip(x, -HALF, HALF) * 0.996, np.clip(z, -HALF, HALF) * 0.996
                yy = float(solid(x, z)) - 4.0
            v.append((x, yy, z))
            c.append(SAND * 0.95 if m == 0 else RED * 1.15)
    n = len(rows)
    f = [(s * n + r, ((s + 1) % seg) * n + r, ((s + 1) % seg) * n + r + 1, s * n + r + 1) for s in range(seg) for r in range(n - 1)]
    mesh("Horizon", np.array(v), f, "Horizon", np.array(c))


# ---------------- Where things stand ----------------
PROPS = []  # kind, x, y, z, yaw, size


def put(kind, x, z, size=1.0, yaw=None, sink=0.0):
    PROPS.append((kind, float(x), float(solid(x, z)) - sink, float(z), float(rng.uniform(0, 6.283)) if yaw is None else yaw, float(size)))


def beside(i, off):
    p = LINE[int(i) % M] + LEFT[int(i) % M] * off
    return p[0], p[1]


def slope(x, z):
    return max(abs(float(solid(x + 6, z) - solid(x - 6, z))), abs(float(solid(x, z + 6) - solid(x, z - 6)))) / 12


def scatter():
    pick = rng.uniform(-1430, 1430, (26000, 2))
    d, i = nearest(pick[:, 0], pick[:, 1])
    inside = along(IN, i)
    _, salt, pond = open_ground(pick[:, 0], pick[:, 1])
    clump = fbm(pick[:, 0] / 90, pick[:, 1] / 90, 2, 271)
    dune = smooth(900, 640, np.hypot(pick[:, 0] - 655, (pick[:, 1] - 800) * 1.15))
    near_road = np.exp(-np.maximum(d - 20, 0) / 170)
    built = (town.town(pick[:, 0], pick[:, 1]) > 0) | (town.street(pick[:, 0], pick[:, 1], True)[0] < 9)
    camp = np.hypot(pick[:, 0] - LINE[0, 0], pick[:, 1] - LINE[0, 1]) < 95
    left = {"Cactus": 330, "Barrel": 200, "Scrub0": 620, "Scrub1": 420, "Boulder": 520, "Hoodoo": 46}
    for k, (x, z) in enumerate(pick):
        if d[k] < 15 or salt[k] < 1.18 or pond[k] < 1.35 or camp[k] or built[k]:
            continue
        kind = ["Cactus", "Barrel", "Scrub0", "Scrub1", "Scrub0", "Boulder", "Hoodoo"][k % 7]
        keep = {"Cactus": 0.5 * (clump[k] > 0.5) * (1 - dune[k]), "Barrel": 0.5 * (clump[k] > 0.45) * (1 - dune[k]), "Scrub0": 0.8 - 0.65 * dune[k],
                "Scrub1": 0.6 * (1 - dune[k]), "Boulder": (0.25 + 0.75 * (np.hypot(x - 730, z + 345) < 620)) * (1 - dune[k]), "Hoodoo": 0.5 * (np.hypot(x - 730, z + 345) < 760)}[kind]
        if left[kind] <= 0 or rng.random() > keep * (0.25 + 0.75 * near_road[k]) or slope(x, z) > 0.35:
            continue
        if kind == "Hoodoo" and d[k] < 32 or kind in ("Boulder", "Cactus") and d[k] < 19:
            continue
        if inside[k] > 0.05 and d[k] < 42:
            continue
        left[kind] -= 1
        size = {"Cactus": (0.75, 1.35), "Barrel": (0.7, 1.5), "Scrub0": (0.8, 1.9), "Scrub1": (0.8, 1.8), "Boulder": (0.5, 1.6), "Hoodoo": (0.8, 1.6)}[kind]
        s = rng.uniform(*size)
        if kind == "Boulder":
            s = s * (1 + 2.4 * rng.random() ** 5 * (d[k] > 30))
            kind += str(k // 7 % 4)
        elif kind == "Hoodoo":
            kind += str(k // 7 % 2)
        put(kind, x, z, s, sink=0.12 * s if "Boulder" in kind else 0.05)
    print("scatter left over:", left)
    # rubble along the canyon's foot, between rail and wall
    for i in range(int(CANYON[0] * M), int(CANYON[1] * M), 3):
        if IN[i % M] > 0.95:
            x, z = beside(i, (12.3 + rng.uniform(0, 1.0)) * rng.choice([-1, 1]))
            put("Boulder%d" % rng.integers(4), x, z, rng.uniform(0.35, 0.95), sink=0.1)


def place_landmarks():
    for x, z, s, k in [(150, 420, 95, 0), (-20, -40, 110, 1), (260, -330, 105, 2), (-560, -420, 80, 0), (-1330, 1150, 110, 2), (1330, 880, 90, 0), (-60, -1390, 100, 1), (1330, -1150, 130, 0)]:
        d = nearest(np.array([x * 1.0]), np.array([z * 1.0]))[0][0]
        assert d > s * 1.75, (x, z, d)
        ring = np.array([(x + math.cos(a) * s * w, z + math.sin(a) * s * w) for a in np.linspace(0, 6.28, 40) for w in (1.6, 2.4, 3.2)])
        ring = ring[np.abs(ring).max(1) < HALF]
        low = float(solid(ring[:, 0], ring[:, 1]).min())  # its skirt must not hang over a hollow
        PROPS.append(("Butte%d" % k, x, low, z, float(rng.uniform(0, 6.28)), float(s)))


def place_oasis():
    px, pz, rx, rz = POND
    for k in range(27):
        a = k * 2.399
        w = rng.uniform(1.22, 1.62)
        x, z = px + math.cos(a) * rx * w, pz + math.sin(a) * rz * w
        if nearest(np.array([x]), np.array([z]))[0][0] > 15 and solid(x, z) > WATER + 0.25:
            put("Palm%d" % (k % 2), x, z, rng.uniform(0.85, 1.35), sink=0.1)
    for k in range(34):  # in the water, some breaking the surface
        a, w = rng.uniform(0, 6.283), rng.uniform(0.15, 1.02) ** 0.7
        put("Boulder%d" % (k % 4), px + math.cos(a) * rx * w, pz + math.sin(a) * rz * w, rng.uniform(0.5, 1.7), sink=0.15)
    for k in range(60):
        a, w = rng.uniform(0, 6.283), rng.uniform(1.05, 1.9)
        x, z = px + math.cos(a) * rx * w, pz + math.sin(a) * rz * w
        if nearest(np.array([x]), np.array([z]))[0][0] > 12:
            put("Scrub1", x, z, rng.uniform(1.0, 2.2))


def place_camp():  # around the start line, sample 0
    def at(kind, i, off, yaw=0.0, size=1.0, sink=0.0):
        t = LINE[0] + TAN[0] * i + LEFT[0] * off
        base = math.atan2(TAN[0][0], TAN[0][1])  # the way the road runs: +z of the thing faces along it
        put(kind, t[0], t[1], size, base + yaw, sink)
    at("Gate", 48, 0, sink=-0.25)
    for a, o, y, k in [(16, 17, 0.5, "Wreck0"), (31, 20, -0.9, "Wreck1"), (22, -18.5, 2.4, "Wreck2"), (64, 21, 2.0, "Wreck1"), (70, -19, -0.6, "Wreck0"), (8, -23, 1.7, "Wreck2")]:
        at(k, a, o, y, 1.0, 0.0)
    at("Flag", 24, 13.2, -1.2)
    at("Flag", 60, -13.6, -0.9)
    at("Tent", 23, 30, 0.2)
    at("Tent", 38, -27, -0.3)
    at("Engine", 13.5, 11.6, -1.9)
    at("Engine", 40, -24.5, 0.6)
    for a, o in [(24, 27), (25, 27.6), (24.4, 28.2), (40, 14.2), (40.7, 14.4), (10, -14), (37, -30), (37.7, -29.6), (56, 14), (56.2, 14.8), (15.6, 12.6)]:
        at("Drum", a, o, a)
    for a, o, n in [(28, 13.8, 4), (28.8, 14.1, 3), (52, -14, 5), (52.7, -14.4, 2), (18, -13.2, 3), (6, 14, 4), (44, 27, 1), (30, 26, 1), (12, -19, 1)]:
        for k in range(n):
            at("Tyre", a, o, k * 0.7, 1.0, -0.21 * k)
    for a, o, y in [(80, 12.6, 0.3), (84, 13.8, 0.5), (-6, 12.8, -0.2), (-6, -12.8, 0.2), (80, -12.6, -0.3)]:
        at("Spikes", a, o, y)
    for a, o in [(-14, 21), (92, 24), (90, -27), (2, 33), (55, 38)]:
        at("Cactus", a, o, a, 1.1)
    for a, o in [(5, 27), (47, -36), (75, 30), (-10, -25)]:
        at("Boulder0", a, o, a, 1.5, 0.2)


# ---------------- Textures (all tile) ----------------
def cells(n, count, seed):  # distances to the two nearest points, 0..1
    r = np.random.default_rng(seed)
    pts = r.random((count, 2)) * n
    pts = np.vstack([pts + [a * n, b * n] for a in (-1, 0, 1) for b in (-1, 0, 1)])
    wx, wy = 9 * (fbm(*np.meshgrid(np.arange(n) / 32, np.arange(n) / 32), 3, seed, n // 32) - 0.5), 9 * (fbm(*np.meshgrid(np.arange(n) / 32, np.arange(n) / 32), 3, seed + 9, n // 32) - 0.5)
    X, Y = np.meshgrid(np.arange(n), np.arange(n))
    X, Y = X + wx, Y + wy
    a, b = np.full((n, n), 1e9), np.full((n, n), 1e9)
    for p in pts:
        d = np.hypot(X - p[0], Y - p[1])
        b = np.minimum(b, np.maximum(a, d))
        a = np.minimum(a, d)
    return a, b


def slope_map(h, strength):  # height -> normal in RG
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * strength
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * strength
    n = np.stack([-dx, -dy, np.ones_like(h)], -1)
    return n / np.linalg.norm(n, axis=-1)[..., None] * 0.5 + 0.5


def save(name, r, g, b):
    n = len(r)
    img = bpy.data.images.new(name, n, n, alpha=False, is_data=True)
    px = np.stack([r, g, b, np.ones_like(r)], -1).astype(np.float32)
    img.pixels.foreach_set(np.clip(px[::-1], 0, 1).ravel())
    img.filepath_raw = os.path.join(ASSETS, name + ".png")
    img.file_format = "PNG"
    img.save()


def textures():
    n = 512
    X, Y = np.meshgrid(np.arange(n) / n, np.arange(n) / n)
    a, b = cells(n, 26, 1)
    a2, b2 = cells(n, 120, 2)
    crack = smooth(0, 9, b - a) * 0.7 + smooth(0, 5, b2 - a2) * 0.3
    rough = fbm(X * 8, Y * 8, 6, 301, 8)
    layers = vnoise(X * 4, Y * 40 + 0.0, 311, 40)
    h = crack * 1.0 + rough * 0.75 + layers * 0.18
    nrm = slope_map(h, 7.0)
    save("desert_rock", nrm[..., 0], nrm[..., 1], np.clip(0.25 + 0.75 * crack, 0, 1) * (0.7 + 0.5 * (rough - 0.3)))
    warp = 0.055 * (fbm(X * 4, Y * 4, 3, 321, 4) - 0.5) * 2 + 0.012 * (fbm(X * 16, Y * 16, 2, 331, 16) - 0.5)
    p = (Y + warp) * 14
    t = p - np.floor(p)
    rip = np.where(t < 0.66, t / 0.66, (1 - t) / 0.34)
    rip = rip * rip * (3 - 2 * rip) * (0.55 + 0.6 * fbm(X * 6, Y * 6, 2, 341, 6))
    grain = np.random.default_rng(3).random((n, n))
    nrm = slope_map(rip * 1.6 + 0.10 * grain, 3.0)
    save("desert_sand", nrm[..., 0], nrm[..., 1], rip)
    a, b = cells(n, 64, 4)
    save("desert_mask", 1 - smooth(0, 7, b - a), fbm(X * 4, Y * 4, 6, 351, 4), 0.6 * grain + 0.4 * fbm(X * 64, Y * 64, 2, 361, 64))


# ---------------- Occlusion ----------------
def bake():
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 48
    sc.cycles.device = "CPU"
    world = sc.world or bpy.data.worlds.new("World")
    sc.world = world
    world.light_settings.distance = 14.0
    land = [o for o in bpy.data.objects if o.name.startswith(("Ground", "Canyon"))]
    # the road in a turn of its own: lying on the ground it would blacken what is under it
    groups = [(land, [], 14.0, 0.72), ([o for o in bpy.data.objects if o.name.startswith(("Road", "Shoulder"))], land, 14.0, 0.72)]
    houses = [o for o in bpy.data.objects if o.name.startswith("Town") and not o.name.startswith("TownCloth")]
    paving = [o for o in bpy.data.objects if "Town_" in o.name and o not in houses]
    groups[1] = ([o for o in groups[1][0] if o not in paving], land, 14.0, 0.72)
    groups += [(houses, [], 5.0, 0.75), (paving, houses, 7.0, 0.65)]
    groups += [([o], [], max(o.dimensions) * 0.45, 0.8) for o in bpy.data.objects if o.name.startswith("Lib_") and not o.name.endswith(("Flag", "Scrub0", "Scrub1"))]
    for obs, others, reach, depth in groups:
        world.light_settings.distance = reach
        for o in bpy.data.objects:
            o.hide_render = o not in obs and o not in others
        for o in obs:
            ao = o.data.color_attributes.new("AO", "FLOAT_COLOR", "POINT")
            o.data.color_attributes.active_color = ao
        bpy.ops.object.select_all(action="DESELECT")
        for o in obs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = obs[0]
        bpy.ops.object.bake(type="AO", target="VERTEX_COLORS")
        for o in obs:
            me = o.data
            n = len(me.vertices)
            ao, col = np.empty(n * 4, np.float32), np.empty(n * 4, np.float32)
            me.color_attributes["AO"].data.foreach_get("color", ao)
            me.color_attributes["Color"].data.foreach_get("color", col)
            k = np.clip(ao.reshape(-1, 4)[:, :1], 0, 1)
            col = col.reshape(-1, 4)
            col[:, :3] *= 1 - depth + depth * k ** 0.9
            me.color_attributes["Color"].data.foreach_set("color", col.ravel())
            me.color_attributes.remove(me.color_attributes["AO"])
            me.color_attributes.active_color = me.color_attributes["Color"]
        print("occlusion:", obs[0].name, len(obs))
    for o in bpy.data.objects:
        o.hide_render = False


def write_data():
    def fmt(v):
        return ",".join(("%.2f" % x).rstrip("0").rstrip(".") for x in v)
    rail = np.where(IN > 0.02, RAIL + 26 * (1 - IN), 0.0)
    kinds = sorted({p[0] for p in PROPS})
    with open(os.path.join(HERE, "..", "scripts", "desert_data.gd"), "w") as f:
        f.write("# The desert road and what stands around it. Written by models/desert.py: do not edit by hand.\n")
        f.write("const WATER := %.2f\nconst POND := Rect2(%.1f, %.1f, %.1f, %.1f) # around the water\n" % (WATER, POND[0] - POND[2] * 1.25, POND[1] - POND[3] * 1.25, POND[2] * 2.5, POND[3] * 2.5))
        f.write("const CLIFFS := %.2f # height of the canyon's floor\n" % ROAD_Y[IN > 0.9].mean())
        f.write("# x, z, height, m to the canyon's rail (0 = none), every 6 m\n")
        f.write("static func line() -> PackedFloat32Array:\n\treturn PackedFloat32Array([%s])\n" % fmt(np.stack([LINE[:, 0], LINE[:, 1], ROAD_Y, rail], 1).ravel()))
        f.write("# kind -> x, y, z, yaw, size of each\nstatic func props() -> Dictionary:\n\treturn {\n")
        for k in kinds:
            f.write("\t\t%s = PackedFloat32Array([%s]),\n" % (k, fmt([v for p in PROPS if p[0] == k for v in p[1:]])))
        f.write("\t}\n" + town.data(fmt))
    print({k: sum(p[0] == k for p in PROPS) for k in kinds})


for o in list(bpy.data.objects):
    bpy.data.objects.remove(o)
build_ground()
build_road()
build_canyon()
arch()
lib_rocks()
lib_plants()
lib_camp()
horizon()
town.build()
scatter()
place_landmarks()
place_oasis()
place_camp()
write_data()
textures()
if not DRAFT:
    bake()
for o in bpy.data.objects:
    o.data.color_attributes.active_color = o.data.color_attributes["Color"]
    o.data.color_attributes.render_color_index = 0
tris = {}
for o in bpy.data.objects:
    k = o.name.split("_")[0] if not o.name.startswith("Lib") else o.name
    tris[k] = tris.get(k, 0) + sum(len(p.vertices) - 2 for p in o.data.polygons)
print("triangles:", tris)
bpy.ops.export_scene.gltf(filepath=os.path.join(ASSETS, "desert.glb"), export_format="GLB", export_yup=True, export_apply=False,
                          export_vertex_color="ACTIVE", export_all_vertex_colors=False, export_animations=False, export_materials="EXPORT")
print("desert.glb %.1f MB" % (os.path.getsize(os.path.join(ASSETS, "desert.glb")) / 1e6))
