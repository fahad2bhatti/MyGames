# The signs on the buttons of the drive, white on nothing (main.gd colours them): python3 tools/make_hud.py -> assets/hud/i_*.png
import math, os
from PIL import Image, ImageDraw
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "hud")
N, K = 192, 4
class Sheet:
    def __init__(s): s.im = Image.new("L", (N * K, N * K)); s.d = ImageDraw.Draw(s.im)
    def p(s, pts): return [(x * N * K / 100, y * N * K / 100) for x, y in pts]
    def line(s, pts, w=7, c=255):
        q = s.p(pts); w = w * N * K / 100
        s.d.line(q, c, round(w), "curve")
        for x, y in (q[0], q[-1]): s.d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), c)
    def poly(s, pts, c=255): s.d.polygon(s.p(pts), c)
    def arc(s, cx, cy, r, a, b, w=7): s.line([(cx + r * math.cos(math.radians(t)), cy + r * math.sin(math.radians(t))) for t in [a + (b - a) * i / 60 for i in range(61)]], w)
    def disc(s, cx, cy, r, c=255): s.d.ellipse(sum(s.p([(cx - r, cy - r), (cx + r, cy + r)]), ()), c)
    def box(s, x, y, X, Y, r, c=255, w=0): s.d.rounded_rectangle(sum(s.p([(x, y), (X, Y)]), ()), r * N * K / 100, None if w else c, c if w else None, round(w * N * K / 100))
    def save(s, name):
        a = s.im.resize((N, N), Image.LANCZOS); im = Image.new("RGBA", (N, N), (255, 255, 255, 0)); im.putalpha(a); im.save(os.path.join(OUT, "i_%s.png" % name))
s = Sheet() # dipped beam
s.poly([(55 + 33 * math.cos(math.radians(t)), 50 + 30 * math.sin(math.radians(t))) for t in range(-90, 91, 5)]); s.box(46, 20, 62, 80, 7)
for k in range(4): s.line([(36, 27 + 14 * k), (10, 34 + 14 * k)], 6.5)
s.save("lights")
s = Sheet() # the car that skids
s.poly([(30, 34), (37, 14), (63, 14), (70, 34)]); s.poly([(39, 31), (43, 20), (57, 20), (61, 31)], 0)
s.box(22, 31, 78, 52, 5); s.disc(32, 41, 4.5, 0); s.disc(68, 41, 4.5, 0); s.box(25, 48, 36, 59, 2); s.box(64, 48, 75, 59, 2)
for x in (30, 70): s.line([(x + 8 * math.sin(t / 30 * math.tau), 66 + 24 * t / 30) for t in range(31)], 6)
s.save("traction")
s = Sheet() # a dial, and the arrow that holds the speed
s.arc(50, 58, 36, 150, 390); s.line([(50, 58), (66, 40)], 7); s.disc(50, 58, 7)
for t in (180, 225, 270, 315, 360): s.line([(50 + r * math.cos(math.radians(t)), 58 + r * math.sin(math.radians(t))) for r in (25, 28)], 4)
s.poly([(88, 8), (68, 14), (83, 29)]); s.save("cruise")
s = Sheet() # door with its window
s.box(18, 46, 82, 88, 6, w=6); s.line([(21, 47), (36, 14), (79, 14), (79, 47)], 6); s.line([(64, 58), (74, 58)], 5)
s.line([(54, 22), (54, 34)], 6); s.poly([(44, 31), (64, 31), (54, 42)]); s.save("window")
s = Sheet() # camera
s.box(10, 30, 90, 82, 9); s.poly([(34, 32), (40, 18), (60, 18), (66, 32)]); s.disc(50, 56, 19, 0); s.disc(50, 56, 12); s.disc(79, 41, 4, 0); s.save("camera")
s = Sheet(); s.box(26, 20, 43, 80, 5); s.box(57, 20, 74, 80, 5); s.save("pause")
s = Sheet() # steering wheel
s.disc(50, 50, 42); s.disc(50, 50, 33, 0); s.box(14, 43, 86, 54, 3); s.poly([(43, 50), (57, 50), (55, 86), (45, 86)]); s.disc(50, 50, 13); s.save("wheel")
s = Sheet(); s.poly([(8, 50), (48, 14), (48, 35), (92, 35), (92, 65), (48, 65), (48, 86)]); s.save("left")
s.im = s.im.transpose(Image.FLIP_LEFT_RIGHT); s.save("right")
s = Sheet() # turn the wheel this way
s.arc(62, 78, 46, 190, 285, 11); s.poly([(-1 + 3, 66), (36, 66), (17, 92)]); s.save("steer_left")
s.im = s.im.transpose(Image.FLIP_LEFT_RIGHT); s.save("steer_right")
s = Sheet() # horn
s.poly([(14, 40), (30, 40), (66, 16), (66, 84), (30, 60), (14, 60)]); s.arc(62, 50, 16, -50, 50, 6); s.arc(62, 50, 29, -42, 42, 6); s.save("horn")
s = Sheet() # wiper on its glass
s.arc(50, 86, 66, 218, 322, 6); s.arc(50, 86, 26, 218, 322, 6)
for t in (218, 322): s.line([(50 + r * math.cos(math.radians(t)), 86 + r * math.sin(math.radians(t))) for r in (26, 66)], 6)
s.line([(50, 88), (62, 26)], 6); s.disc(50, 88, 6); s.save("wiper")
s = Sheet() # all the switches
for x in (20, 41, 62):
    for y in (20, 41, 62): s.box(x, y, x + 16, y + 16, 4)
s.save("more")
