# Draws the textures of the traffic: assets/traffic/<name>.png. traffic_cars.py starts it, Blender has no Pillow.
#   python3 models/traffic_art.py car sedan ...
# Alpha: 0 = takes the paint of the vehicle (times the grey drawn here), half = glass, chrome and lamps (shiny), full = matt.
# No maker's names or badges; the number plates are made up.
import math
import os
import random
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from traffic_specs import CARS, layout  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "traffic")
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSansCondensed-Bold.ttf"
SS = 3  # drawn so much larger, then made smaller
PAINT, SHINY, MATT = 0, 128, 255
GAP = (52, 53, 56)


def soft(pts, r):  # rounds the corners of a polygon, r: how far from the corner the bend begins
    out = []
    for a, b, c in zip(pts[-1:] + pts[:-1], pts, pts[1:] + pts[:1]):
        ends = [tuple(b[k] + (q[k] - b[k]) * min(r / max(math.dist(q, b), 1e-6), .45) for k in (0, 1)) for q in (a, c)]
        for t in (0, .25, .5, .75, 1):
            out.append(tuple(ends[0][k] * (1 - t) ** 2 + 2 * b[k] * t * (1 - t) + ends[1][k] * t * t for k in (0, 1)))
    return out


class Art:
    def __init__(self, name):
        self.l = layout(name)
        self.s, self.name = self.l.s, name
        n = self.l.SIZE * SS
        self.img, self.a = Image.new("RGB", (n, n), (236, 236, 236)), Image.new("L", (n, n), 0)
        self.d, self.da = ImageDraw.Draw(self.img), ImageDraw.Draw(self.a)
        self.on = "side"

    def px(self, p):
        q = self.l.tile(self.on, *p) if self.on in self.l.tiles else self.l.view(self.on, *p)
        return q[0] * SS, q[1] * SS

    def k(self, metres):  # a length in pixels
        return metres * (self.l.tiles[self.on][3] if self.on in self.l.tiles else self.l.k) * SS

    def poly(self, pts, c, look=MATT, r=0):
        q = [self.px(p) for p in (soft(list(pts), r) if r else pts)]
        self.d.polygon(q, fill=c)
        self.da.polygon(q, fill=look)
        return q

    def line(self, pts, w, c=GAP, look=PAINT, r=0, closed=False):
        pts = list(pts)
        if r:
            pts = soft(pts, r) if closed else pts
        q = [self.px(p) for p in pts]
        if closed:
            q.append(q[0])
        w = max(int(self.k(w)), 1)
        for d, f in ((self.d, c), (self.da, look)):
            d.line(q, fill=f, width=w, joint="curve")

    def dot(self, p, r, c, look=MATT, flat=1.0):
        x, y = self.px(p)
        r = self.k(r)
        for d, f in ((self.d, c), (self.da, look)):
            d.ellipse((x - r, y - r * flat, x + r, y + r * flat), fill=f)

    def rect(self, a, b, c, look=MATT, r=0):
        self.poly([(a[0], a[1]), (b[0], a[1]), (b[0], b[1]), (a[0], b[1])], c, look, r)

    def fade(self, pts, top, low, look=SHINY, r=0, slant=0):  # filled from `top` to `low`, with a streak of sky across it
        q = [self.px(p) for p in (soft(list(pts), r) if r else pts)]
        x0, y0, x1, y1 = (int(f(p[i] for p in q)) for f, i in ((min, 0), (min, 1), (max, 0), (max, 1)))
        w, h = max(x1 - x0, 1), max(y1 - y0, 1)
        tone = Image.linear_gradient("L").resize((w, h))
        fill = Image.composite(Image.new("RGB", (w, h), low), Image.new("RGB", (w, h), top), tone)
        if slant:
            glare = Image.new("L", (w, h), 0)
            g = ImageDraw.Draw(glare)
            for a, b, s in ((.12, .34, slant), (.40, .47, slant * .7)):
                g.polygon([(w * a + h * .7, 0), (w * b + h * .7, 0), (w * b, h), (w * a, h)], fill=int(s))
            fill = Image.composite(Image.new("RGB", (w, h), (196, 210, 222)), fill, glare.filter(ImageFilter.GaussianBlur(3)))
        m = Image.new("L", (w, h), 0)
        ImageDraw.Draw(m).polygon([(x - x0, y - y0) for x, y in q], fill=255)
        self.img.paste(fill, (x0, y0), m)
        self.da.polygon(q, fill=look)

    def text(self, at, s, high, c=(20, 20, 20), look=MATT, font=FONT, wide=None):
        x, y = self.px(at)
        f = ImageFont.truetype(font, max(int(self.k(high)), 6))
        for d, v in ((self.d, c), (self.da, look)):
            d.text((x, y), s, font=f, fill=v, anchor="mm")

    # ---- the whole car
    def glass(self, pts, r=.05, slant=70):
        self.poly(pts, (16, 17, 19), MATT, r)
        n = len(pts)
        cx, cy = sum(p[0] for p in pts) / n, sum(p[1] for p in pts) / n
        w, h = max(p[0] for p in pts) - min(p[0] for p in pts), max(p[1] for p in pts) - min(p[1] for p in pts)
        e = .016
        self.fade([(cx + (x - cx) * (1 - 2 * e / w), cy + (y - cy) * (1 - 2 * e / h)) for x, y in pts], (52, 64, 74), (24, 30, 36), SHINY, r, slant)

    def shade_side(self, z0, z1, low=.76):  # darker towards the road, and the dust of it
        s, l = self.s, self.l
        x, y, w, h = l.box["side"]
        for i in range(24):
            t = i / 24
            a, b = z0 + (z1 - z0) * t, z0 + (z1 - z0) * (t + 1 / 24)
            v = int(236 * (low + (1 - low) * t ** .6))
            self.rect((s.front + .02, a), (s.back - .02, b), (v, int(v * .995), int(v * .985)), PAINT)

    def crease(self, pts, w=.012):  # an edge pressed into the metal: lit above, dark below
        self.line([(f, z + w * .55) for f, z in pts], w, (250, 250, 250), PAINT)
        self.line([(f, z - w * .45) for f, z in pts], w, (198, 199, 202), PAINT)

    def handle(self, f, z, c=(24, 24, 26), look=MATT, w=.15):
        self.rect((f - w / 2, z - .028), (f + w / 2, z + .028), (150, 152, 156), PAINT, .02)
        self.rect((f - w / 2 + .008, z - .006), (f + w / 2 - .008, z + .022), c, look, .012)

    def arches(self, lip=.022, c=(18, 18, 19)):
        r0, _, r = self.s.spec["wheel"]
        for a in self.s.spec["axles"]:
            arc = [(a + (r + lip) * math.cos(t * math.pi / 24), r0 + (r + lip) * math.sin(t * math.pi / 24)) for t in range(-6, 31)]
            self.line([(a + (r + .05) * math.cos(t * math.pi / 24), r0 + (r + .05) * math.sin(t * math.pi / 24)) for t in range(-6, 31)], .012, (206, 207, 209), PAINT)
            self.poly(arc, c, MATT)

    def plate(self, text, band=(18, 104, 56), place="PAKISTAN"):
        self.on = "plate"
        self.rect((0, 0), (1, 1), (30, 30, 30))
        self.rect((.015, .04), (.985, .96), (240, 240, 236))
        self.rect((.02, .05), (.15, .95), band)
        self.text((.57, .60), text, .50 if len(text) < 8 else .44)
        self.text((.57, .17), place, .20)

    def badge(self, text, c):  # its own picture: the side view is mirrored on the right of the car
        self.on = "badge"
        self.rect((0, 0), (1, 1), (218, 217, 215), PAINT)
        self.text((.5, .5), text, .85, c, SHINY)

    def wheel(self, kind, c=(188, 191, 196), tile="wheel"):
        self.on = tile
        dark, o = (26, 27, 29), (.5, .5)
        self.dot(o, .5, (26, 26, 27))
        self.dot(o, .455, (36, 36, 37))
        self.dot(o, .44, (28, 28, 29))
        for t in range(60):  # letters and ribs of the tyre
            a = t * math.pi / 30
            if t % 15 < 6:
                self.line([(.5 + .405 * math.cos(a), .5 + .405 * math.sin(a)), (.5 + .425 * math.cos(a), .5 + .425 * math.sin(a))], .008, (52, 52, 53), MATT)
        self.dot(o, .345, (120, 122, 126), SHINY)
        self.dot(o, .33, c, SHINY)
        WHEELS[kind](self, c, dark)

    def pie(self, a0, a1, r0, r1, c, look=MATT, n=6):
        arc = [a0 + (a1 - a0) * i / n for i in range(n + 1)]
        self.poly([(.5 + r1 * math.cos(a), .5 + r1 * math.sin(a)) for a in arc] + [(.5 + r0 * math.cos(a), .5 + r0 * math.sin(a)) for a in reversed(arc)], c, look, .02)

    def save(self):
        l = self.l
        for name, c in l.INKS.items():
            x, y = l.ink(name)
            box = [v * SS for v in (x - 10, y - 9, x + 10, y + 9)]
            self.d.rectangle(box, fill=c[:3])
            self.da.rectangle(box, fill=c[3])
        size = (l.SIZE, l.SIZE)
        img = self.img.resize(size, Image.LANCZOS)
        img.putalpha(self.a.resize(size, Image.BOX))
        os.makedirs(OUT, exist_ok=True)
        img.save(os.path.join(OUT, self.name + ".png"))
        print("ART", self.name, "%.0f px per metre" % l.k)


def cap8(a, c, dark):  # plastic cover: eight windows round a flat middle
    for i in range(8):
        m = i * math.pi / 4 + .39
        a.pie(m - .20, m + .20, .205, .295, dark)
    for r, v in ((.19, 214), (.17, 178), (.05, 150)):
        a.dot((.5, .5), r, (v, v + 2, v + 6), SHINY)
    for i in range(4):
        a.dot((.5 + .11 * math.cos(i * math.pi / 2), .5 + .11 * math.sin(i * math.pi / 2)), .017, dark)


WHEELS = dict(cap8=cap8)


def lamp_glass(a, cells, back=(150, 154, 160), blink=0.0):  # a headlamp seen from the front; cells: (u, v, radius, "reflector" or "lens")
    a.on = "head"
    a.rect((0, 0), (1, 1), (34, 36, 40), SHINY)
    a.fade([(.02, .04), (.98, .04), (.98, .96), (.02, .96)], (226, 229, 232), back, SHINY)
    k = a.l.tiles["head"]
    for u, v, r, kind in cells:
        flat = 1.0
        a.dot((u, v), r, (92, 96, 102), SHINY, flat)
        a.dot((u, v), r * .9, (222, 225, 228), SHINY, flat)
        a.dot((u, v), r * .62, (160, 166, 172) if kind == "reflector" else (58, 66, 76), SHINY, flat)
        a.dot((u - r * .1 * k[3] / k[2], v + r * .12), r * .34, (250, 250, 244), SHINY, flat)
    if blink:
        a.fade([(1 - blink, .04), (.98, .04), (.98, .96), (1 - blink, .96)], (236, 196, 138), (212, 142, 74), SHINY)
        for i in range(1, 6):
            a.line([(1 - blink, i / 6), (.98, i / 6)], .012, (196, 140, 84), SHINY)
        a.line([(1 - blink, .02), (1 - blink, .98)], .03, (120, 122, 126), SHINY)


def tail(a, bands):  # rows of a tail lamp from below: (height, colour)
    a.on, v = "tail", 0.0
    for h, c in bands:
        a.fade([(0, v), (1, v), (1, v + h), (0, v + h)], tuple(min(int(x * 1.25) + 12, 255) for x in c), c, SHINY)
        for i in range(1, 9):
            a.line([(i / 9, v), (i / 9, v + h)], .006, tuple(int(x * .8) for x in c), SHINY)
        a.line([(0, v), (1, v)], .02, (60, 10, 12), SHINY)
        v += h


def pane(a, f0, f1, d0=0.0, d1=0.0, slant=60, drop=.088, low=.022):  # a side window between f0 and f1, under the roof and above the belt; d: its ends lean back
    s, up, n = a.s, [], 24
    for i in range(n + 1):
        f = f0 + d0 + (f1 + d1 - f0 - d0) * i / n
        z = s.roof(f) - drop
        if z > s.belt(f) + low + .02:
            up.append((f, z))
    foot = [(f1 + (f0 - f1) * i / 6, s.belt(f1 + (f0 - f1) * i / 6) + low) for i in range(7)]
    a.on = "side"
    a.glass(up + foot, .03, slant)


def visor(a, f0, f1, drop=.032, deep=.052):  # rain deflector over a side window
    a.on, fs = "side", [f0 + (f1 - f0) * i / 14 for i in range(15)]
    r = a.s.roof
    a.poly([(f, r(f) - drop) for f in fs] + [(f, r(f) - drop - deep) for f in reversed(fs)], (24, 25, 28), SHINY)
    a.line([(f, r(f) - drop - deep * .35) for f in fs], .008, (70, 74, 80), SHINY)


def doors(a, front, mid, back, top_b, sill=.235):  # the gaps of four doors: front hinge, middle post, end over the rear arch
    s = a.s
    ax, r = s.spec["axles"][1], s.spec["wheel"][2] + .07
    z0 = s.spec["wheel"][0]
    a.on = "side"
    a.line([(front - .06, s.belt(front) - .02), (front, .66), (front - .05, sill), (mid + .01, sill), (mid - .01, s.belt(mid) + .01)], .009)
    arc = [(ax + r * math.cos(t), z0 + r * math.sin(t)) for t in [.12 + i * .16 for i in range(6)]]
    a.line([(mid + .01, sill), (arc[0][0], sill)] + arc + [(back, s.belt(back) - .08), (back - .01, s.belt(back) + .01)], .009)
    a.line([(mid, s.belt(mid)), (top_b, s.roof(top_b) - .04)], .010)


def lids(a, nose, foot, w0, w1, boot=None, wipers=True, arms=((.30, -.12), (-.38, -.46))):
    # from above: the bonnet's gap, the windscreen (foot = (f, half width), top = ...), the boot
    s, r = a.s, a.s.spec["roof"]
    a.on = "top"
    (f0, x0), (f1, x1) = w0, w1
    curve_ = [(nose - .10 * (k / 4) ** 2 - (.10 if k == 4 else 0), foot * k / 4) for k in range(5)]
    a.line([(f0 + .02, -foot - .02), (nose - .55, -foot - .01)] + [(f, -x) for f, x in reversed(curve_)] + curve_[1:] + [(nose - .55, foot + .01), (f0 + .02, foot + .02)], .010)
    a.poly([(f0 + .10, -x0 - .10), (f0 + .10, x0 + .10), (f0 - .03, x0 + .06), (f0 - .03, -x0 - .06)], (24, 24, 26))
    a.glass([(f0, -x0), (f0, 0), (f0, x0), (f1 - .03, x1), (f1, 0), (f1 - .03, -x1)], .03, 60)
    a.rect((f1 + .12, -.09), (f1 + .05, .09), (62, 64, 68), SHINY, .02)
    for x, e in arms:
        a.line([(f0 + .02, x), (f0 - .08, x + e * .25), (f0 - .12, x + e)], .014, (13, 13, 14))
    for x in (-.52, .52):
        a.line([(f1 - .10, x), (-1.15, x)], .012, (192, 193, 196), PAINT)
    if boot:
        (g0, y0), (g1, y1), end = boot
        a.glass([(g0, -y0), (g0 + .03, 0), (g0, y0), (g1, y1), (g1 - .02, 0), (g1, -y1)], .04, 45)
        for i in range(1, 7):  # heater wires
            f = g0 + (g1 - g0) * i / 7
            a.line([(f, -y0 * .92), (f, y0 * .92)], .004, (58, 66, 74), SHINY)
        if end:
            a.line([(g1 - .08, -y1 - .03), (end, -y1 - .01), (end - .03, 0), (end, y1 + .01), (g1 - .08, y1 + .03)], .009)


def fog(a, x, z, r=.045):
    for s in (-1, 1):
        a.dot((s * x, z), r * 1.35, (30, 31, 33), SHINY)
        a.dot((s * x, z), r, (206, 210, 214), SHINY)
        a.dot((s * x, z + r * .2), r * .45, (248, 248, 244), SHINY)


def shut(a, z0, z1, w0, w1, bumper):  # the tail: the boot lid's edge, the bumper's upper edge and its dark lower part
    a.on = "rear"
    a.line([(-w1, z1), (-w0, z0), (w0, z0), (w1, z1)], .009)
    a.line([(-.86, bumper), (.86, bumper)], .008)


def car(a):  # sheet 01: a small five-door hatchback
    s = a.s
    a.shade_side(.19, .95)
    top = lambda f, d=.085: s.roof(f) - d  # noqa: E731
    line = lambda f, d=.022: s.belt(f) + d  # noqa: E731
    # windows: front door, rear door with its quarter light, behind the rear door
    a.on = "side"
    a.glass([(.62, line(.62)), (-.30, line(-.30)), (-.27, top(-.27)), (.06, top(.02, .10)), (.14, 1.19)], .05)
    a.glass([(-.40, line(-.40)), (-1.12, line(-1.12)), (-1.02, top(-1.02)), (-.37, top(-.37))], .05, 55)
    a.line([(-.98, line(-.98)), (-.90, top(-.90))], .022, (18, 18, 20))
    a.glass([(-1.20, line(-1.20)), (-1.70, line(-1.70)), (-1.44, top(-1.44)), (-1.10, top(-1.10))], .05, 40)
    a.poly([(.10, top(.0, .02)), (-.31, top(-.31, .02)), (-.31, top(-.31, .085)), (.02, top(-.05, .09)), (.36, 1.075), (.42, 1.075)], (22, 23, 26), SHINY)  # rain visors
    a.poly([(-.36, top(-.36, .02)), (-1.05, top(-1.05, .02)), (-1.05, top(-1.05, .08)), (-.36, top(-.36, .085))], (22, 23, 26), SHINY)
    a.crease([(1.75, .665), (1.2, .755), (.5, .795), (-1.0, .82), (-1.8, .83)], .010)
    for door in ([(.74, .88), (.80, .62), (.74, .24), (-.33, .24), (-.355, .90)], [(-.355, .24), (-.80, .24), (-.98, .60), (-1.13, .70), (-1.16, .92)]):
        a.line(door, .009)
    a.line([(-.355, .92), (-.335, 1.30)], .010)
    a.handle(-.20, .735)
    a.handle(-1.03, .755)
    a.poly([(.78, .455), (-.33, .47), (-.33, .52), (.70, .505)], (30, 30, 32), MATT, .03)
    a.poly([(-.38, .47), (-.86, .48), (-.88, .53), (-.38, .52)], (30, 30, 32), MATT, .03)
    a.line([(-1.36, .70), (-1.52, .70), (-1.52, .85), (-1.36, .85)], .007, (150, 151, 154), PAINT, .05, True)
    a.dot((.98, .66), .022, (236, 214, 170), SHINY, .8)
    a.badge("EURO II", (20, 110, 50))
    a.on = "side"
    a.line([(1.9, .30), (1.53, .30)], .006, (150, 151, 154), PAINT)
    a.line([(1.86, .545), (1.45, .60)], .007)  # bumpers
    a.line([(-1.52, .56), (-1.9, .57)], .007)
    a.arches()
    # from above: bonnet, windscreen with wipers, rear window
    a.on = "top"
    a.line([(.74, -.70), (1.2, -.68), (1.70, -.60), (1.80, -.40), (1.82, 0), (1.80, .40), (1.70, .60), (1.2, .68), (.74, .70)], .010)
    for x in (-.40, .40):
        a.line([(1.72, x), (.95, x * 1.18)], .010, (214, 215, 217), PAINT)
    a.poly([(.90, -.76), (.90, .76), (.74, .76), (.74, -.76)], (24, 24, 26))
    a.glass([(.80, -.665), (.80, 0), (.80, .665), (.13, .545), (.10, 0), (.13, -.545)], 0, 60)
    for x in (.28, -.42):
        a.line([(.80, x), (.70, x - .10), (.66, x - .46)], .014, (14, 14, 15))
        a.dot((.98, x * .5), .012, (20, 20, 22))
    a.rect((.20, -.10), (.13, .10), (60, 62, 64), SHINY, .02)
    for x in (-.50, .50):
        a.line([(.0, x), (-1.42, x)], .012, (190, 191, 194), PAINT)
    a.glass([(-1.52, -.52), (-1.52, .52), (-1.84, .62), (-1.84, -.62)], 0, 40)
    # nose
    a.on = "front"
    a.line([(-.63, .53), (-.55, .505), (.55, .505), (.63, .53)], .008)
    for x in (-1, 1):
        for i in range(2):
            for j in range(2):
                a.rect((x * (.09 + .24 * i), .30 + .075 * j), (x * (.30 + .24 * i), .355 + .075 * j), (22, 22, 24), MATT, .015)
    a.rect((-.72, .19), (.72, .24), (150, 150, 150), PAINT)
    # tail
    a.on = "rear"
    a.glass([(-.62, .945), (.62, .945), (.52, 1.27), (0, 1.29), (-.52, 1.27)], .06, 50)
    a.line([(-.05, .95), (-.42, .99)], .014, (14, 14, 15))
    a.line([(-.64, .92), (-.60, .56), (.60, .56), (.64, .92)], .009)
    a.poly([(-.30, .64), (.30, .64), (.33, .80), (-.33, .80)], (214, 215, 217), PAINT, .03)
    a.rect((-.78, .522), (.78, .53), GAP)
    a.rect((-.70, .30), (.70, .36), (40, 40, 42), MATT, .03)
    # lamps, grille, wheel
    lamp_glass(a, [(.36, .50, .40, "reflector")], blink=.34)
    tail(a, [(.333, (165, 14, 16)), (.334, (214, 104, 24)), (.333, (165, 14, 16))])
    a.on = "grille"
    a.rect((0, 0), (1, 1), (196, 199, 204), SHINY)
    a.poly([(.05, .86), (.95, .86), (.88, .14), (.12, .14)], (16, 16, 18))
    a.poly([(.04, .62), (.96, .62), (.93, .44), (.07, .44)], (190, 193, 198), SHINY)
    a.dot((.5, .5), .30, (206, 209, 214), SHINY)
    a.dot((.5, .5), .20, (120, 124, 130), SHINY)
    a.wheel("cap8")
    a.plate("BCL-524")


def spokes(n, wide, twin=0.0, r0=.09, r1=.325):  # n arms, their half width in radians at the rim; twin: a gap down the middle of each
    def draw(a, c, dark):
        a.dot((.5, .5), .305, dark)
        for i in range(n):
            m = i * math.tau / n + math.pi / 2
            a.pie(m - wide, m + wide, r0, r1, c, SHINY)
            a.pie(m - wide, m - wide * .72, r0, r1, tuple(int(v * .8) for v in c), SHINY)
            if twin:
                a.pie(m - twin, m + twin, r0 + .07, r1 - .03, dark)
        for r, v in ((.105, .92), (.05, .72)):
            a.dot((.5, .5), r, tuple(int(x * v) for x in c), SHINY)
        for i in range(5):
            t = i * math.tau / 5
            a.dot((.5 + .078 * math.cos(t), .5 + .078 * math.sin(t)), .011, dark)
    return draw


def swirl(n, wide, bend):  # arms that lean, light in front and dark behind
    def draw(a, c, dark):
        a.dot((.5, .5), .305, dark)
        for i in range(n):
            m = i * math.tau / n
            for w, k, col in ((wide, 1.0, c), (wide * .35, .8, (58, 60, 64))):
                p = [(.08, m - w * 1.6), (.20, m - w + bend * .4), (.325, m - w + bend), (.325, m + w + bend), (.20, m + w * .8 + bend * .4), (.08, m + w * 1.6)]
                a.poly([(.5 + r * math.cos(t), .5 + r * math.sin(t)) for r, t in p], col, SHINY, .01)
        a.dot((.5, .5), .075, c, SHINY)
        a.dot((.5, .5), .045, (70, 72, 76), SHINY)
    return draw


WHEELS.update(cover8=spokes(8, .20), split5=spokes(5, .34, .09), swirl5=swirl(5, .30, .28), five=spokes(5, .25))


def sedan(a):  # sheet 02
    a.on = "side"
    a.shade_side(.18, 1.05)
    pane(a, .98, -.02, -.02, -.05)
    pane(a, -.10, -.84, -.02, -.04, 45)
    pane(a, -.90, -1.42, -.03, .02, 30)
    visor(a, .30, -.06)
    visor(a, -.10, -1.02)
    a.line([(1.0, a.s.belt(1.0) + .012), (0, a.s.belt(0) + .012), (-1.45, a.s.belt(-1.45) + .012)], .014, (206, 210, 214), SHINY)
    a.crease([(1.7, .75), (.9, .80), (-1.0, .87), (-2.1, .90)])
    a.crease([(.85, .36), (-.85, .40)], .010)
    doors(a, .93, -.07, -1.20, -.09)
    for f in (.14, -.90):
        a.handle(f, .845 if f > 0 else .875, (246, 246, 246), PAINT, .19)
    a.line([(-1.50, .84), (-1.68, .84), (-1.68, .99), (-1.50, .99)], .007, (150, 151, 154), PAINT, .05, True)
    a.badge("1.6", (120, 124, 130))
    a.on = "side"
    a.line([(2.2, .56), (1.80, .62)], .007)
    a.line([(-1.75, .66), (-2.2, .68)], .007)
    a.arches()
    lids(a, 2.18, .72, (1.10, .72), (.24, .575), ((-1.17, .54), (-1.86, .66), -2.24))
    a.on = "front"  # the wide lower mouth with its dark corners
    a.poly([(-.735, .58), (-.68, .50), (-.62, .33), (-.55, .28), (.55, .28), (.62, .33), (.68, .50), (.735, .58), (.72, .33), (.62, .225), (-.62, .225), (-.72, .33)], (24, 25, 27), MATT, .02)
    a.poly([(-.66, .43), (.66, .43), (.60, .27), (-.60, .27)], (20, 21, 23), MATT, .03)
    for i in range(3):
        a.line([(-.60, .31 + i * .04), (.60, .31 + i * .04)], .012, (52, 54, 58), SHINY)
    fog(a, .665, .33)
    shut(a, .72, 1.02, .52, .56, .60)
    a.poly([(-.50, .90), (.50, .90), (.50, .935), (-.50, .935)], (206, 210, 214), SHINY, .01)
    a.poly([(-.74, .36), (.74, .36), (.68, .25), (-.68, .25)], (32, 33, 35), MATT, .03)
    lamp_glass(a, [(.30, .50, .27, "lens"), (.60, .55, .25, "reflector")], (120, 126, 134), .16)
    a.line([(.04, .16), (.80, .16)], .06, (250, 250, 250), SHINY)
    tail(a, [(.333, (165, 14, 16)), (.334, (214, 104, 24)), (.333, (165, 14, 16))])
    a.on = "grille"
    a.rect((0, 0), (1, 1), (20, 21, 23), SHINY)
    a.line([(0, .90), (1, .90)], .16, (208, 212, 216), SHINY)
    for v in (.28, .56):
        a.line([(0, v), (1, v)], .10, (150, 154, 160), SHINY)
    a.dot((.5, .50), .40, (208, 212, 216), SHINY, .8)
    a.dot((.5, .50), .27, (70, 74, 80), SHINY, .8)
    a.wheel("cover8")
    a.plate("LEA-4820", place="PUNJAB")


def fastback(a):  # sheet 03
    a.on = "side"
    a.shade_side(.17, 1.02)
    pane(a, 1.0, -.02, -.02, -.05)
    pane(a, -.10, -.92, -.02, -.04, 45)
    pane(a, -.98, -1.52, -.02, .02, 30)
    visor(a, .30, -.06)
    visor(a, -.10, -1.10)
    for q in ((1.05, -1.55),):  # bright line over the windows
        a.line([(f, a.s.roof(f) - .030) for f in [q[0] - .3 - i * .12 for i in range(20)] if a.s.roof(f) > 1.0], .010, (206, 210, 214), SHINY)
    a.crease([(1.75, .77), (.9, .755), (-.8, .80), (-2.1, .90)], .014)
    a.crease([(.86, .33), (-.4, .37), (-.84, .52)], .014)
    doors(a, .95, -.07, -1.17, -.09)
    for f in (.12, -.88):
        a.handle(f, .815 if f > 0 else .85, (246, 246, 246), PAINT, .19)
    a.line([(-1.46, .83), (-1.62, .83), (-1.62, .96), (-1.46, .96)], .007, (150, 151, 154), PAINT, .05, True)
    a.poly([(1.86, .62), (1.80, .57), (1.74, .60), (1.80, .645)], (222, 206, 180), SHINY)
    a.line([(-1.72, .62), (-2.2, .66)], .007)
    a.arches()
    lids(a, 2.18, .74, (1.12, .72), (.22, .55), ((-1.22, .50), (-2.00, .64), -2.26))
    a.on = "front"
    a.poly([(-.60, .29), (.60, .29), (.52, .185), (-.52, .185)], (20, 21, 23), MATT, .02)
    a.line([(-.56, .24), (.56, .24)], .012, (54, 56, 60), SHINY)
    for s in (-1, 1):
        a.poly([(s * .52, .43), (s * .82, .47), (s * .84, .33), (s * .60, .27)], (22, 23, 25), MATT, .03)
        a.line([(s * .56, .37), (s * .70, .38)], .014, (60, 62, 66), SHINY)
    fog(a, .74, .37)
    shut(a, .74, 1.0, .50, .56, .60)
    a.poly([(-.78, .38), (.78, .38), (.70, .25), (-.70, .25)], (30, 31, 33), MATT, .03)
    lamp_glass(a, [(.22 + i * .13, .42 + i * .03, .15, "lens") for i in range(5)], (96, 102, 110), .08)
    a.line([(.02, .10), (.95, .10)], .10, (252, 253, 255), SHINY)
    tail(a, [(.333, (165, 14, 16)), (.334, (214, 104, 24)), (.333, (165, 14, 16))])
    a.on = "grille"
    a.rect((0, 0), (1, 1), (18, 19, 21), SHINY)
    a.poly([(0, .88), (1, .88), (1, .52), (.62, .42), (.38, .42), (0, .52)], (196, 200, 206), SHINY)
    a.poly([(0, .98), (1, .98), (1, .86), (0, .86)], (30, 31, 34), SHINY)
    a.poly([(.42, .80), (.58, .80), (.56, .22), (.44, .22)], (226, 229, 233), SHINY, .05)
    a.poly([(.445, .70), (.555, .70), (.54, .32), (.46, .32)], (62, 66, 72), SHINY, .04)
    a.wheel("swirl5", (206, 209, 214))
    a.plate("LEB-6120", place="PUNJAB")


def saloon(a):  # sheet 04
    a.on = "side"
    a.shade_side(.18, 1.05)
    pane(a, 1.06, .06, -.02, -.05)
    pane(a, -.02, -.76, -.02, -.05, 45)
    pane(a, -.82, -1.18, -.05, .02, 30)
    visor(a, .36, .02)
    visor(a, -.02, -1.0)
    a.crease([(1.6, .76), (.9, .82), (-1.0, .92), (-2.0, .95)], .010)
    a.crease([(.86, .30), (-.78, .32)], .010)
    doors(a, .96, .01, -1.04, -.01)
    for f in (.20, -.80):
        a.handle(f, .85 if f > 0 else .885, (232, 234, 238), SHINY, .18)
    a.line([(-1.36, .86), (-1.52, .86), (-1.52, 1.0), (-1.36, 1.0)], .007, (150, 151, 154), PAINT, .05, True)
    a.rect((1.02, .70), (.96, .73), (222, 206, 180), SHINY, .01)
    a.line([(2.1, .56), (1.75, .62)], .007)
    a.line([(-1.6, .64), (-2.1, .66)], .007)
    a.arches()
    lids(a, 2.09, .69, (1.20, .69), (.30, .555), ((-1.13, .52), (-1.70, .62), -2.14))
    a.on = "front"
    a.poly([(-.60, .40), (.60, .40), (.54, .26), (-.54, .26)], (20, 21, 23), MATT, .03)
    a.poly([(-.62, .27), (.62, .27), (.56, .21), (-.56, .21)], (36, 37, 40), MATT, .02)
    for s in (-1, 1):
        a.poly([(s * .60, .42), (s * .80, .43), (s * .80, .32), (s * .60, .30)], (24, 25, 27), MATT, .02)
        a.line([(s * .55, .52), (s * .62, .52), (s * .62, .58), (s * .55, .58)], .005, (160, 161, 164), PAINT, 0, True)
    fog(a, .70, .37, .04)
    shut(a, .72, 1.05, .50, .55, .62)
    a.poly([(-.30, .97), (.30, .97), (.28, 1.0), (-.28, 1.0)], (210, 213, 218), SHINY)
    lamp_glass(a, [(.28, .46, .33, "reflector"), (.60, .52, .27, "reflector")], (128, 134, 142), .14)
    tail(a, [(.333, (222, 222, 222)), (.334, (214, 104, 24)), (.333, (165, 14, 16))])
    a.on = "grille"
    a.rect((0, 0), (1, 1), (20, 21, 23), SHINY)
    for v in (.14, .40, .66, .92):
        a.line([(0, v), (1, v)], .13, (200, 204, 210), SHINY)
    a.poly([(.40, .86), (.60, .86), (.57, .16), (.43, .16)], (222, 225, 230), SHINY, .05)
    a.poly([(.43, .74), (.57, .74), (.55, .28), (.45, .28)], (70, 74, 80), SHINY, .04)
    a.wheel("split5")
    a.plate("APR-382")


def hybrid(a):  # sheet 05
    a.on = "side"
    a.shade_side(.17, 1.05)
    pane(a, 1.18, .90, -.12, .0, 20)
    pane(a, .82, -.10, -.02, -.05)
    pane(a, -.18, -.92, -.02, -.05, 45)
    pane(a, -.98, -1.50, -.06, .06, 30)
    visor(a, .56, -.14)
    visor(a, -.18, -1.12)
    a.crease([(1.6, .77), (.9, .80), (-1.0, .90), (-2.0, .96)], .010)
    a.crease([(.86, .30), (-.84, .34)], .012)
    doors(a, .93, -.15, -1.18, -.17)
    for f in (.05, -.93):
        a.handle(f, .855 if f > 0 else .885, (246, 246, 246), PAINT, .18)
    a.dot((-1.56, .90), .075, (160, 161, 164), PAINT)
    a.dot((-1.56, .90), .068, (226, 226, 226), PAINT)
    a.badge("HYBRID", (40, 92, 150))
    a.on = "side"
    a.line([(2.1, .55), (1.78, .62)], .007)
    a.line([(-1.7, .62), (-2.15, .64)], .007)
    a.arches()
    lids(a, 2.12, .72, (1.38, .71), (.37, .555), ((-1.24, .50), (-2.02, .61), None))
    a.on = "front"
    a.poly([(-.74, .47), (-.60, .50), (.60, .50), (.74, .47), (.66, .25), (-.66, .25)], (24, 25, 27), MATT, .03)
    for i in range(3):
        a.line([(-.58, .31 + i * .05), (.58, .31 + i * .05)], .010, (58, 60, 64), SHINY)
    fog(a, .62, .34, .04)
    for s in (-1, 1):
        a.poly([(s * .73, .50), (s * .82, .49), (s * .80, .27), (s * .75, .29)], (214, 206, 190), SHINY, .01)
        a.rect((s * .60 - .035, .575), (s * .60 + .035, .60), (206, 207, 210), PAINT, .01)
    shut(a, .70, 1.0, .56, .60, .60)
    a.glass([(-.56, .93), (.56, .93), (.60, 1.09), (-.60, 1.09)], .04, 40)
    a.poly([(-.74, .36), (.74, .36), (.68, .25), (-.68, .25)], (34, 35, 37), MATT, .03)
    lamp_glass(a, [(.24, .40, .26, "reflector"), (.50, .44, .19, "lens"), (.67, .50, .19, "lens")], (140, 150, 164), .12)
    tail(a, [(.333, (222, 222, 222)), (.334, (214, 104, 24)), (.333, (165, 14, 16))])
    a.on = "grille"
    a.rect((0, 0), (1, 1), (236, 236, 236), PAINT)
    for s in (0, 1):
        q = [(.03, .72), (.36, .52), (.36, .28), (.03, .44)]
        a.poly([(abs(s - u), v) for u, v in q], (22, 23, 25), MATT, .04)
        a.line([(abs(s - .05), .60), (abs(s - .35), .40)], .05, (60, 62, 66), SHINY)
    a.dot((.5, .52), .42, (206, 210, 216), SHINY, .85)
    a.dot((.5, .52), .33, (40, 84, 140), SHINY, .85)
    a.wheel("five", (200, 203, 208))
    a.plate("BKL-824", place="SINDH")


def lugs(a, c, dark):  # six broad bright faces over a black wheel
    a.dot((.5, .5), .325, dark, SHINY)
    for i in range(6):
        m = i * math.pi / 3
        a.pie(m - .30, m - .07, .12, .318, c, SHINY)
        a.pie(m + .07, m + .30, .12, .318, c, SHINY)
    a.dot((.5, .5), .11, (44, 46, 49), SHINY)
    a.dot((.5, .5), .05, c, SHINY)


def steel(a, c, dark):  # pressed steel with a ring of holes
    a.dot((.5, .5), .29, tuple(int(v * .82) for v in c), SHINY)
    a.dot((.5, .5), .265, c, SHINY)
    for i in range(8):
        t = i * math.pi / 4
        a.dot((.5 + .205 * math.cos(t), .5 + .205 * math.sin(t)), .032, dark)
    a.dot((.5, .5), .145, tuple(int(v * .75) for v in c), SHINY)
    a.dot((.5, .5), .07, (40, 41, 43), SHINY)
    for i in range(5):
        t = i * math.tau / 5
        a.dot((.5 + .108 * math.cos(t), .5 + .108 * math.sin(t)), .015, dark)


WHEELS.update(lugs=lugs, steel=steel)
URDU = "/usr/share/fonts/truetype/noto/NotoNastaliqUrdu-Bold.ttf"


def pickup(a):  # sheet 06
    s = a.s
    a.on = "side"
    a.shade_side(.46, 1.22, .80)
    pane(a, .92, .02, -.02, -.02)
    pane(a, -.05, -.70, -.02, .02, 45)
    visor(a, .42, .0)
    visor(a, -.04, -.70)
    a.line([(.98, s.belt(.9) + .012), (-.80, s.belt(-.8) + .012)], .013, (206, 210, 214), SHINY)
    a.crease([(2.1, 1.06), (1.0, 1.09), (-.9, 1.09), (-2.5, 1.10)], .016)
    a.crease([(1.0, .66), (-.85, .68)], .016)
    gap = (8, 8, 9)
    a.line([(.93, s.belt(.93)), (1.02, .85), (1.00, .50), (.0, .50), (-.01, s.belt(0))], .012, gap)
    a.line([(-.01, s.belt(0)), (-.02, s.roof(0) - .04)], .012, gap)
    a.line([(.0, .50), (-.80, .50), (-.83, s.belt(-.83))], .012, gap)
    a.line([(-.915, .46), (-.915, 1.22)], .024, gap)
    a.line([(-2.50, .60), (-2.50, 1.20)], .010, gap)
    for f in (.16, -.66):
        a.handle(f, 1.03, (226, 229, 233), SHINY, .20)
    a.dot((-1.50, 1.07), .075, gap)
    a.dot((-1.50, 1.07), .066, (236, 236, 236), PAINT)
    for f in s.spec["axles"]:
        a.poly([(f + .13, 1.005), (f - .13, 1.005), (f - .10, .965), (f + .10, .965)], (200, 204, 208), SHINY)
    a.arches(.10)
    lids(a, 2.45, .78, (1.03, .74), (.42, .60))
    for x in (-1, 1):
        a.line([(2.35, x * .40), (1.2, x * .52)], .020, (255, 255, 255), PAINT)
        a.line([(2.35, x * .42), (1.2, x * .54)], .012, (170, 170, 172), PAINT)
    a.rect((-.925, -.84), (-2.535, .84), (30, 31, 33))  # the bed and its ribs
    for i in range(-6, 7):
        a.line([(-.95, i * .11), (-2.52, i * .11)], .03, (44, 45, 48))
    a.on = "front"
    a.poly([(-.62, 1.06), (.62, 1.06), (.54, .84), (.62, .60), (.48, .50), (-.48, .50), (-.62, .60), (-.54, .84)], (210, 213, 218), SHINY, .02)
    a.poly([(-.55, .99), (.55, .99), (.46, .84), (.53, .60), (.44, .54), (-.44, .54), (-.53, .60), (-.46, .84)], (14, 15, 16), MATT, .02)
    for z in (.60, .66, .72, .88, .935):
        a.line([(-.46, z), (.46, z)], .018, (52, 54, 58), SHINY)
    a.rect((-.50, .775), (.50, .835), (236, 236, 236), PAINT)
    a.dot((0, .91), .075, (214, 217, 222), SHINY, .75)
    a.dot((0, .91), .048, (60, 63, 68), SHINY, .75)
    for x in (-1, 1):
        a.poly([(x * .68, .82), (x * .86, .84), (x * .86, .62), (x * .70, .58)], (20, 21, 23), MATT, .02)
    fog(a, .765, .68, .04)
    a.rect((-.52, .48), (.52, .60), (198, 202, 207), SHINY)
    for i in range(6):
        a.rect((-.40 + i * .15, .50), (-.35 + i * .15, .58), (24, 25, 27))
    a.on = "rear"
    a.line([(-.76, 1.19), (-.75, .72), (.75, .72), (.76, 1.19)], .014, gap)
    a.crease([(-.70, .92), (.70, .92)], .016)
    a.rect((-.12, 1.08), (.12, 1.14), (24, 25, 27), MATT, .01)
    a.text((.45, 1.0), "4x4", .11, (206, 210, 214), SHINY)
    a.glass([(-.60, 1.33), (.60, 1.33), (.54, 1.66), (-.54, 1.66)], .04, 40)
    lamp_glass(a, [(.26, .52, .24, "lens"), (.52, .55, .22, "lens")], (70, 75, 82), .14)
    a.line([(.03, .18), (.80, .14), (.82, .5)], .08, (250, 251, 252), SHINY)
    tail(a, [(.333, (222, 222, 222)), (.334, (214, 104, 24)), (.333, (165, 14, 16))])
    a.wheel("lugs", (196, 199, 204))
    a.plate("GA-204", place="ISLAMABAD")
    a.badge("4x4", (206, 210, 214))


def van(a):  # sheet 08
    s = a.s
    a.on = "side"
    a.shade_side(.26, 1.0)
    pane(a, 1.16, .46, -.0, .0, 60, .10)
    pane(a, .27, -.52, .0, .0, 45, .10)
    pane(a, -.66, -1.42, .0, .04, 40, .10)
    a.line([(-.12, 1.0), (-.12, s.roof(-.12) - .11)], .022, (20, 21, 23))
    visor(a, .96, .44, .055)
    visor(a, .29, -.54, .055)
    a.line([(1.30, 1.52), (-1.5, 1.56)], .010, (190, 191, 194), PAINT)
    a.crease([(1.45, .56), (.62, .56)], .010)
    a.crease([(.55, .56), (-.52, .56)], .010)
    a.line([(1.30, .94), (1.34, .64)], .008)
    a.line([(.54, .46), (.40, .62), (.38, s.roof(.38) - .05)], .009)
    a.line([(.34, s.roof(.34) - .05), (.34, .31), (-.44, .31), (-.52, .52), (-.60, .66), (-.60, s.roof(-.6) - .05), (.34, s.roof(.34) - .05)], .010)
    a.line([(-.62, .835), (-1.56, .845)], .030, (26, 27, 29))
    a.line([(-.62, .845), (-1.56, .855)], .008, (120, 122, 126), SHINY)
    a.handle(.50, .82, w=.13)
    a.rect((.27, .73), (.21, .88), (150, 152, 156), PAINT, .015)
    a.rect((.255, .74), (.225, .87), (26, 27, 29), MATT, .01)
    a.rect((.41, 1.28), (.37, 1.36), (222, 150, 70), SHINY, .01)
    for i in range(3):
        a.line([(.52, .40 + i * .03), (.42, .40 + i * .03)], .008, (120, 121, 124), PAINT)
    a.arches(.018)
    a.on = "top"
    for x in (-.45, -.15, .15, .45):
        a.line([(.7, x), (-1.35, x)], .012, (206, 207, 209), PAINT)
    a.on = "front"
    a.glass([(-.60, .985), (.60, .985), (.555, 1.485), (-.555, 1.485)], .06, 60)
    for x, e in ((.30, -.36), (-.25, -.34)):
        a.line([(x, .955), (x + e * .3, .99), (x + e, 1.03)], .013, (13, 13, 14))
    a.text((0, 1.42), "ماشاءاللہ", .07, (240, 240, 236), SHINY, URDU)
    a.rect((-.62, .605), (.62, .835), (34, 35, 37), MATT, .03)
    a.poly([(-.36, .80), (.36, .80), (.31, .64), (-.31, .64)], (18, 19, 20), MATT, .01)
    for i in range(6):
        a.line([(-.33, .66 + i * .024), (.33, .66 + i * .024)], .009, (62, 64, 67))
    a.dot((0, .72), .036, (200, 203, 208), SHINY)
    a.dot((0, .72), .021, (60, 62, 66), SHINY)
    a.rect((-.68, .33), (.68, .53), (38, 39, 41))
    a.line([(-.66, .50), (.66, .50)], .010, (74, 76, 79))
    a.rect((-.34, .345), (.34, .39), (18, 19, 20))
    for x in (-1, 1):
        a.rect((x * .42, .41), (x * .60, .475), (226, 214, 190), SHINY, .01)
    a.on = "rear"
    a.glass([(-.54, 1.02), (.54, 1.02), (.51, 1.44), (-.51, 1.44)], .06, 45)
    a.line([(-.57, .50), (-.59, .98), (-.55, 1.50), (.55, 1.50), (.59, .98), (.57, .50), (-.57, .50)], .009)
    a.rect((-.07, .90), (.07, .94), (26, 27, 29), MATT, .01)
    a.text((0, 1.10), "پھر ملیں گے", .055, (240, 240, 236), SHINY, URDU)
    a.on = "head"
    a.rect((0, 0), (1, 1), (34, 36, 40), SHINY)
    a.fade([(.05, .06), (.95, .06), (.95, .94), (.05, .94)], (232, 234, 236), (150, 155, 162), SHINY, .1)
    for i in range(1, 7):
        a.line([(i / 7, .08), (i / 7, .92)], .012, (182, 186, 192), SHINY)
    a.dot((.5, .52), .22, (250, 250, 244), SHINY)
    tail(a, [(.333, (222, 222, 222)), (.334, (214, 104, 24)), (.333, (165, 14, 16))])
    a.wheel("steel", (176, 179, 184))
    a.plate("ID-4921", place="ISLAMABAD")


RED, ORANGE, YELLOW, GREEN, BLUE, TEAL, PINK, CREAM = (172, 34, 20), (224, 104, 28), (240, 188, 52), (26, 112, 62), (28, 82, 158), (44, 164, 160), (226, 92, 130), (242, 234, 212)
WOOD, DEEP, PALE = (122, 72, 36), (66, 36, 18), (172, 112, 62)
BRIGHT = (ORANGE, YELLOW, GREEN, BLUE, TEAL, PINK, CREAM)


def leaf(a, p, ang, long, c, wide=.32, look=SHINY):
    u, v = (math.cos(ang), math.sin(ang)), (-math.sin(ang), math.cos(ang))
    shape = [(0, 0), (.35, wide), (.75, wide * .6), (1, 0), (.75, -wide * .6), (.35, -wide)]
    a.poly([(p[0] + long * (x * u[0] + y * v[0]), p[1] + long * (x * u[1] + y * v[1])) for x, y in shape], c, look, long * .2)


def flower(a, p, r, c, mid=YELLOW, n=7, look=SHINY):
    dark = tuple(int(v * .7) for v in c)
    for k, q in ((1.0, c), (.62, dark)):
        for i in range(n):
            t = i * math.tau / n + (.4 if k < 1 else 0)
            a.dot((p[0] + r * .58 * k * math.cos(t), p[1] + r * .58 * k * math.sin(t)), r * .42 * k, q, look)
    a.dot(p, r * .26, mid, look)


def spray(a, p, r, c, leaves=GREEN, n=6):  # a flower among its leaves
    for i in range(n):
        leaf(a, p, i * math.tau / n + .3, r * 1.75, leaves if i % 2 else tuple(min(int(v * 1.5), 255) for v in leaves))
    flower(a, p, r, c)


def band(a, p, q, bg, c=(YELLOW, CREAM, TEAL)):  # a painted border from p to q, two opposite corners
    a.rect(p, q, bg, SHINY)
    h, w = abs(q[1] - p[1]), abs(q[0] - p[0])
    n, y = max(int(w / h / 1.1), 1), (p[1] + q[1]) / 2
    x0, step = min(p[0], q[0]), w / n
    for i in range(n):
        x = x0 + (i + .5) * step
        a.poly([(x - step * .46, y), (x, y + h * .34), (x + step * .46, y), (x, y - h * .34)], c[i % len(c)], SHINY)
        a.poly([(x - step * .22, y), (x, y + h * .17), (x + step * .22, y), (x, y - h * .17)], c[(i + 1) % len(c)] if i % 2 else RED, SHINY)
        for e in (-1, 1):
            a.dot((x0 + i * step, y + e * h * .28), h * .09, CREAM, SHINY)
    for y in (p[1], q[1]):
        a.line([(p[0], y), (q[0], y)], h * .08, YELLOW, SHINY)


def carve(a, p, q, rows=1):  # carved wood: scrolls, light above and dark below
    a.rect(p, q, WOOD)
    x0, x1, z0, z1 = min(p[0], q[0]), max(p[0], q[0]), min(p[1], q[1]), max(p[1], q[1])
    h = (z1 - z0) / rows
    n = max(int((x1 - x0) / h / .95), 1)
    w = (x1 - x0) / n
    for j in range(rows):
        for i in range(n):
            x, z, s = x0 + (i + .5) * w, z0 + (j + .5) * h, 1 if (i + j) % 2 else -1
            a.dot((x, z), h * .43, DEEP)
            for d, c in ((-.022, (92, 52, 26)), (.0, PALE)):
                pts = [(x + s * h * (.40 - .026 * t) * math.cos(t * .62), z + d * h + h * (.40 - .026 * t) * math.sin(t * .62)) for t in range(14)]
                a.line(pts, h * .10, c, MATT)
            for t in range(4):
                leaf(a, (x, z), t * math.pi / 2 + .5, h * .24, PALE, look=MATT)
            a.dot((x, z), h * .07, (206, 146, 84))
    for z, c in ((z0, DEEP), (z1, PALE)):
        a.line([(x0, z), (x1, z)], h * .07, c, MATT)


def scene(a, p, q, kind):  # a small painting: sky, hills and a lake, or flowers
    x0, x1, z0, z1 = min(p[0], q[0]), max(p[0], q[0]), min(p[1], q[1]), max(p[1], q[1])
    w, h = x1 - x0, z1 - z0
    at = lambda u, v: (x0 + u * w, z0 + v * h)  # noqa: E731
    if kind % 2:
        a.fade([p, (q[0], p[1]), q, (p[0], q[1])], (120, 190, 226), (238, 214, 170), SHINY)
        a.poly([at(0, .45), at(.18, .72), at(.34, .52), at(.55, .84), at(.80, .55), at(1, .70), at(1, .3), at(0, .3)], (86, 112, 150), SHINY)
        a.poly([at(.45, .72), at(.55, .84), at(.65, .72), at(.58, .74), at(.52, .70)], CREAM, SHINY)
        a.poly([at(0, .50), at(.3, .40), at(.7, .46), at(1, .36), at(1, .2), at(0, .2)], (40, 118, 62), SHINY)
        a.rect(at(0, 0), at(1, .30), (46, 128, 176), SHINY)
        for v in (.08, .15, .22):
            a.line([at(.15, v), at(.85, v)], h * .012, (170, 214, 232), SHINY)
        a.dot(at(.8, .85), min(w, h) * .09, YELLOW, SHINY)
    else:
        a.rect(p, q, (BLUE, GREEN, (120, 26, 60))[kind // 2 % 3], SHINY)
        for u, v, r, c in ((.5, .62, .24, PINK), (.28, .32, .16, ORANGE), (.72, .30, .16, YELLOW), (.5, .16, .10, CREAM)):
            spray(a, at(u, v), r * min(w, h) * .9, c, (30, 140, 74))


def medal(a, x, z, w, h, kind):  # a painting in a pointed frame
    def arch(k):
        e, t = w / 2 * k, h / 2 * k
        return [(x - e, z - t), (x + e, z - t), (x + e, z + t * .55), (x + e * .55, z + t * .82), (x, z + t), (x - e * .55, z + t * .82), (x - e, z + t * .55)]
    m, dm = a.img.copy(), a.a.copy()
    scene(a, (x - w / 2, z - h / 2), (x + w / 2, z + h / 2), kind)
    keep = Image.new("L", a.img.size, 0)
    ImageDraw.Draw(keep).polygon([a.px(p) for p in soft(arch(.86), w * .1)], fill=255)
    a.img.paste(Image.composite(a.img, m, keep))
    a.a.paste(Image.composite(a.a, dm, keep))
    a.line(arch(.90), w * .09, YELLOW, SHINY, w * .1, True)
    a.line(arch(1.0), w * .06, (RED, TEAL, GREEN)[kind % 3], SHINY, w * .1, True)


def peacock(a, x, z, k):  # its head looks forward, its tail hangs behind
    for i in range(9):
        t = -2.5 + i * .16
        p = (x - .14 * k + .60 * k * math.cos(t), z + .02 * k + .62 * k * math.sin(t))
        a.line([(x - .02 * k, z), p], .035 * k, (24, 120, 70), SHINY)
        for r, c in ((.075, GREEN), (.055, YELLOW), (.036, TEAL), (.018, (16, 30, 90))):
            a.dot(p, r * k, c, SHINY)
    a.poly([(x + .16 * k, z + .22 * k), (x + .20 * k, z + .02 * k), (x + .06 * k, z - .14 * k), (x - .10 * k, z - .06 * k), (x - .04 * k, z + .12 * k), (x + .07 * k, z + .22 * k), (x + .06 * k, z + .42 * k), (x + .14 * k, z + .44 * k)], (22, 66, 168), SHINY, .05 * k)
    a.dot((x + .10 * k, z + .44 * k), .055 * k, (22, 66, 168), SHINY)
    a.poly([(x + .14 * k, z + .46 * k), (x + .22 * k, z + .43 * k), (x + .14 * k, z + .42 * k)], YELLOW, SHINY)
    a.dot((x + .11 * k, z + .45 * k), .012 * k, CREAM, SHINY)
    for i in range(3):
        a.line([(x + .09 * k, z + .48 * k), (x + (.04 + i * .04) * k, z + .57 * k)], .012 * k, TEAL, SHINY)


def truck(a):  # sheet 07: every hand's breadth is painted or carved
    s = a.s
    a.on = "side"
    a.d.rectangle((0, 0, *a.img.size), fill=RED)
    a.da.rectangle((0, 0, *a.img.size), fill=SHINY)
    # the carved bracket beside the cab, then the cab
    a.rect((1.30, 2.495), (.38, 1.70), WOOD)
    carve(a, (.92, 2.30), (.40, 2.49))
    carve(a, (.68, 2.05), (.40, 2.29))
    carve(a, (.52, 1.80), (.40, 2.04), 2)
    a.poly([(1.9, 1.7), (.64, 1.7), (.64, 2.15), (1.27, 2.50), (1.9, 2.50)], RED, SHINY)
    a.fade([(3.5, 1.7), (.4, 1.7), (.4, .6), (3.5, .6)], (196, 48, 26), (138, 26, 16), SHINY)
    a.glass([(1.50, 1.68), (.66, 1.70), (.66, 2.10), (1.30, 2.10)], .05, 60)
    a.line([(1.50, 1.68), (.66, 1.70), (.66, 2.10), (1.30, 2.10)], .028, YELLOW, SHINY, .05, True)
    a.line([(1.60, 1.62), (1.62, 1.15), (1.55, .76), (.58, .76), (.58, 2.16), (1.32, 2.16)], .014, (60, 12, 8), SHINY, .04, True)
    a.line([(1.54, 1.56), (1.55, 1.18), (1.50, .84), (.64, .84), (.64, 1.60)], .020, YELLOW, SHINY, .06, True)
    peacock(a, 1.12, 1.18, .72)
    for x, z, r, c in ((.78, 1.44, .055, PINK), (.76, 1.00, .06, PINK), (1.42, .96, .05, YELLOW), (1.40, 1.48, .04, CREAM), (1.0, .90, .035, ORANGE)):
        spray(a, (x, z), r, c)
    a.rect((.80, 1.61), (.66, 1.645), (206, 208, 212), SHINY, .01)
    for x, z, r, c in ((2.96, 1.36, .07, PINK), (2.72, 1.50, .05, YELLOW), (2.42, 1.52, .06, CREAM), (2.05, 1.50, .06, ORANGE), (1.80, 1.36, .05, PINK), (1.75, 1.10, .05, YELLOW), (3.0, 1.16, .05, TEAL), (1.74, .90, .04, CREAM)):
        spray(a, (x, z), r, c)
    arc = [(2.30 + .66 * math.cos(t * math.pi / 24), .475 + .66 * math.sin(t * math.pi / 24)) for t in range(1, 24)]
    a.line(arc, .05, YELLOW, SHINY)
    a.line(arc, .02, GREEN, SHINY)
    band(a, (1.55, .66), (.50, .74), BLUE)
    a.arches(.0)
    # the box
    band(a, (.45, 1.00), (-3.42, 1.16), RED)
    a.rect((.45, 1.16), (-3.42, 2.80), WOOD)
    for i in range(40):  # grain
        z = 1.18 + i * .04
        a.line([(.45, z), (-3.42, z + .006 * (i % 3))], .006, (104, 60, 30) if i % 2 else (138, 84, 44), MATT)
    bays = [.36 - i * .4625 for i in range(9)]
    for i, (f, g) in enumerate(zip(bays, bays[1:])):
        x = (f + g) / 2
        a.rect((x - .185, 1.19), (x + .185, 1.40), (GREEN, BLUE, RED, (120, 26, 60))[i % 4], SHINY)
        spray(a, (x, 1.295), .055, BRIGHT[(i * 3 + 1) % 7])
        for e in (-1, 1):
            flower(a, (x + e * .13, 1.295), .028, BRIGHT[(i + 2) % 7])
        a.rect((x - .19, 1.47), (x + .19, 2.10), (RED, (14, 74, 78), (24, 60, 120), (110, 30, 24))[i % 4], SHINY)
        medal(a, x, 1.785, .33, .60, i + 1)
        for u, v in ((-1, -1), (1, -1), (-1, 1), (1, 1)):
            a.dot((x + u * .165, 1.785 + v * .285), .018, CREAM, SHINY)
        carve(a, (x - .19, 2.12), (x + .19, 2.29))
        for z in (2.385, 2.50, 2.615):  # slats with the dark of the box between them
            a.rect((x - .19, z - .030), (x + .19, z + .030), (22, 14, 9))
        a.rect((x - .19, 2.67), (x + .19, 2.74), (40, 108, 104), SHINY)
        flower(a, (x, 2.705), .028, BRIGHT[i % 7])
    # boards under the box
    for f, g in ((-.13, -1.32), (-2.60, -3.42)):
        a.rect((f, .64), (g, 1.0), RED, SHINY)
        a.line([(f - .03, .69), (g + .03, .69), (g + .03, .97), (f - .03, .97)], .022, YELLOW, SHINY, 0, True)
        n = 5 if g > -2 else 3
        for i in range(n):
            spray(a, (f + (g - f) * (i + .5) / n, .83), .07 if i % 2 == 0 else .045, BRIGHT[(i * 2) % 7], (40, 150, 90))
    # the crown from the side
    carve(a, (2.45, 2.98), (.35, 3.14))
    band(a, (2.45, 2.90), (.35, 2.985), GREEN)
    a.rect((2.45, 2.60), (.35, 2.90), WOOD)
    for i in range(5):
        f = 2.06 - i * .37
        medal(a, f, 2.75, .32, .26, 2 * i + (1 if i % 2 else 2))
    band(a, (2.45, 2.50), (.35, 2.60), BLUE)
    # from above: bonnet and roof
    a.on = "top"
    a.rect((3.45, 1.2), (.4, -1.2), (178, 38, 22), SHINY)
    for x in (-1, 1):
        a.line([(3.10, x * .60), (1.80, x * .74)], .012, (60, 12, 8), SHINY)
        a.line([(3.05, x * .55), (1.86, x * .68)], .022, YELLOW, SHINY)
        for f, r, c in ((2.9, .06, PINK), (2.6, .07, CREAM), (2.25, .06, ORANGE), (1.98, .05, TEAL)):
            spray(a, (f, x * .92), r, c)
        for f, r, c in ((2.75, .07, YELLOW), (2.35, .08, PINK), (2.02, .06, CREAM)):
            spray(a, (f, x * .38), r, c)
    for r, c in ((.24, YELLOW), (.215, BLUE), (.17, CREAM)):
        a.dot((2.45, 0), r, c, SHINY, .75)
    flower(a, (2.45, 0), .13, PINK)
    for i in range(5):
        spray(a, (1.15 - (i % 2) * .3, -.8 + i * .4), .08, BRIGHT[i])
    # the front
    a.on = "front"
    a.fade([(-1.2, 1.7), (1.2, 1.7), (1.2, .8), (-1.2, .8)], (196, 48, 26), (146, 28, 17), SHINY)
    a.rect((-.56, 1.00), (.56, 1.36), YELLOW, SHINY, .06)
    a.rect((-.53, 1.03), (.53, 1.33), (18, 15, 14), MATT, .05)
    for i in range(6):
        a.line([(-.51, 1.06 + i * .048), (.51, 1.06 + i * .048)], .020, (206, 200, 186), SHINY)
    for x in (-.20, .20):
        a.line([(x, 1.03), (x, 1.33)], .03, RED, SHINY)
    a.dot((0, 1.18), .085, YELLOW, SHINY)
    a.dot((0, 1.18), .070, RED, SHINY)
    flower(a, (0, 1.18), .05, CREAM)
    band(a, (-.95, .84), (.95, .97), GREEN)
    for x in (-1, 1):
        for r, c in ((.175, YELLOW), (.155, (206, 208, 212))):
            a.dot((x * .80, 1.17), r, c, SHINY)
        spray(a, (x * .98, 1.36), .04, PINK)
        spray(a, (x * .64, 1.47), .05, CREAM)
        spray(a, (x * .30, 1.47), .05, YELLOW)
    a.glass([(-.86, 1.70), (-.03, 1.70), (-.03, 2.09), (-.78, 2.09)], .04, 50)
    a.glass([(.03, 1.70), (.86, 1.70), (.78, 2.09), (.03, 2.09)], .04, 50)
    a.line([(-.90, 1.675), (.90, 1.675)], .03, YELLOW, SHINY)
    a.line([(-.50, 1.70), (-.22, 1.86)], .014, (12, 12, 12), MATT)
    a.line([(.36, 1.70), (.62, 1.86)], .014, (12, 12, 12), MATT)
    # bumper
    a.rect((-1.17, .58), (1.17, .88), RED, SHINY)
    band(a, (-1.12, .79), (1.12, .86), BLUE)
    band(a, (-1.12, .60), (1.12, .67), GREEN)
    for x in (-1, 1):
        a.rect((x * .72, .68), (x * .94, .78), YELLOW, SHINY, .02)
        a.rect((x * .74, .695), (x * .92, .765), (236, 222, 170), SHINY, .015)
        flower(a, (x * .50, .73), .045, PINK)
        flower(a, (x * 1.03, .73), .035, CREAM)
    # the band over the windscreen
    band(a, (-1.05, 2.16), (1.05, 2.32), BLUE, (PINK, CREAM, YELLOW))
    a.rect((-1.05, 2.32), (1.05, 2.40), YELLOW, SHINY)
    for i in range(22):
        a.poly([(-1.05 + i * .0955, 2.17), (-.9545 + i * .0955, 2.17), (-1.002 + i * .0955, 2.10)], (208, 210, 214), SHINY)
    for r, c in ((.13, CREAM), (.11, PINK), (.07, CREAM)):
        a.dot((0, 2.24), r, c, SHINY)
    flower(a, (0, 2.24), .06, BLUE)
    # the crown
    a.rect((-1.25, 2.48), (1.25, 2.99), WOOD)
    band(a, (-1.2, 2.50), (1.2, 2.58), TEAL, (RED, CREAM, ORANGE))
    band(a, (-1.2, 2.91), (1.2, 2.985), GREEN)
    for x, w, k in ((-.78, .56, 2), (0, .74, 1), (.78, .56, 4)):
        a.rect((x - w / 2, 2.60), (x + w / 2, 2.89), RED, SHINY)
        medal(a, x, 2.745, w * .92, .28, k)
    carve(a, (-1.2, 2.985), (1.2, 3.45), 2)
    for r, c in ((.15, DEEP), (.125, YELLOW), (.10, RED)):
        a.dot((0, 3.21), r, c, SHINY, 1.2)
    flower(a, (0, 3.21), .07, CREAM)
    for x in (-1, 1):
        for r, c in ((.095, DEEP), (.078, PALE), (.055, TEAL)):
            a.dot((x * .52, 3.13), r, c, SHINY)
        flower(a, (x * .52, 3.13), .04, YELLOW)
    # the back
    a.on = "rear"
    a.rect((-1.2, .60), (1.2, 2.80), WOOD)
    band(a, (-1.12, 1.00), (1.12, 1.16), RED)
    a.rect((-1.10, 1.17), (1.10, 2.74), (18, 78, 74), SHINY)
    a.line([(-1.06, 1.21), (1.06, 1.21), (1.06, 2.70), (-1.06, 2.70)], .05, YELLOW, SHINY, 0, True)
    a.line([(-1.01, 1.26), (1.01, 1.26), (1.01, 2.65), (-1.01, 2.65)], .025, RED, SHINY, 0, True)
    medal(a, 0, 1.86, .98, .92, 1)
    for x in (-1, 1):
        medal(a, x * .76, 1.80, .38, .72, 2 if x < 0 else 4)
        for z in (1.36, 2.30):
            spray(a, (x * .80, z), .07, PINK if z > 2 else YELLOW, (60, 170, 100))
    a.rect((-.92, 2.42), (.92, 2.62), RED, SHINY, .04)
    a.text((0, 2.52), "دیکھ مگر پیار سے", .13, CREAM, SHINY, URDU)
    a.on = "head"
    a.rect((0, 0), (1, 1), (190, 40, 22), SHINY)
    for r, c in ((.5, (150, 152, 156)), (.44, (226, 229, 232)), (.34, (196, 201, 206)), (.16, (250, 250, 244))):
        a.dot((.5, .5), r, c, SHINY)
    for i in range(-3, 4):
        a.line([(.5 + i * .11, .16), (.5 + i * .11, .84)], .012, (172, 178, 184), SHINY)
    tail(a, [(1.0, (170, 14, 16))])
    a.wheel("steel", (150, 72, 48))
    a.plate("LOR-8420", place="PUNJAB")


def spoked(a, c, dark):
    a.dot((.5, .5), .36, (170, 173, 178), SHINY)
    a.dot((.5, .5), .325, dark)
    for i in range(18):
        t = i * math.tau / 18
        for e in (-.35, .35):
            a.line([(.5 + .07 * math.cos(t + e), .5 + .07 * math.sin(t + e)), (.5 + .33 * math.cos(t), .5 + .33 * math.sin(t))], .010, c, SHINY)
    a.dot((.5, .5), .10, (120, 123, 128), SHINY)
    a.dot((.5, .5), .05, (60, 62, 66), SHINY)


WHEELS.update(spoked=spoked)


def loader(a):  # sheet 09
    a.on = "side"
    a.shade_side(.50, 1.0)
    for z in (.665, .695, .865, .895):
        a.line([(.22, z), (-1.56, z)], .012, (150, 151, 154) if z in (.665, .865) else (252, 252, 252))
    for i in range(6):
        a.line([(.10 - i * .31, .62), (.10 - i * .31, .665)], .016, (120, 121, 124))
    y = .78
    for x in (-.67,):
        for r, c in ((.075, CREAM), (.06, ORANGE), (.03, BLUE)):
            a.dot((x, y), r, c, SHINY)
        for e in (-1, 1):
            for i in range(4):
                leaf(a, (x + e * (.08 + i * .07), y), (0 if e > 0 else math.pi) + (.5 if i % 2 else -.5), .085, (TEAL, CREAM, ORANGE, YELLOW)[i])
    for x in (-.06, -1.28):
        for i in range(8):
            leaf(a, (x, y), i * math.pi / 4, .10 if i % 4 == 0 else .055, ORANGE if i % 2 else CREAM)
        a.dot((x, y), .02, RED, SHINY)
    band(a, (.22, .53), (-1.56, .60), ORANGE, (YELLOW, CREAM, GREEN))
    a.on = "top"
    a.rect((.25, -.66), (-1.58, .66), (150, 151, 153), PAINT)
    for i in range(-5, 6):
        a.line([(.2, i * .11), (-1.54, i * .11)], .02, (110, 111, 113))
    a.on = "front"
    a.rect((-.68, .5), (.68, 1.0), (226, 226, 226), PAINT)
    for z in (.68, .88):
        a.line([(-.63, z), (.63, z)], .02, (170, 171, 174))
    a.on = "rear"
    a.rect((-.68, .5), (.68, 1.0), (226, 226, 226), PAINT)
    band(a, (-.62, .53), (.62, .60), ORANGE, (YELLOW, CREAM, GREEN))
    a.line([(-.59, .645), (.59, .645), (.59, .905), (-.59, .905)], .018, ORANGE, SHINY, .03, True)
    a.text((0, .79), "پھر ملیں گے", .14, CREAM, SHINY, URDU)
    for x in (-1, 1):
        spray(a, (x * .47, .77), .05, ORANGE, TEAL)
    a.on = "tank"
    a.rect((0, 0), (1, 1), (236, 236, 236), PAINT)
    a.poly([(.10, .50), (.30, .74), (.80, .60), (.92, .44), (.62, .40), (.34, .24)], ORANGE, SHINY, .1)
    a.poly([(.17, .50), (.32, .66), (.74, .55), (.58, .46), (.36, .32)], (236, 236, 236), PAINT, .1)
    a.on = "head"
    for r, c in ((.5, (150, 152, 156)), (.45, (228, 231, 234)), (.33, (196, 201, 206)), (.15, (250, 250, 244))):
        a.dot((.5, .5), r, c, SHINY)
    tail(a, [(1.0, (170, 14, 16))])
    a.wheel("steel", (176, 179, 184))
    a.wheel("spoked", (196, 199, 204), "spoked")
    a.plate("LRE-4021", place="PUNJAB")


if __name__ == "__main__":
    for name in sys.argv[1:] or CARS:
        art = Art(name)
        random.seed(name)
        globals()[name](art)
        art.save()
