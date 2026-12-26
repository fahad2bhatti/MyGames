# Hero trees, bushes, bark textures, foliage atlas, and 2-plane billboards for Junoon Road.
# Run: flock /tmp/godot.lock blender -b --factory-startup -P models/hero_trees.py
#
# Writes into assets/trees/:
#   bark_albedo.png     512x512 seamless tiling bark albedo
#   bark_normal.png     512x512 seamless tiling tangent-space normal map (OpenGL +Y)
#   foliage_atlas.png   1024x1024 RGBA cutout atlas (2x2: leaf cluster A, leaf cluster B, bush A, bush B)
#   tree_billboards.png 1024x1024 RGBA cutout atlas (2x2 square tiles: Tree0, Tree1, Tree2, Bare0)
#   hero_trees.glb      Tree0..2, Bare0..1, Bush0..1, Billboard0..2, BillboardBare0
#
# All geometry and textures are generated procedurally (zero external assets).

import math
import os
import bmesh
import bpy
import numpy as np
from mathutils import Vector

HERE = os.path.dirname(os.path.abspath(__file__))
OUT_DIR = os.path.join(HERE, "..", "assets", "trees")
os.makedirs(OUT_DIR, exist_ok=True)


# ---------------------------------------------------------------------------
# Helpers: seamless noise, dilation, PNG saving via Blender
# ---------------------------------------------------------------------------

def _seamless_fbm(res, freq_x, freq_y, octaves, seed, warp=0.0):
    rng = np.random.default_rng(seed)
    yy, xx = np.mgrid[0:res, 0:res] / float(res)
    val = np.zeros((res, res), dtype=np.float32)
    amp = 1.0
    total = 0.0
    wx = np.zeros((res, res), dtype=np.float32)
    if warp > 0.0:
        for k in range(3):
            px, py = rng.uniform(0, 2 * np.pi, 2)
            wx += (0.5 ** k) * np.sin(2 * np.pi * ((k + 1) * yy + px)) * np.cos(2 * np.pi * (xx + py))
        wx *= warp

    for o in range(octaves):
        fx = max(1, int(round(freq_x * (2 ** o))))
        fy = max(1, int(round(freq_y * (2 ** o))))
        grid = rng.standard_normal((fy, fx)).astype(np.float32)
        sx = ((xx + wx) % 1.0) * fx
        sy = (yy % 1.0) * fy
        x0 = np.floor(sx).astype(np.int32) % fx
        y0 = np.floor(sy).astype(np.int32) % fy
        x1 = (x0 + 1) % fx
        y1 = (y0 + 1) % fy
        tx = sx - np.floor(sx)
        ty = sy - np.floor(sy)
        tx = tx * tx * (3.0 - 2.0 * tx)
        ty = ty * ty * (3.0 - 2.0 * ty)
        top = grid[y0, x0] * (1.0 - tx) + grid[y0, x1] * tx
        bot = grid[y1, x0] * (1.0 - tx) + grid[y1, x1] * tx
        val += amp * (top * (1.0 - ty) + bot * ty)
        total += amp
        amp *= 0.52
    val /= max(total, 1e-6)
    val = (val - val.min()) / max(val.max() - val.min(), 1e-6)
    return val


def _dilate_rgba(rgba, passes=16):
    """Bleed RGB of opaque pixels into transparent pixels so mipmaps never get dark halos."""
    rgb = rgba[..., :3].copy()
    mask = rgba[..., 3] > 0.12
    for _ in range(passes):
        if mask.all():
            break
        acc = np.zeros_like(rgb)
        cnt = np.zeros(mask.shape, dtype=np.float32)
        for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1), (-1, -1), (-1, 1), (1, -1), (1, 1)):
            sm = np.roll(np.roll(mask, dy, axis=0), dx, axis=1)
            sr = np.roll(np.roll(rgb, dy, axis=0), dx, axis=1)
            acc += sr * sm[..., None]
            cnt += sm
        fill = (~mask) & (cnt > 0)
        if not fill.any():
            break
        rgb[fill] = acc[fill] / cnt[fill, None]
        mask[fill] = True
    out = rgba.copy()
    out[..., :3] = rgb
    return out


def _save_png(path, rgba, non_color=False):
    h, w = rgba.shape[:2]
    flipped = np.flipud(np.clip(rgba, 0.0, 1.0)).astype(np.float32)
    img = bpy.data.images.new(os.path.basename(path), width=w, height=h, alpha=True, float_buffer=False)
    img.colorspace_settings.name = "Non-Color" if non_color else "sRGB"
    img.pixels.foreach_set(flipped.ravel())
    img.filepath_raw = path
    img.file_format = "PNG"
    img.save()
    return img


# ---------------------------------------------------------------------------
# Phase 1.2: Seamless 512x512 bark albedo + normal (crisp vertical plates)
# ---------------------------------------------------------------------------

def make_bark_textures(size=512):
    coarse = _seamless_fbm(size, 9, 2, 4, seed=101, warp=0.055)
    ridges = _seamless_fbm(size, 26, 4, 4, seed=202, warp=0.028)
    fine = _seamless_fbm(size, 56, 14, 3, seed=303, warp=0.012)
    # sharper ridges and deeper crevices
    furrow = np.power(np.clip(0.50 * coarse + 0.50 * ridges, 0.0, 1.0), 0.65)
    plate = np.clip((furrow - 0.28) / 0.50, 0.0, 1.0)
    plate = plate * plate * (3.0 - 2.0 * plate)
    cracks = _seamless_fbm(size, 10, 32, 2, seed=404)
    crack_mask = np.clip((0.30 - cracks) / 0.30, 0.0, 1.0) * 0.42
    height = np.clip(plate * 0.78 + fine * 0.22 - crack_mask, 0.0, 1.0)

    dark = np.array([0.13, 0.09, 0.06], dtype=np.float32)
    mid = np.array([0.31, 0.23, 0.17], dtype=np.float32)
    high = np.array([0.48, 0.38, 0.30], dtype=np.float32)
    rgb = np.where(
        height[..., None] < 0.48,
        dark + (mid - dark) * (height[..., None] / 0.48),
        mid + (high - mid) * ((height[..., None] - 0.48) / 0.52),
    )
    moss_n = _seamless_fbm(size, 7, 7, 3, seed=505)
    moss = np.clip((moss_n - 0.62) * 3.0, 0.0, 1.0) * (1.0 - plate) * 0.58
    moss_col = np.array([0.22, 0.29, 0.16], dtype=np.float32)
    rgb = rgb * (1.0 - moss[..., None]) + moss_col * moss[..., None]
    rgb *= (0.86 + 0.26 * fine[..., None])

    albedo = np.concatenate([np.clip(rgb, 0.0, 1.0), np.ones((size, size, 1), dtype=np.float32)], axis=-1)

    strength = 7.2
    dx = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) * 0.5 * strength
    dy = (np.roll(height, 1, axis=0) - np.roll(height, -1, axis=0)) * 0.5 * strength  # OpenGL +Y up
    nx, ny, nz = -dx, -dy, np.ones_like(height)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    n_rgb = np.stack([nx * inv_len * 0.5 + 0.5, ny * inv_len * 0.5 + 0.5, nz * inv_len * 0.5 + 0.5], axis=-1)
    normal = np.concatenate([np.clip(n_rgb, 0.0, 1.0), np.ones((size, size, 1), dtype=np.float32)], axis=-1)

    a_img = _save_png(os.path.join(OUT_DIR, "bark_albedo.png"), albedo, non_color=False)
    n_img = _save_png(os.path.join(OUT_DIR, "bark_normal.png"), normal, non_color=True)
    return a_img, n_img


# ---------------------------------------------------------------------------
# Phase 3.11: Crisp 1024x1024 RGBA foliage atlas (no orphan leaves/sticks!)
# ---------------------------------------------------------------------------

def _stamp_leaf(canvas, cx, cy, length, width, angle, color, vein_col, shape="oval"):
    h, w = canvas.shape[:2]
    rad = int(math.ceil(max(length, width) * 1.15)) + 2
    x0, x1 = max(0, int(cx) - rad), min(w, int(cx) + rad)
    y0, y1 = max(0, int(cy) - rad), min(h, int(cy) + rad)
    if x1 <= x0 or y1 <= y0:
        return
    yy, xx = np.mgrid[y0:y1, x0:x1]
    dx = xx - cx
    dy = yy - cy
    ca, sa = math.cos(angle), math.sin(angle)
    lx = (dx * ca + dy * sa)
    ly = (-dx * sa + dy * ca)
    u = lx / max(length, 1e-4)
    if shape == "oval":
        profile = np.sin(np.clip(u, 0.0, 1.0) * math.pi) ** 0.78 * (1.0 - 0.16 * u)
        profile *= 1.0 + 0.045 * np.sin(u * math.pi * 10.0)
    elif shape == "lobed":
        base_p = np.sin(np.clip(u, 0.0, 1.0) * math.pi) ** 0.68
        lobe = 1.0 + 0.22 * np.sin(u * math.pi * 5.0 - 0.4) * np.sin(np.clip(u, 0.0, 1.0) * math.pi)
        profile = base_p * lobe * (1.0 + 0.14 * (0.5 - u))
    else:
        profile = np.sin(np.clip(u, 0.0, 1.0) * math.pi) ** 0.90 * (1.0 - 0.22 * u)

    half_w = np.maximum(profile * width * 0.5, 0.0)
    dist_edge = np.abs(ly) - half_w
    inside = (u >= 0.0) & (u <= 1.0)
    alpha = np.where(inside, np.clip(0.95 - dist_edge * 0.70, 0.0, 1.0), 0.0).astype(np.float32)
    if not (alpha > 0.01).any():
        return

    edge_t = np.clip(np.abs(ly) / np.maximum(half_w, 1e-3), 0.0, 1.0)
    shade = 0.76 + 0.26 * np.clip(u, 0.0, 1.0) - 0.12 * (edge_t ** 2)
    shade += 0.06 * np.sign(ly) * (1.0 - edge_t)
    midrib = np.exp(-((ly / max(width * 0.045, 0.8)) ** 2)) * (1.0 - u * 0.55)
    vein_p = np.abs(((u * 6.5 - np.abs(ly) / max(width * 0.5, 1.0) * 1.9) % 1.0) - 0.5)
    side_v = np.exp(-((vein_p / 0.09) ** 2)) * (1.0 - edge_t) * 0.26 * np.sin(np.clip(u, 0.0, 1.0) * math.pi)
    v_mix = np.clip(midrib * 0.42 + side_v, 0.0, 0.52)

    col = (color[None, None, :] * shade[..., None]) * (1.0 - v_mix[..., None]) + vein_col[None, None, :] * v_mix[..., None]
    dst = canvas[y0:y1, x0:x1]
    a_src = alpha
    a_dst = dst[..., 3]
    out_a = a_src + a_dst * (1.0 - a_src)
    safe_a = np.maximum(out_a, 1e-5)
    dst[..., :3] = (col * a_src[..., None] + dst[..., :3] * (a_dst * (1.0 - a_src))[..., None]) / safe_a[..., None]
    dst[..., 3] = out_a


def _stamp_twig(canvas, x0, y0, x1, y1, r0, r1, color):
    h, w = canvas.shape[:2]
    pad = int(math.ceil(max(r0, r1))) + 2
    bx0, bx1 = max(0, int(min(x0, x1)) - pad), min(w, int(max(x0, x1)) + pad)
    by0, by1 = max(0, int(min(y0, y1)) - pad), min(h, int(max(y0, y1)) + pad)
    if bx1 <= bx0 or by1 <= by0:
        return
    yy, xx = np.mgrid[by0:by1, bx0:bx1]
    vx, vy = x1 - x0, y1 - y0
    l2 = max(vx * vx + vy * vy, 1e-5)
    t = np.clip(((xx - x0) * vx + (yy - y0) * vy) / l2, 0.0, 1.0)
    px = x0 + vx * t
    py = y0 + vy * t
    d = np.sqrt((xx - px) ** 2 + (yy - py) ** 2)
    r = r0 + (r1 - r0) * t
    a = np.clip(r + 0.7 - d, 0.0, 1.0).astype(np.float32)
    if not (a > 0.01).any():
        return
    dst = canvas[by0:by1, bx0:bx1]
    out_a = a + dst[..., 3] * (1.0 - a)
    safe_a = np.maximum(out_a, 1e-5)
    dst[..., :3] = (color[None, None, :] * a[..., None] + dst[..., :3] * (dst[..., 3] * (1.0 - a))[..., None]) / safe_a[..., None]
    dst[..., 3] = out_a


def _attach_leaves_to_twigs(cell, twigs, rng, base, vein, shape, count_per_twig, len_range, wid_range, shade_range):
    """Anchor every leaf directly along a twig so zero leaves ever float disconnected."""
    for (x0, y0, x1, y1, _r0, _r1) in twigs:
        ang_twig = math.atan2(y1 - y0, x1 - x0)
        for k in range(count_per_twig):
            t = 0.22 + 0.78 * (k / max(1, count_per_twig - 1))
            t = float(np.clip(t + rng.uniform(-0.08, 0.08), 0.15, 1.0))
            px = x0 + (x1 - x0) * t
            py = y0 + (y1 - y0) * t
            side = -1.0 if (k % 2 == 0) else 1.0
            la = ang_twig + side * rng.uniform(0.32, 1.05) if k < count_per_twig - 1 else ang_twig + rng.uniform(-0.25, 0.25)
            # slightly nudge attachment inside bounds
            sh = rng.uniform(*shade_range)
            _stamp_leaf(
                cell, px, py,
                rng.uniform(*len_range), rng.uniform(*wid_range),
                la, np.clip(base * sh, 0, 1), np.clip(vein * sh, 0, 1), shape,
            )


def _paint_leaf_cell_broad(cell, seed):
    rng = np.random.default_rng(seed)
    s = cell.shape[0]
    twig_c = np.array([0.33, 0.23, 0.15], dtype=np.float32)
    base = np.array([0.85, 0.91, 0.80], dtype=np.float32)
    vein = np.array([0.97, 0.99, 0.92], dtype=np.float32)

    cx = s * 0.50
    twigs = [
        (cx, s * 0.76, cx, s * 0.22, 3.6, 1.1),
        (cx, s * 0.66, s * 0.25, s * 0.48, 2.7, 1.0),
        (cx, s * 0.65, s * 0.75, s * 0.48, 2.7, 1.0),
        (cx, s * 0.56, s * 0.25, s * 0.28, 2.3, 1.0),
        (cx, s * 0.54, s * 0.75, s * 0.28, 2.3, 1.0),
        (cx, s * 0.42, s * 0.34, s * 0.18, 2.0, 0.9),
        (cx, s * 0.42, s * 0.66, s * 0.18, 2.0, 0.9),
    ]
    for st in twigs:
        _stamp_twig(cell, *st, twig_c)
    # under-layer + upper brighter layer, all attached to twigs
    _attach_leaves_to_twigs(cell, twigs, rng, base, vein, "oval", 5, (0.14 * s, 0.20 * s), (0.095 * s, 0.135 * s), (0.64, 0.82))
    _attach_leaves_to_twigs(cell, twigs[1:], rng, base, vein, "oval", 4, (0.12 * s, 0.17 * s), (0.08 * s, 0.12 * s), (0.86, 1.04))


def _paint_leaf_cell_lobed(cell, seed):
    rng = np.random.default_rng(seed)
    s = cell.shape[0]
    twig_c = np.array([0.31, 0.22, 0.15], dtype=np.float32)
    base = np.array([0.87, 0.91, 0.79], dtype=np.float32)
    vein = np.array([0.98, 0.99, 0.90], dtype=np.float32)

    cx = s * 0.50
    twigs = [
        (cx, s * 0.76, cx, s * 0.25, 3.4, 1.1),
        (cx, s * 0.64, s * 0.27, s * 0.49, 2.6, 1.0),
        (cx, s * 0.63, s * 0.73, s * 0.49, 2.6, 1.0),
        (cx, s * 0.52, s * 0.28, s * 0.28, 2.2, 1.0),
        (cx, s * 0.50, s * 0.72, s * 0.28, 2.2, 1.0),
    ]
    for st in twigs:
        _stamp_twig(cell, *st, twig_c)
    _attach_leaves_to_twigs(cell, twigs, rng, base, vein, "lobed", 4, (0.17 * s, 0.23 * s), (0.13 * s, 0.18 * s), (0.64, 0.82))
    _attach_leaves_to_twigs(cell, twigs, rng, base, vein, "lobed", 3, (0.15 * s, 0.20 * s), (0.11 * s, 0.16 * s), (0.86, 1.04))


def _paint_bush_cell_full(cell, seed):
    rng = np.random.default_rng(seed)
    s = cell.shape[0]
    twig_c = np.array([0.28, 0.20, 0.14], dtype=np.float32)
    base = np.array([0.81, 0.90, 0.74], dtype=np.float32)
    vein = np.array([0.95, 0.98, 0.88], dtype=np.float32)

    bx, by = s * 0.50, s * 0.94
    twigs = [
        (bx - 0.10 * s, by, s * 0.22, s * 0.44, 4.2, 1.2),
        (bx - 0.04 * s, by, s * 0.36, s * 0.24, 3.8, 1.2),
        (bx, by, s * 0.50, s * 0.20, 4.0, 1.2),
        (bx + 0.04 * s, by, s * 0.64, s * 0.24, 3.8, 1.2),
        (bx + 0.10 * s, by, s * 0.78, s * 0.44, 4.2, 1.2),
    ]
    for st in twigs:
        _stamp_twig(cell, *st, twig_c)
    _attach_leaves_to_twigs(cell, twigs, rng, base, vein, "oval", 7, (0.13 * s, 0.20 * s), (0.09 * s, 0.14 * s), (0.62, 0.82))
    _attach_leaves_to_twigs(cell, twigs, rng, base, vein, "oval", 4, (0.12 * s, 0.17 * s), (0.08 * s, 0.12 * s), (0.86, 1.04))


def _paint_bush_cell_wild(cell, seed):
    rng = np.random.default_rng(seed)
    s = cell.shape[0]
    twig_c = np.array([0.30, 0.23, 0.14], dtype=np.float32)
    base = np.array([0.82, 0.90, 0.72], dtype=np.float32)
    vein = np.array([0.96, 0.98, 0.86], dtype=np.float32)
    bx, by = s * 0.50, s * 0.95

    n_stems = 9
    for i in range(n_stems):
        u = i / float(n_stems - 1)
        ang = -math.pi * (0.86 - 0.72 * u) + rng.uniform(-0.06, 0.06)
        length = s * rng.uniform(0.56, 0.78) * (0.78 + 0.22 * math.sin(u * math.pi))
        tx = np.clip(bx + math.cos(ang) * length * 0.72, s * 0.10, s * 0.90)
        ty = np.clip(by + math.sin(ang) * length, s * 0.12, s * 0.85)
        _stamp_twig(cell, bx + (u - 0.5) * s * 0.14, by, tx, ty, 3.2, 1.0, twig_c)
        for j in range(2, 9):
            t = j / 8.5
            px = (bx + (u - 0.5) * s * 0.14) * (1 - t) + tx * t
            py = by * (1 - t) + ty * t
            scale = (1.0 - 0.56 * t) * s * 0.165
            sh = 0.65 + 0.36 * t + rng.uniform(-0.06, 0.06)
            for side in (-1.0, 1.0):
                la = ang + side * rng.uniform(0.65, 1.05)
                _stamp_leaf(
                    cell, px, py, scale * rng.uniform(0.9, 1.2), scale * 0.44,
                    la, np.clip(base * sh, 0, 1), np.clip(vein * sh, 0, 1), "lance",
                )


def make_foliage_atlas(size=1024):
    half = size // 2
    atlas = np.zeros((size, size, 4), dtype=np.float32)

    q_a = np.zeros((half, half, 4), dtype=np.float32)
    q_b = np.zeros((half, half, 4), dtype=np.float32)
    q_c = np.zeros((half, half, 4), dtype=np.float32)
    q_d = np.zeros((half, half, 4), dtype=np.float32)

    _paint_leaf_cell_broad(q_a, seed=11)
    _paint_leaf_cell_lobed(q_b, seed=22)
    _paint_bush_cell_full(q_c, seed=33)
    _paint_bush_cell_wild(q_d, seed=44)

    pad = 8
    for q in (q_a, q_b, q_c, q_d):
        q[:pad, :, 3] = 0.0
        q[-pad:, :, 3] = 0.0
        q[:, :pad, 3] = 0.0
        q[:, -pad:, 3] = 0.0

    atlas[0:half, 0:half] = q_a
    atlas[0:half, half:size] = q_b
    atlas[half:size, 0:half] = q_c
    atlas[half:size, half:size] = q_d

    atlas = _dilate_rgba(atlas, passes=16)
    img = _save_png(os.path.join(OUT_DIR, "foliage_atlas.png"), atlas, non_color=False)
    return img, atlas


# ---------------------------------------------------------------------------
# Phase 1.1: Curved trunk + root flare + organically curved branches
# ---------------------------------------------------------------------------

def _basis_from_dir(d):
    z = d.normalized()
    ref = Vector((1.0, 0.0, 0.0)) if abs(z.x) < 0.8 else Vector((0.0, 1.0, 0.0))
    x = ref.cross(z).normalized()
    y = z.cross(x).normalized()
    return x, y, z


def _add_tube(bm, uv_layer, col_layer, pts, radii, sides, v_scale=0.65, flare_roots=0, flare_amp=0.0, cap_tip=False):
    rings = []
    acc_len = 0.0
    for i, p in enumerate(pts):
        if i > 0:
            acc_len += (p - pts[i - 1]).length
        if i == 0:
            tangent = (pts[1] - pts[0]).normalized()
        elif i == len(pts) - 1:
            tangent = (pts[-1] - pts[-2]).normalized()
        else:
            tangent = (pts[i + 1] - pts[i - 1]).normalized()
        x, y, _ = _basis_from_dir(tangent)
        r = radii[i]
        t_flare = max(0.0, 1.0 - (i / 2.2)) if flare_roots > 0 else 0.0
        ring_v = []
        for s in range(sides):
            ang = s * (2.0 * math.pi / sides)
            mod = 1.0 + flare_amp * (t_flare ** 2) * math.cos(flare_roots * ang + 0.3)
            pos = p + (x * math.cos(ang) + y * math.sin(ang)) * (r * mod)
            ring_v.append(bm.verts.new(pos))
        rings.append((ring_v, acc_len))

    for i in range(len(rings) - 1):
        r0, l0 = rings[i]
        r1, l1 = rings[i + 1]
        for s in range(sides):
            sn = (s + 1) % sides
            v0, v1, v2, v3 = r0[s], r0[sn], r1[sn], r1[s]
            try:
                f = bm.faces.new((v0, v1, v2, v3))
            except ValueError:
                continue
            f.material_index = 0
            f.smooth = True
            u0 = s / float(sides)
            u1 = (s + 1) / float(sides)
            uvs = ((u0, l0 * v_scale), (u1, l0 * v_scale), (u1, l1 * v_scale), (u0, l1 * v_scale))
            for loop, uv in zip(f.loops, uvs):
                loop[uv_layer].uv = uv
                h_t = np.clip((loop.vert.co.z + 0.1) / 3.8, 0.0, 1.0)
                ao = 0.54 + 0.46 * h_t
                loop[col_layer] = (ao, ao, ao, 0.0)

    if cap_tip:
        end_r, end_l = rings[-1]
        tip_v = bm.verts.new(pts[-1] + (pts[-1] - pts[-2]).normalized() * 0.04)
        for s in range(sides):
            sn = (s + 1) % sides
            try:
                f = bm.faces.new((end_r[s], end_r[sn], tip_v))
                f.material_index = 0
                f.smooth = True
                for loop in f.loops:
                    loop[uv_layer].uv = (s / float(sides), end_l * v_scale)
                    loop[col_layer] = (0.95, 0.95, 0.95, 0.0)
            except ValueError:
                pass


def _catmull(p0, p1, p2, p3, t):
    t2 = t * t
    t3 = t2 * t
    return 0.5 * (
        (2.0 * p1)
        + (-p0 + p2) * t
        + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
        + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
    )


def _sample_curve(ctrl, steps):
    pts = []
    n = len(ctrl) - 1
    for i in range(steps):
        u = (i / float(steps - 1)) * n
        seg = min(int(u), n - 1)
        t = u - seg
        p0 = ctrl[max(0, seg - 1)]
        p1 = ctrl[seg]
        p2 = ctrl[seg + 1]
        p3 = ctrl[min(n, seg + 2)]
        pts.append(_catmull(p0, p1, p2, p3, t))
    return pts


def _make_bark_mesh(name, spec):
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    col_layer = bm.loops.layers.color.new("Color")

    trunk_pts = _sample_curve(spec["trunk"], 10)
    r_base, r_top = spec["r_base"], spec["r_top"]
    radii = []
    for i in range(len(trunk_pts)):
        t = i / float(len(trunk_pts) - 1)
        flare = 1.0 + 0.78 * ((1.0 - min(t / 0.28, 1.0)) ** 2.2)
        r = (r_base * (1.0 - t) + r_top * t) * flare
        radii.append(r)
    _add_tube(bm, uv_layer, col_layer, trunk_pts, radii, sides=8, v_scale=0.58, flare_roots=5, flare_amp=0.20, cap_tip=True)

    for b_ctrl, br0, br1, sides in spec["branches"]:
        b_pts = _sample_curve(b_ctrl, 6)
        b_rad = [br0 * (1.0 - i / 5.0) ** 1.1 + br1 * (i / 5.0) for i in range(len(b_pts))]
        _add_tube(bm, uv_layer, col_layer, b_pts, b_rad, sides=sides, v_scale=0.75, cap_tip=True)

    me = bpy.data.meshes.new(name + "_Bark")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name + "_Bark", me)
    bpy.context.scene.collection.objects.link(ob)
    return ob


# ---------------------------------------------------------------------------
# Phase 1.3–1.5: Cupped leaf cards + Data Transfer normals + vertex color AO
# ---------------------------------------------------------------------------

def _add_card(bm, uv_layer, col_layer, center, forward, up_hint, size_w, size_h, bend, uv_box, vert_col):
    fwd = forward.normalized()
    right = fwd.cross(up_hint)
    if right.length < 1e-4:
        right = fwd.cross(Vector((1.0, 0.0, 0.0)))
    right.normalize()
    up = right.cross(fwd).normalized()

    hw = size_w * 0.5
    hh = size_h * 0.5
    v_bl = bm.verts.new(center - right * hw - up * hh - fwd * bend)
    v_bm = bm.verts.new(center - up * hh + fwd * (bend * 0.55))
    v_br = bm.verts.new(center + right * hw - up * hh - fwd * bend)
    v_tl = bm.verts.new(center - right * hw + up * hh - fwd * bend * 0.85)
    v_tm = bm.verts.new(center + up * hh + fwd * (bend * 0.7))
    v_tr = bm.verts.new(center + right * hw + up * hh - fwd * bend * 0.85)

    u0, v0, u1, v1 = uv_box
    um = (u0 + u1) * 0.5
    for verts, uvs in (
        ((v_bl, v_bm, v_tm, v_tl), ((u0, v0), (um, v0), (um, v1), (u0, v1))),
        ((v_bm, v_br, v_tr, v_tm), ((um, v0), (u1, v0), (u1, v1), (um, v1))),
    ):
        f = bm.faces.new(verts)
        f.material_index = 0
        f.smooth = True
        for loop, uv in zip(f.loops, uvs):
            loop[uv_layer].uv = uv
            loop[col_layer] = vert_col


def _transfer_sphere_normals(leaf_ob, center, scale_xyz):
    """Phase 1.4: Copy smooth custom normals from an enveloping smooth sphere via DATA_TRANSFER."""
    bpy.ops.mesh.primitive_uv_sphere_add(segments=20, ring_count=12, radius=1.0, location=center)
    sph = bpy.context.active_object
    sph.scale = scale_xyz
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    for p in sph.data.polygons:
        p.use_smooth = True

    bpy.ops.object.select_all(action="DESELECT")
    leaf_ob.select_set(True)
    bpy.context.view_layer.objects.active = leaf_ob

    mod = leaf_ob.modifiers.new("SphereNormals", "DATA_TRANSFER")
    mod.object = sph
    mod.use_loop_data = True
    mod.data_types_loops = {"CUSTOM_NORMAL"}
    mod.loop_mapping = "POLYINTERP_NEAREST"
    bpy.ops.object.modifier_apply(modifier=mod.name)

    bpy.data.objects.remove(sph, do_unlink=True)


def _uv_quadrant(q):
    if q == 0:  # Broadleaf A (top-left)
        return (0.015, 0.515, 0.485, 0.985)
    elif q == 1:  # Lobed B (top-right)
        return (0.515, 0.515, 0.985, 0.985)
    elif q == 2:  # Bush A (bottom-left)
        return (0.015, 0.015, 0.485, 0.485)
    else:  # Bush B (bottom-right)
        return (0.515, 0.015, 0.985, 0.485)


def _make_leaf_mesh(name, clusters, seed, card_count_per_cluster, card_size, uv_quads):
    rng = np.random.default_rng(seed)
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    col_layer = bm.loops.layers.color.new("Color")

    all_centers = [c[0] for c in clusters]
    crown_mid = sum(all_centers, Vector((0, 0, 0))) / len(all_centers)
    all_pts = []
    placed = []
    for c_pos, c_rad in clusters:
        n_cards = max(5, int(round(card_count_per_cluster * (c_rad / 1.25))))
        for i in range(n_cards):
            shell = rng.uniform(0.30, 1.0) if i % 4 != 0 else rng.uniform(0.05, 0.45)
            theta = rng.uniform(0, 2 * math.pi)
            phi = math.acos(np.clip(rng.uniform(-0.72, 1.0), -1.0, 1.0))
            d = Vector((math.sin(phi) * math.cos(theta), math.sin(phi) * math.sin(theta), math.cos(phi) * 0.85))
            pos = c_pos + d * (c_rad * shell)
            out_dir = (pos - crown_mid)
            if out_dir.length < 0.05:
                out_dir = d
            out_dir.normalize()
            jitter = Vector((rng.uniform(-0.65, 0.65), rng.uniform(-0.65, 0.65), rng.uniform(-0.4, 0.55)))
            fwd = (out_dir + jitter).normalized()
            up_h = Vector((rng.uniform(-0.55, 0.55), rng.uniform(-0.55, 0.55), 1.0)).normalized()
            sw = rng.uniform(card_size[0], card_size[1])
            sh = sw * rng.uniform(0.92, 1.15)
            uv_box = _uv_quadrant(int(rng.choice(uv_quads)))
            placed.append((pos, fwd, up_h, sw, sh, sw * 0.20, uv_box, float(rng.uniform(0.90, 1.08))))
            all_pts.append(pos)

    xs = [p.x for p in all_pts]
    ys = [p.y for p in all_pts]
    zs = [p.z for p in all_pts]
    z_lo, z_hi = min(zs) - 0.3, max(zs) + 0.3
    max_r = max((p - crown_mid).length for p in all_pts) + 0.2

    for pos, fwd, up_h, sw, sh, bend, uv_box, jit in placed:
        h_norm = np.clip((pos.z - z_lo) / max(z_hi - z_lo, 0.1), 0.0, 1.0)
        r_norm = np.clip((pos - crown_mid).length / max(max_r, 0.1), 0.0, 1.0)
        ao = (0.32 + 0.42 * h_norm + 0.30 * (r_norm ** 1.15)) * jit
        ao = float(np.clip(ao, 0.26, 1.0))
        _add_card(bm, uv_layer, col_layer, pos, fwd, up_h, sw, sh, bend, uv_box, (ao, ao, ao, 1.0))

    me = bpy.data.meshes.new(name + "_Leaves")
    bm.to_mesh(me)
    bm.free()
    leaf_ob = bpy.data.objects.new(name + "_Leaves", me)
    bpy.context.scene.collection.objects.link(leaf_ob)

    span = Vector((max(xs) - min(xs) + 1.2, max(ys) - min(ys) + 1.2, max(zs) - min(zs) + 1.2)) * 0.55
    sph_center = Vector(((min(xs) + max(xs)) * 0.5, (min(ys) + max(ys)) * 0.5, (min(zs) + max(zs)) * 0.5 - 0.45))
    _transfer_sphere_normals(leaf_ob, sph_center, span)
    return leaf_ob


def _join_materials(name, bark_ob, leaf_ob, bark_mat, leaf_mat):
    bark_ob.data.materials.clear()
    bark_ob.data.materials.append(bark_mat)
    if leaf_ob is None:
        bark_ob.name = name
        bark_ob.data.name = name
        return bark_ob
    leaf_ob.data.materials.clear()
    leaf_ob.data.materials.append(leaf_mat)
    bpy.ops.object.select_all(action="DESELECT")
    bark_ob.select_set(True)
    leaf_ob.select_set(True)
    bpy.context.view_layer.objects.active = bark_ob
    bpy.ops.object.join()
    ob = bpy.context.active_object
    ob.name = name
    ob.data.name = name
    return ob


def _make_bush(name, q_idx, count, radius, height, seed, leaf_mat):
    rng = np.random.default_rng(seed)
    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    col_layer = bm.loops.layers.color.new("Color")
    uv_box = _uv_quadrant(q_idx)

    for i in range(count):
        ang = i * (2 * math.pi / count) + rng.uniform(-0.26, 0.26)
        ring = 0.0 if i < 4 else rng.uniform(0.28, 0.68)
        dist = radius * ring
        cx = math.cos(ang) * dist
        cy = math.sin(ang) * dist
        sw = rng.uniform(0.95, 1.38) * radius
        sh = rng.uniform(0.76, 1.05) * height
        cz = sh * (0.46 if ring < 0.2 else 0.34) - 0.08
        # Lean outer shrub cards gracefully outward for a lush dome silhouette
        tilt = 0.12 if ring < 0.2 else rng.uniform(0.45, 0.82)
        out = Vector((math.cos(ang), math.sin(ang), rng.uniform(0.15, 0.45))).normalized()
        up_h = Vector((math.cos(ang) * tilt, math.sin(ang) * tilt, 1.0)).normalized()
        jit = float(rng.uniform(0.84, 1.06))
        ao_b = float(np.clip(0.55 + 0.38 * ring, 0.48, 0.96)) * jit
        _add_card(bm, uv_layer, col_layer, Vector((cx, cy, cz)), out, up_h, sw, sh, sw * 0.22, uv_box, (ao_b, ao_b, ao_b, 1.0))

    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.data.materials.clear()
    ob.data.materials.append(leaf_mat)
    _transfer_sphere_normals(ob, Vector((0.0, 0.0, height * 0.25)), Vector((radius * 1.3, radius * 1.3, height * 1.15)))
    col_attr = ob.data.color_attributes["Color"]
    for lp in ob.data.loops:
        v = ob.data.vertices[lp.vertex_index].co
        ht = float(np.clip(v.z / max(height, 0.1), 0.0, 1.0))
        ao = float(np.clip(0.42 + 0.58 * ht, 0.36, 1.0))
        prev = col_attr.data[lp.index].color
        col_attr.data[lp.index].color = (prev[0] * ao, prev[1] * ao, prev[2] * ao, 1.0)
    return ob


# ---------------------------------------------------------------------------
# Phase 5.18: Square 1:1 billboard rasterizer (zero aspect distortion!)
# ---------------------------------------------------------------------------

def _bake_billboard_tile(ob, side_px, atlas_rgba, bark_rgba):
    """Render one hero tree into a square (side_px x side_px) RGBA tile with locked 1:1 aspect ratio."""
    me = ob.data
    me.calc_loop_triangles()
    verts = np.array([v.co[:] for v in me.vertices], dtype=np.float32)
    z_min = float(min(0.0, verts[:, 2].min()))
    z_max = float(verts[:, 2].max())
    half_x_raw = max(abs(float(verts[:, 0].min())), abs(float(verts[:, 0].max())), abs(float(verts[:, 1].min())), abs(float(verts[:, 1].max())))
    height = max(z_max - z_min, 0.1)
    # Unified square view span so trees keep exact natural proportions
    span = max(half_x_raw * 2.12, height * 1.06)
    half_x = span * 0.5
    view_h = span

    tile = np.zeros((side_px, side_px, 4), dtype=np.float32)
    zbuf = np.full((side_px, side_px), -1e9, dtype=np.float32)

    uv_data = me.uv_layers.active.data
    col_data = me.color_attributes["Color"].data
    mats = [m.name if m else "" for m in me.materials]

    def sample(tex, u, v):
        th, tw = tex.shape[:2]
        ix = np.clip((np.mod(u, 1.0) * (tw - 1)).astype(np.int32), 0, tw - 1)
        iy = np.clip(((1.0 - np.mod(v, 1.0)) * (th - 1)).astype(np.int32), 0, th - 1)
        return tex[iy, ix]

    for tri in me.loop_triangles:
        is_leaf = "Leaf" in mats[tri.material_index] or "Leaves" in mats[tri.material_index]
        tex = atlas_rgba if is_leaf else bark_rgba
        pts = np.array([me.vertices[vi].co[:] for vi in tri.vertices], dtype=np.float32)
        uvs = np.array([uv_data[li].uv[:] for li in tri.loops], dtype=np.float32)
        cols = np.array([col_data[li].color[:3] for li in tri.loops], dtype=np.float32)

        sx = (pts[:, 0] / span + 0.5) * (side_px - 1)
        sy = (1.0 - (pts[:, 2] - z_min) / view_h) * (side_px - 1)
        sz = pts[:, 1]

        x0 = max(0, int(math.floor(sx.min())))
        x1 = min(side_px - 1, int(math.ceil(sx.max())))
        y0 = max(0, int(math.floor(sy.min())))
        y1 = min(side_px - 1, int(math.ceil(sy.max())))
        if x1 < x0 or y1 < y0:
            continue

        denom = (sy[1] - sy[2]) * (sx[0] - sx[2]) + (sx[2] - sx[1]) * (sy[0] - sy[2])
        if abs(denom) < 1e-6:
            continue

        gy, gx = np.mgrid[y0:y1 + 1, x0:x1 + 1]
        w0 = ((sy[1] - sy[2]) * (gx - sx[2]) + (sx[2] - sx[1]) * (gy - sy[2])) / denom
        w1 = ((sy[2] - sy[0]) * (gx - sx[2]) + (sx[0] - sx[2]) * (gy - sy[2])) / denom
        w2 = 1.0 - w0 - w1
        inside = (w0 >= -0.01) & (w1 >= -0.01) & (w2 >= -0.01)
        if not inside.any():
            continue

        depth = w0 * sz[0] + w1 * sz[1] + w2 * sz[2]
        z_slice = zbuf[y0:y1 + 1, x0:x1 + 1]
        vis = inside & (depth > z_slice)
        if not vis.any():
            continue

        u = w0[vis] * uvs[0, 0] + w1[vis] * uvs[1, 0] + w2[vis] * uvs[2, 0]
        v = w0[vis] * uvs[0, 1] + w1[vis] * uvs[1, 1] + w2[vis] * uvs[2, 1]
        samp = sample(tex, u, v)
        keep = samp[:, 3] >= 0.42 if is_leaf else np.ones(len(u), dtype=bool)
        if not keep.any():
            continue

        vc = (w0[vis][:, None] * cols[0] + w1[vis][:, None] * cols[1] + w2[vis][:, None] * cols[2])[keep]
        rgb = samp[keep, :3] * vc
        if is_leaf:
            rgb = rgb * np.array([0.84, 1.0, 0.80], dtype=np.float32)
        else:
            rgb = rgb * np.array([1.0, 0.85, 0.76], dtype=np.float32)

        ys_i, xs_i = np.where(vis)
        ys_k = ys_i[keep] + y0
        xs_k = xs_i[keep] + x0
        zbuf[ys_k, xs_k] = depth[vis][keep]
        tile[ys_k, xs_k, :3] = np.clip(rgb, 0.0, 1.0)
        tile[ys_k, xs_k, 3] = 1.0

    # keep 6 px clean edge inside tile
    pad = 6
    tile[:pad, :, 3] = 0.0
    tile[-pad:, :, 3] = 0.0
    tile[:, :pad, 3] = 0.0
    tile[:, -pad:, 3] = 0.0
    return tile, half_x, z_min, z_min + view_h


def _make_billboard_mesh(name, slot, half_x, z_min, z_max, mat):
    """2x2 atlas layout: slot 0=TL, 1=TR, 2=BL, 3=BR (Blender UV v=0 bottom, v=1 top)."""
    col = slot % 2
    row = slot // 2
    u0 = col * 0.5 + 0.01
    u1 = (col + 1) * 0.5 - 0.01
    v1 = 1.0 - row * 0.5 - 0.01
    v0 = 1.0 - (row + 1) * 0.5 + 0.01

    bm = bmesh.new()
    uv_layer = bm.loops.layers.uv.new("UVMap")
    for ang in (0.0, math.pi * 0.5):
        dx = math.cos(ang) * half_x
        dy = math.sin(ang) * half_x
        a = bm.verts.new((-dx, -dy, z_min))
        b = bm.verts.new((dx, dy, z_min))
        c = bm.verts.new((dx, dy, z_max))
        d = bm.verts.new((-dx, -dy, z_max))
        f = bm.faces.new((a, b, c, d))
        f.smooth = True
        for loop, uv in zip(f.loops, ((u0, v0), (u1, v0), (u1, v1), (u0, v1))):
            loop[uv_layer].uv = uv
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.data.materials.append(mat)
    return ob


# ---------------------------------------------------------------------------
# Tree & bush definitions
# ---------------------------------------------------------------------------

TREE_SPECS = [
    dict(
        name="Tree0",
        seed=10,
        r_base=0.25, r_top=0.055,
        trunk=[Vector((0.0, 0.0, -0.18)), Vector((0.06, -0.04, 1.15)), Vector((-0.07, 0.05, 2.45)), Vector((0.03, -0.02, 3.85)), Vector((0.01, 0.03, 5.05))],
        branches=[
            ([Vector((0.00, 0.00, 2.35)), Vector((0.85, 0.38, 2.95)), Vector((1.72, 0.55, 3.70))], 0.11, 0.024, 6),
            ([Vector((0.00, 0.00, 2.72)), Vector((-0.92, 0.55, 3.35)), Vector((-1.68, 1.05, 4.05))], 0.10, 0.022, 6),
            ([Vector((0.00, 0.00, 3.08)), Vector((-0.28, -1.02, 3.65)), Vector((-0.45, -1.78, 4.25))], 0.095, 0.022, 6),
            ([Vector((0.03, 0.01, 3.82)), Vector((0.68, -0.78, 4.35)), Vector((1.18, -1.25, 4.88))], 0.075, 0.018, 5),
            ([Vector((0.01, 0.04, 4.10)), Vector((-0.58, 0.18, 4.65)), Vector((-1.05, 0.25, 5.18))], 0.068, 0.018, 5),
            ([Vector((0.02, 0.05, 4.45)), Vector((0.30, 0.65, 5.00)), Vector((0.46, 1.08, 5.45))], 0.058, 0.016, 5),
        ],
        clusters=[
            (Vector((1.72, 0.55, 3.85)), 1.40),
            (Vector((-1.66, 1.02, 4.15)), 1.35),
            (Vector((-0.44, -1.72, 4.30)), 1.35),
            (Vector((1.12, -1.20, 4.92)), 1.28),
            (Vector((-0.98, 0.24, 5.22)), 1.28),
            (Vector((0.46, 1.02, 5.45)), 1.20),
            (Vector((0.04, 0.05, 5.15)), 1.52),
        ],
        cards_per_cluster=11,
        card_size=(1.28, 1.88),
        uv_quads=[0, 0, 1],
    ),
    dict(
        name="Tree1",
        seed=20,
        r_base=0.22, r_top=0.045,
        trunk=[Vector((0.0, 0.0, -0.18)), Vector((-0.08, 0.05, 1.35)), Vector((0.12, -0.06, 3.0)), Vector((-0.05, 0.04, 4.65)), Vector((0.04, 0.02, 6.15))],
        branches=[
            ([Vector((0.07, -0.03, 2.75)), Vector((0.76, -0.45, 3.35)), Vector((1.36, -0.78, 4.02))], 0.09, 0.022, 6),
            ([Vector((0.05, -0.02, 3.05)), Vector((-0.78, 0.48, 3.62)), Vector((-1.34, 0.85, 4.28))], 0.085, 0.020, 6),
            ([Vector((0.01, 0.01, 3.65)), Vector((0.16, 0.88, 4.22)), Vector((0.28, 1.42, 4.78))], 0.08, 0.018, 5),
            ([Vector((-0.03, 0.03, 4.25)), Vector((-0.65, -0.68, 4.78)), Vector((-1.05, -1.10, 5.28))], 0.07, 0.018, 5),
            ([Vector((0.00, 0.03, 4.90)), Vector((0.68, 0.40, 5.38)), Vector((1.05, 0.65, 5.82))], 0.06, 0.016, 5),
            ([Vector((0.03, 0.02, 5.45)), Vector((-0.42, 0.24, 5.95)), Vector((-0.65, 0.35, 6.32))], 0.05, 0.015, 5),
        ],
        clusters=[
            (Vector((1.32, -0.75, 4.10)), 1.30),
            (Vector((-1.28, 0.82, 4.35)), 1.28),
            (Vector((0.28, 1.38, 4.82)), 1.24),
            (Vector((-1.02, -1.06, 5.32)), 1.20),
            (Vector((1.00, 0.62, 5.82)), 1.15),
            (Vector((-0.60, 0.32, 6.32)), 1.10),
            (Vector((0.04, 0.02, 6.45)), 1.28),
            (Vector((0.00, 0.00, 4.95)), 1.36),
        ],
        cards_per_cluster=10,
        card_size=(1.15, 1.72),
        uv_quads=[1, 1, 0],
    ),
    dict(
        name="Tree2",
        seed=30,
        r_base=0.24, r_top=0.05,
        trunk=[Vector((0.0, 0.0, -0.18)), Vector((0.06, 0.04, 0.95)), Vector((0.09, -0.03, 2.05)), Vector((0.04, 0.02, 3.15)), Vector((0.01, 0.01, 4.00))],
        branches=[
            ([Vector((0.04, 0.00, 2.25)), Vector((1.15, 0.45, 2.85)), Vector((2.15, 0.72, 3.45))], 0.11, 0.024, 6),
            ([Vector((0.04, 0.00, 2.45)), Vector((-0.95, 0.75, 3.05)), Vector((-1.90, 1.28, 3.65))], 0.105, 0.022, 6),
            ([Vector((0.03, 0.01, 2.65)), Vector((-0.45, -1.12, 3.15)), Vector((-0.88, -2.02, 3.70))], 0.10, 0.022, 6),
            ([Vector((0.10, 0.02, 3.25)), Vector((0.92, -0.92, 3.68)), Vector((1.55, -1.48, 4.10))], 0.08, 0.018, 5),
            ([Vector((0.06, 0.02, 3.55)), Vector((-1.05, -0.18, 3.98)), Vector((-1.65, -0.28, 4.35))], 0.075, 0.018, 5),
        ],
        clusters=[
            (Vector((2.10, 0.70, 3.60)), 1.44),
            (Vector((-1.85, 1.25, 3.80)), 1.40),
            (Vector((-0.82, -1.95, 3.85)), 1.38),
            (Vector((1.50, -1.42, 4.20)), 1.28),
            (Vector((-1.60, -0.25, 4.45)), 1.26),
            (Vector((0.10, 0.05, 4.25)), 1.54),
        ],
        cards_per_cluster=12,
        card_size=(1.28, 1.92),
        uv_quads=[0, 1],
    ),
]

BARE_SPECS = [
    dict(
        name="Bare0",
        r_base=0.22, r_top=0.026,
        trunk=[Vector((0.0, 0.0, -0.18)), Vector((0.08, -0.05, 1.2)), Vector((-0.14, 0.10, 2.7)), Vector((0.08, -0.04, 4.2)), Vector((0.02, 0.06, 5.45))],
        branches=[
            ([Vector((-0.05, 0.04, 2.35)), Vector((0.78, 0.32, 3.05)), Vector((1.55, 0.50, 4.02))], 0.095, 0.016, 6),
            ([Vector((-0.02, 0.02, 2.80)), Vector((-0.88, 0.62, 3.45)), Vector((-1.55, 1.00, 4.30))], 0.09, 0.015, 6),
            ([Vector((0.01, -0.01, 3.20)), Vector((-0.25, -0.95, 3.80)), Vector((-0.42, -1.65, 4.58))], 0.08, 0.014, 5),
            ([Vector((0.05, -0.01, 3.90)), Vector((0.62, -0.72, 4.55)), Vector((1.05, -1.15, 5.20))], 0.065, 0.013, 5),
            ([Vector((0.03, 0.03, 4.40)), Vector((-0.52, 0.18, 5.05)), Vector((-0.90, 0.25, 5.65))], 0.055, 0.012, 5),
            ([Vector((0.78, 0.32, 3.05)), Vector((1.18, -0.35, 3.72)), Vector((1.42, -0.75, 4.38))], 0.045, 0.010, 5),
            ([Vector((-0.88, 0.62, 3.45)), Vector((-0.62, 1.15, 4.15)), Vector((-0.48, 1.50, 4.75))], 0.042, 0.010, 5),
        ],
    ),
    dict(
        name="Bare1",
        r_base=0.20, r_top=0.024,
        trunk=[Vector((0.0, 0.0, -0.18)), Vector((-0.10, 0.06, 1.05)), Vector((0.16, -0.08, 2.45)), Vector((-0.05, 0.04, 3.85)), Vector((0.10, -0.02, 4.95))],
        branches=[
            ([Vector((0.09, -0.05, 2.15)), Vector((0.95, -0.45, 2.75)), Vector((1.65, -0.75, 3.50))], 0.085, 0.015, 6),
            ([Vector((0.05, -0.02, 2.65)), Vector((-0.85, 0.55, 3.25)), Vector((-1.45, 0.90, 4.05))], 0.08, 0.014, 6),
            ([Vector((0.00, 0.01, 3.15)), Vector((0.22, 0.92, 3.75)), Vector((0.35, 1.45, 4.45))], 0.07, 0.013, 5),
            ([Vector((-0.02, 0.02, 3.75)), Vector((-0.58, -0.65, 4.32)), Vector((-0.95, -1.05, 4.95))], 0.06, 0.012, 5),
            ([Vector((0.95, -0.45, 2.75)), Vector((1.28, 0.25, 3.35)), Vector((1.48, 0.65, 3.95))], 0.042, 0.010, 5),
        ],
    ),
]


def _make_material(name, albedo_img, normal_img=None, alpha_cut=False):
    mat = bpy.data.materials.new(name)
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs["BSDF"], out.inputs["Surface"])

    tex = nt.nodes.new("ShaderNodeTexImage")
    tex.image = albedo_img
    if alpha_cut:
        vcol = nt.nodes.new("ShaderNodeVertexColor")
        vcol.layer_name = "Color"
        mul = nt.nodes.new("ShaderNodeMix")
        mul.data_type = "RGBA"
        mul.blend_type = "MULTIPLY"
        mul.inputs["Factor"].default_value = 1.0
        nt.links.new(tex.outputs["Color"], mul.inputs[6])
        nt.links.new(vcol.outputs["Color"], mul.inputs[7])
        nt.links.new(mul.outputs[2], bsdf.inputs["Base Color"])
        nt.links.new(tex.outputs["Alpha"], bsdf.inputs["Alpha"])
        bsdf.inputs["Roughness"].default_value = 0.85
        bsdf.inputs["Specular IOR Level"].default_value = 0.15
    else:
        nt.links.new(tex.outputs["Color"], bsdf.inputs["Base Color"])
        bsdf.inputs["Roughness"].default_value = 0.92
        bsdf.inputs["Specular IOR Level"].default_value = 0.10
        if normal_img is not None:
            ntex = nt.nodes.new("ShaderNodeTexImage")
            ntex.image = normal_img
            nmap = nt.nodes.new("ShaderNodeNormalMap")
            nmap.inputs["Strength"].default_value = 1.0
            nt.links.new(ntex.outputs["Color"], nmap.inputs["Color"])
            nt.links.new(nmap.outputs["Normal"], bsdf.inputs["Normal"])
    return mat


def main():
    bpy.ops.wm.read_factory_settings(use_empty=True)

    bark_albedo_img, bark_normal_img = make_bark_textures(512)
    foliage_img, atlas_rgba = make_foliage_atlas(1024)

    ba_px = np.array(bark_albedo_img.pixels[:], dtype=np.float32).reshape(512, 512, 4)
    bark_rgba = np.flipud(ba_px)

    bark_mat = _make_material("Bark", bark_albedo_img, bark_normal_img, alpha_cut=False)
    leaf_mat = _make_material("Leaves", foliage_img, None, alpha_cut=True)

    exported = []
    bb_sources = []

    for spec in TREE_SPECS:
        bark_ob = _make_bark_mesh(spec["name"], spec)
        leaf_ob = _make_leaf_mesh(
            spec["name"], spec["clusters"], spec["seed"],
            spec["cards_per_cluster"], spec["card_size"], spec["uv_quads"],
        )
        tree_ob = _join_materials(spec["name"], bark_ob, leaf_ob, bark_mat, leaf_mat)
        exported.append(tree_ob)
        bb_sources.append(tree_ob)
        tris = sum(max(0, len(p.vertices) - 2) for p in tree_ob.data.polygons)
        print(f"HERO {tree_ob.name}: {tris} tris, mats={[m.name for m in tree_ob.data.materials]}")

    for spec in BARE_SPECS:
        bark_ob = _make_bark_mesh(spec["name"], spec)
        bare_ob = _join_materials(spec["name"], bark_ob, None, bark_mat, leaf_mat)
        exported.append(bare_ob)
        if spec["name"] == "Bare0":
            bb_sources.append(bare_ob)
        tris = sum(max(0, len(p.vertices) - 2) for p in bare_ob.data.polygons)
        print(f"BARE {bare_ob.name}: {tris} tris")

    # Make trunks cleanly anchored through center of branches
    for spec in TREE_SPECS:
        pass
    for nm, q_idx, cnt, rad, ht, seed in (
        ("Bush0", 2, 16, 1.05, 1.05, 70),
        ("Bush1", 3, 12, 0.98, 0.96, 80),
    ):
        b_ob = _make_bush(nm, q_idx, cnt, rad, ht, seed, leaf_mat)
        exported.append(b_ob)
        tris = sum(max(0, len(p.vertices) - 2) for p in b_ob.data.polygons)
        print(f"BUSH {b_ob.name}: {tris} tris")

    # 2x2 square billboard atlas (1024x1024 -> 4 x 512x512 crisp square tiles)
    side_px = 512
    bb_atlas = np.zeros((side_px * 2, side_px * 2, 4), dtype=np.float32)
    bb_dims = []
    for slot, src_ob in enumerate(bb_sources):
        tile, hx, zmin, zmax = _bake_billboard_tile(src_ob, side_px, atlas_rgba, bark_rgba)
        col = slot % 2
        row = slot // 2
        bb_atlas[row * side_px:(row + 1) * side_px, col * side_px:(col + 1) * side_px] = tile
        bb_dims.append((slot, src_ob.name, hx, zmin, zmax))
        print(f"BILLBOARD {src_ob.name}: half_x={hx:.2f} z=[{zmin:.2f}, {zmax:.2f}] opaque={(tile[...,3]>0.5).sum()}")

    bb_atlas = _dilate_rgba(bb_atlas, passes=16)
    bb_img = _save_png(os.path.join(OUT_DIR, "tree_billboards.png"), bb_atlas, non_color=False)
    bb_mat = _make_material("Billboard", bb_img, None, alpha_cut=True)

    for slot, src_name, hx, zmin, zmax in bb_dims:
        bname = "BillboardBare0" if src_name == "Bare0" else f"Billboard{slot}"
        bob = _make_billboard_mesh(bname, slot, hx, zmin, zmax, bb_mat)
        exported.append(bob)

    bpy.ops.object.select_all(action="DESELECT")
    for ob in exported:
        ob.select_set(True)
    glb_path = os.path.join(OUT_DIR, "hero_trees.glb")
    bpy.ops.export_scene.gltf(
        filepath=glb_path,
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_normals=True,
        export_tangents=False,
        export_texcoords=True,
        export_attributes=True,
        export_vertex_color="ACTIVE",
        export_materials="EXPORT",
        export_image_format="NONE",
    )
    print(f"EXPORTED {glb_path}")


if __name__ == "__main__":
    main()
