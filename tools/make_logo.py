"""The game's logo, drawn from code: assets/logo/ (launcher icons and the pictures of the intro).  python3 tools/make_logo.py
The game's own SHAHEEN V12 at night with its headlights on; models/logo_car.py renders it."""
import math
import os
import random
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageOps

OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "logo")
S = 1728  # drawn at 4 x the 432 of an adaptive icon
WIDE = 0.555  # the car's width: inside the circle that every launcher shows


def background():
    """Near black, with a red light behind the car. Noise hides the steps of so dark a gradient."""
    n = 432
    im = Image.new("RGB", (n, n))
    px = im.load()
    rnd = random.Random(1)
    for y in range(n):
        for x in range(n):
            k = math.exp(-(((x / n - 0.5) / 0.23) ** 2 + ((y / n - 0.44) / 0.21) ** 2)) * 0.46
            v = y / n
            base = (6 + 16 * v, 8 + 18 * v, 14 + 24 * v)
            px[x, y] = tuple(int(c * (1 - k) + r * k + rnd.random()) for c, r in zip(base, (200, 20, 25)))
    return im.resize((S, S), Image.BICUBIC)


def car(width):
    """The render of models/logo_car.py on nothing: its clean right half on both sides, with the badge as it is."""
    a = Image.open(os.path.join(os.path.dirname(__file__), "logo_car.png")).convert("RGBA")
    w, h = a.size
    half = a.crop((w // 2, 0, w, h))
    im = Image.new("RGBA", a.size)
    im.paste(half, (w // 2, 0))
    im.paste(ImageOps.mirror(half), (0, 0))
    badge = Image.new("L", a.size, 0)
    ImageDraw.Draw(badge).ellipse((w // 2 - 42, 740, w // 2 + 42, 800), fill=255)
    im = Image.composite(a, im, badge.filter(ImageFilter.GaussianBlur(3)))
    im = im.crop(im.getbbox())
    return im.resize((width, int(im.height * width / im.width)), Image.LANCZOS)


def foreground():
    im = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    c = car(int(S * WIDE))
    x, y = (S - c.width) // 2, int(S * 0.635) - c.height
    shade = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shade).ellipse((x, y + c.height - 50, x + c.width, y + c.height + 36), fill=(0, 0, 0, 220))
    im.alpha_composite(shade.filter(ImageFilter.GaussianBlur(22)))
    im.alpha_composite(c, (x, y))
    for r, alpha in ((70, 90), (30, 110)):  # the headlights shine
        glow = Image.new("RGBA", (S, S), (205, 225, 255, 0))
        for side in (-1, 1):
            at, high = S / 2 + side * c.width * 0.335, y + c.height * 0.55
            ImageDraw.Draw(glow).ellipse((at - r, high - r, at + r, high + r), fill=(205, 225, 255, alpha))
        im.alpha_composite(glow.filter(ImageFilter.GaussianBlur(r * 0.6)))
    return im


def monochrome():
    """For themed icons, where only the opacity counts: the bright parts of the car."""
    im = Image.new("RGBA", (S, S), (255, 255, 255, 0))
    c = car(int(S * WIDE))
    a = ImageChops.multiply(c.getchannel("A"), c.convert("L").point(lambda v: min(255, 50 + v * 2)))
    white = Image.new("RGBA", c.size, (255, 255, 255, 255))
    white.putalpha(a)
    im.paste(white, ((S - c.width) // 2, int(S * 0.635) - c.height))
    return im


def intro():
    """For scripts/intro.gd: the car as it is, and only its headlights with their shine, which light up first."""
    c = car(1454)
    r, g, b, a = c.split()
    lamp = ImageChops.multiply(ImageChops.darker(ImageChops.darker(r, g), b).point(lambda v: 255 if v > 247 else 0), a)
    only = Image.new("L", c.size, 0)  # white elsewhere on the car is not a lamp
    for x in (90, c.width - 380):
        only.paste(255, (x, 280, x + 290, 600))
    lamp = ImageChops.multiply(lamp, only)
    pad = 160
    wide = Image.new("L", (c.width + 2 * pad, c.height + 2 * pad), 0)
    wide.paste(lamp, (pad, pad))
    shine = ImageChops.lighter(wide.filter(ImageFilter.GaussianBlur(60)).point(lambda v: min(255, int(v * 1.1))), wide.filter(ImageFilter.GaussianBlur(14)).point(lambda v: int(v * 0.8)))
    lights = Image.new("RGBA", wide.size, (215, 230, 255, 0))
    lights.putalpha(ImageChops.lighter(shine, wide.filter(ImageFilter.GaussianBlur(1))))
    full = Image.new("RGBA", wide.size, (0, 0, 0, 0))
    full.paste(c, (pad, pad))
    return full, lights


def composite():
    """What a launcher shows of the two adaptive layers: their middle two thirds."""
    im = background().convert("RGBA")
    im.alpha_composite(foreground())
    cut = S // 6
    return im.crop((cut, cut, S - cut, S - cut))


def main():
    os.makedirs(OUT, exist_ok=True)

    def save(im, name, size=None):
        (im.resize((size, size), Image.LANCZOS) if size else im).save(os.path.join(OUT, name), optimize=True)

    save(background(), "adaptive_background.png", 432)
    save(foreground(), "adaptive_foreground.png", 432)
    save(monochrome(), "adaptive_monochrome.png", 432)
    square = composite().resize((768, 768), Image.LANCZOS)
    corners = Image.new("L", (768, 768), 0)
    ImageDraw.Draw(corners).rounded_rectangle([0, 0, 767, 767], 150, fill=255)
    square.putalpha(corners)
    save(square, "icon.png", 192)
    save(Image.new("RGBA", (432, 432), (0, 0, 0, 0)), "empty.png")  # Android's own splash: only black
    for im, name in zip(intro(), ("intro_car.png", "intro_lights.png")):
        save(im, name)


if __name__ == "__main__":
    main()
