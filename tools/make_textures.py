#!/usr/bin/env python3
"""Packs downloaded CC0 photos (assets/textures/SOURCES.md) into the textures of the game.

python3 tools/make_textures.py <folder with the downloads>
sky_day.png, sky_dusk.png, sky_night.png: the upper half of a panorama each. The game's own sun and moon light the scene, so the
sun in the photo is cut down to a bright cloud, and of the night only the stars and the Milky Way stay, not the towns' glow.
asphalt.png: r, g slope to world x and z, b roughness, a brightness (0.5 = the average): one look-up on the phone instead of three.
"""
import os
import re
import sys

import numpy as np
from PIL import Image

SRC = sys.argv[1]
STEEPER = 6.0  # the slopes are slight: use the whole range of the 8 bits, the shader scales them (bump_amt)
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "textures")


def read(name, mode):
    return np.asarray(Image.open(os.path.join(SRC, name)).convert(mode), dtype=np.float32) / 255.0


def spread(a, lo, hi):  # the middle 98 % of a over lo..hi
    p, q = np.percentile(a, [1, 99])
    return np.clip(lo + (a - p) / (q - p) * (hi - lo), 0, 1)


light = (read("clean_asphalt_Diffuse.jpg", "RGB") ** 2.2).mean(2)
slope = read("clean_asphalt_nor_gl.jpg", "RGB")
rough = read("clean_asphalt_Rough.jpg", "L")
slope = np.clip(0.5 + (slope - 0.5) * STEEPER, 0, 1)
out = np.dstack([slope[..., 0], 1.0 - slope[..., 1], spread(rough, 0, 1), np.clip(light / light.mean() * 0.5, 0, 1)])  # OpenGL's y points up the picture: -z
assert abs(out[..., :2].mean() - 0.5) < 0.02 and abs(out[..., 3].mean() - 0.5) < 0.02
Image.fromarray((out * 255 + 0.5).astype(np.uint8), "RGBA").save(os.path.join(OUT, "asphalt.png"))
print("asphalt.png", out.shape, "slope spread", out[..., 0].std().round(3), "brightness spread", out[..., 3].std().round(3))


# ---------------- Skies ----------------
def hdr(name):  # Radiance RGBE, run-length coded, as linear light
    f = open(os.path.join(SRC, name), "rb").read()
    m = re.search(rb"\n\n-Y (\d+) \+X (\d+)\n", f)
    h, w = int(m[1]), int(m[2])
    d = np.frombuffer(f, np.uint8, offset=m.end())
    out = np.zeros((h, w, 4), np.uint8)
    i = 0
    for y in range(h):
        assert d[i] == 2 and d[i + 1] == 2, "not run-length coded"
        i += 4
        for c in range(4):
            x = 0
            while x < w:
                n = int(d[i])
                i += 1
                if n > 128:
                    n -= 128
                    out[y, x:x + n, c] = d[i]
                    i += 1
                else:
                    out[y, x:x + n, c] = d[i:i + n]
                    i += n
                x += n
    return (out[..., :3] * np.ldexp(1.0, out[..., 3].astype(np.int32) - 136)[..., None])[:h // 2]


def blur(a, r):  # twice the mean of a box of r pixels to every side; goes round the horizon
    for axis, mode in ((0, "edge"), (1, "wrap")) * 2:
        pad = [(r + 1, r) if k == axis else (0, 0) for k in range(3)]
        s = np.pad(a, pad, mode=mode).cumsum(axis)
        n = a.shape[axis]
        a = (s.take(range(2 * r + 1, 2 * r + 1 + n), axis) - s.take(range(n), axis)) / (2 * r + 1)
    return a


def save(name, a, top):  # top: the light that white stands for; the sky's shader (main.gd) multiplies with it
    a = np.clip(a / top, 0, 1)
    a = np.where(a < 0.0031308, a * 12.92, 1.055 * a ** (1 / 2.4) - 0.055)
    Image.fromarray((a * 255 + 0.5).astype(np.uint8), "RGB").save(os.path.join(OUT, name))
    print(name, a.shape, "mean", a.mean((0, 1)).round(3))


def richer(a, by):  # the haze of the photo out of the colours
    grey = a.mean(2, keepdims=True)
    return np.clip(grey + (a - grey) * by, 0, None)


day = richer(hdr("kloofendal_48d_partly_cloudy_puresky.hdr"), 1.45)
save("sky_day.png", 1.6 * (1 - np.exp(-day / 1.6)), 1.6)
dusk = richer(hdr("kloppenheim_06_puresky.hdr"), 1.5) * 0.6
save("sky_dusk.png", 2.0 * (1 - np.exp(-dusk / 2.0)), 2.0)
night = hdr("qwantani_night_puresky.hdr")
wide, mid = blur(night, 90), blur(night, 10)
clear = np.clip((2.2 - wide.mean(2)) / 1.4, 0, 1)[..., None]  # 0 where a town shines
up = (1 - np.arange(night.shape[0]) / night.shape[0])[:, None, None]
stars = np.clip(night - mid - 0.12, 0, 3) * clear * np.clip(up * 6, 0, 1) * 0.35
milky = np.clip(mid - wide, 0, 0.22) * clear * 0.12
air = np.array([0.030, 0.050, 0.105]) * (1 - up) ** 2 + np.array([0.007, 0.013, 0.036]) * (1 - (1 - up) ** 2)
save("sky_night.png", air + milky + stars, 0.5)
