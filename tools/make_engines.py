#!/usr/bin/env python3
# Game loops from real engine recordings (tools/recordings, all CC0, see SOURCES.md there): python3 tools/make_engines.py   (needs numpy and ffmpeg)
# Every car but MUSCLE GT and WRC RALLY, whose computed sound the player likes. Writes assets/sound/<engine>_<k>_on.wav and _off.wav,
# one pair per engine speed. The speeds (`bands` in sound.gd) are printed at the end: a recording of another engine counts by its firing rate.
import os
import subprocess
import sys
import wave
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "sound")
RATE = 32000
BREATH = .18  # how loud the noise may be beside the engine
ROAR = {"bike_v4": .5}  # the same, for an engine whose rasp is noise
# recording: (cylinders, rpm) or (cylinders, (rpm at the start, at the end)), with more speeds between, evenly spaced, where it bends
REC = {"f1_lo": (8, (6261, 6536)), "f1_mid": (8, (6684, 6945)), "f1_hi": (8, (8718, 8673)),
       "v10_idle": (10, (1237, 1205)), "v10_lo": (10, (2657, 3527)), "v10_mid": (10, (4747, 5372)), "v10_hi": (10, (6842, 7615)),
       "v10_off": (10, (5381, 3760)), "v10_coast": (10, (6403, 6024)),
       "v12_idle": (12, (971, 962)), "v12_pull": (12, (2476, 3065)), "v12_off": (12, (2435, 1919)),
       "flat6_idle": (6, (1225, 1165)), "flat6_mid": (6, (2319, 2428)), "flat6_hi": (6, (3211, 3574)), "flat6_rev": (6, (2261, 2781)), "flat6_off": (6, (2136, 1639)),
       "v8p_idle": (8, (1129, 1049)), "v8p_lo": (8, (1634, 1625)), "v8p_mid": (8, (2718, 2804)), "v8p_hi": (8, (3685, 3746)), "v8p_off": (8, (3110, 2402)),
       "v8c_idle": (8, 602), "v8c_lo": (8, (2068, 1988)), "v8c_hi": (8, (3792, 3921)), "v8c_off": (8, (2977, 2183)),
       "v8a_idle": (8, 723), "v8a_lo": (8, (2127, 2280)), "v8x57_idle": (8, 805),
       "v8d_lo": (8, (2127, 2187)), "v8d_mid": (8, (3343, 3488)), "v8d_hi": (8, (5998, 6357)), "v8d_top": (8, (6927, 7452)), "v8d_off": (8, (5251, 4243)),
       "i6_idle": (6, 757), "i6big_idle": (6, 1419), "i6_rev": (6, (2874, 3054)), "i6_off": (6, (2995, 1991)),
       "s6_mid": (6, (3309, 3430)), "s6_rev": (6, (4270, 4766)), "s6_hi": (6, (7378, 8091)), "s6_off": (6, (5999, 4622)),
       "box4_lo": (4, (2184, 2609)), "box4_mid": (4, (3732, 4030)), "box4_hi": (4, (6865, 7321)),
       "190e_off_idle": (4, 1000), "190e_off_mid": (4, 2430), "190e_off_high": (4, 6300), "190e_on_mid": (4, 2560), "190e_on_high": (4, 6210),
       "bike12_idle": (4, 1184), "bike13_lo": (4, (2340, 2660, 3110)), "bike13_mid": (4, (3449, 4323)), "bike13_hi": (4, (6033, 6900)),
       "bike13_off": (4, (2723, 1530)), "bike6_idle": (4, 1141), "bike6_lo": (4, (5150, 5350, 5385)), "bike6_mid": (4, (8856, 8900, 8900)),
       "bike6_hi": (4, (13300, 12700, 12150)), "bike6_pull": (4, (10932, 11830, 12669)), "bike6_off": (4, (11700, 8350, 6225)), "bike6_coast": (4, (6900, 4400, 2808)),
       "v4_idle": (4, 1990), "v4_rev": (4, (3850, 4350, 4440, 4750, 4700)), "v4_off": (4, (3662, 3112, 2643, 2199)), "v4_coast": (4, (4845, 3906, 3570, 2896))}
# engine: cylinders its rpm counts with, recordings from slow to fast: one, or (with load, without), or (with load, without, rpm):
# the same turns of the engine played that fast, where nobody recorded it at that speed. A V8 in a 16 counts twice, half a firing apart.
CARS = {
    "f1": (8, [("f1_lo", "f1_lo", 4200), "f1_mid", "f1_hi", ("f1_hi", "f1_hi", 11000)]),
    "v10": (10, ["v10_idle", ("v10_lo", "v10_off"), ("v10_mid", "v10_off"), ("v10_hi", "v10_coast")]),
    "v12": (12, ["v12_idle", ("v12_pull", "v12_off"), ("v12_pull", "v12_off", 5200)]),
    "flat6": (6, ["flat6_idle", ("flat6_mid", "flat6_off"), ("flat6_hi", "flat6_rev"), ("flat6_hi", "flat6_rev", 6800)]),
    "v8p": (8, ["v8p_idle", "v8p_lo", ("v8p_mid", "v8p_off"), ("v8p_hi", "v8p_off", 3700), ("v8p_hi", "v8p_off", 7000)]),
    "v8c": (8, ["v8c_idle", ("v8c_lo", "v8c_off"), ("v8c_hi", "v8c_off"), ("v8c_hi", "v8c_off", 6200)]),
    "v8a": (8, ["v8a_idle", "v8a_lo", ("v8c_hi", "v8c_off"), ("v8d_top", "v8d_off")]),
    "v8d": (8, ["v8x57_idle", "v8d_lo", ("v8d_mid", "v8d_off"), ("v8d_hi", "v8d_off")]),
    "w16": (16, ["v8c_idle", "v8d_lo", ("v8d_mid", "v8d_off"), ("v8d_hi", "v8d_off")]),
    "s6": (6, ["i6_idle", "i6big_idle", ("s6_mid", "s6_off"), ("s6_rev", "s6_off"), ("s6_hi", "s6_off")]),
    "i6": (6, ["i6_idle", "i6big_idle", ("i6_rev", "i6_off"), ("i6_rev", "i6_off", 5000)]),
    "box4": (4, [("box4_lo", "box4_lo", 1200), "box4_lo", "box4_mid", "box4_hi"]),
    "coupe": (4, ["190e_off_idle", ("190e_on_mid", "190e_off_mid"), ("190e_on_high", "190e_off_high")]),
    # motorbikes: a V4, a 1300, a litre bike and a supercharged one
    "bike_v4": (4, ["v4_idle", ("v4_rev", "v4_off"), ("v4_rev", "v4_coast", 8000), ("v4_rev", "v4_coast", 12500)]),
    "bike_big": (4, ["bike12_idle", ("bike13_lo", "bike13_off"), ("bike13_mid", "bike6_coast"), ("bike13_hi", "bike6_off"), ("bike6_mid", "bike6_off", 9800)]),
    "bike_litre": (4, ["bike6_idle", ("bike13_lo", "bike13_off"), ("bike6_lo", "bike6_coast"), ("bike6_mid", "bike6_off"), ("bike6_hi", "bike6_off")]),
    "bike_blown": (4, ["bike12_idle", ("bike13_mid", "bike13_off", 2900), ("bike13_hi", "bike6_coast", 5600), ("bike6_mid", "bike6_off", 8200), ("bike6_pull", "bike6_off")]),
}
# loudness wanted per octave (Hz, dB): the recordings were made with all kinds of microphones, a phone plays little below 150 Hz,
# and a loud 2-5 kHz hurt the player's ears
TONE = np.array([(60, -14), (100, -6), (160, -1), (300, 0), (600, 0), (1000, -3), (2000, -8), (3000, -13), (5000, -21), (8000, -34), (16000, -56)], float)


def read(name):
    f = os.path.join(HERE, "recordings", name + ".flac")
    f = f if os.path.exists(f) else f[:-4] + "mp3"
    raw = subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-i", f, "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
                         check=True, capture_output=True).stdout
    return np.frombuffer(raw, "<f4").astype(float)


def longer(x, secs, seed):
    """A second of engine repeated is a stutter: pieces from random places, each laid where its wave fits the one before, into one long loop."""
    rng = np.random.default_rng(seed)
    x = x[400:-400]  # mp3 padding
    fade = int(RATE * .05)
    look = int(RATE * .03)  # more than one firing at any speed
    piece = min(int(RATE * .55), len(x) - look - fade - 1)
    ramp = np.sin(np.linspace(0, np.pi / 2, fade)) ** 2

    def fit(tail, near):  # start in x around `near` that continues `tail` best
        near = int(np.clip(near, 0, len(x) - piece - look))
        area = x[near:near + look + fade]
        score = np.correlate(area, tail, "valid") / np.sqrt(np.convolve(area ** 2, np.ones(fade), "valid") + 1e-9)
        return near + int(score.argmax())

    out = x[:piece].copy()
    while len(out) < RATE * secs:
        at = fit(out[-fade:], rng.integers(0, max(len(x) - piece - look, 1)))
        seg = x[at:at + piece]
        out[-fade:] = out[-fade:] * (1 - ramp) + seg[:fade] * ramp
        out = np.concatenate([out, seg[fade:]])
    # close the loop: cut the end where the wave fits the beginning
    head = out[:fade]
    area = out[-look - fade:]
    cut = len(out) - look - fade + int((np.correlate(area, head, "valid") / np.sqrt(np.convolve(area ** 2, np.ones(fade), "valid") + 1e-9)).argmax())
    out[:fade] = out[cut:cut + fade] * (1 - ramp) + head * ramp
    return out[:cut]


def turns(x, rpm):
    """The recording cut into turns of the engine (two of the crank: every cylinder has fired once), one a row, all of one length and in step.
    rpm: about how fast it runs, or (at the start, at the end), or more speeds between."""
    v = np.interp(np.linspace(0, 1, len(x)), np.linspace(0, 1, len(np.atleast_1d(rpm))), np.atleast_1d(rpm))
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / RATE)
    x = np.fft.irfft(X * (1j * f / 35) / (1 + 1j * f / 35), len(x))
    low = np.fft.irfft(X * (f < 2500), len(x))
    N = round(RATE * 120 / v.mean())
    guess = RATE * 120 / v
    # the true length of a turn near each place: the distance at which the wave repeats best, taken over two turns
    at, long, sure = [], [], []
    i = 0
    while True:
        n = guess[min(i, len(x) - 1)]
        w, a0, a1 = int(max(4 * n, RATE * .1)), int(1.88 * n), int(2.12 * n) + 2
        if i + a1 + w > len(x):
            break
        a, b = low[i:i + w], low[i + a0:i + a1 + w]
        m = 2 ** int(np.ceil(np.log2(len(b))))
        c = np.fft.irfft(np.fft.rfft(b, m) * np.conj(np.fft.rfft(a, m)), m)[:a1 - a0]
        e = np.cumsum(np.r_[0, b * b])
        c /= np.sqrt((a * a).sum() * (e[w:w + a1 - a0] - e[:a1 - a0]) + 1e-12)
        k = int(c.argmax())
        d = .5 * (c[k - 1] - c[k + 1]) / (c[k - 1] - 2 * c[k] + c[k + 1]) if 0 < k < len(c) - 1 else 0
        at.append(i + w / 2 + n)
        long.append((a0 + k + d) / 2 / np.interp(i + w / 2 + n, np.arange(len(x)), guess))
        sure.append(max(c[k], .01) ** 4)
        i += max(int(n / 2), 80)
    ease = lambda v: np.convolve(np.pad(v, 5, "edge"), np.hanning(11), "valid")
    size = guess * np.interp(np.arange(len(x)), at, ease(np.array(long) * sure) / ease(np.array(sure)))
    phase = np.cumsum(1 / size)
    phase -= phase[0]
    M = int(phase[-1])
    src = np.interp(np.arange(M * N) / N, phase, np.arange(len(x)))
    i = np.clip(src.astype(int), 1, len(x) - 3)
    f = src - i
    a, b, c, d = x[i - 1], x[i], x[i + 1], x[i + 2]
    T = (b + .5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)))).reshape(M, N)
    T *= np.sqrt((T * T).mean() / (T * T).mean(1, keepdims=True).clip(1e-9))
    F = np.fft.rfft(T, axis=1)
    k = np.arange(F.shape[1])
    lim = max(2, N // 60)
    for _ in range(3):  # small shifts: each turn lies on the mean of those around it
        c = np.fft.irfft(np.conj(F) * around(F, 6) * (k < N * 2000 / RATE), N, axis=1)
        s = np.concatenate([c[:, -lim:], c[:, :lim + 1]], 1).argmax(1) - lim
        F = F * np.exp(-2j * np.pi * k * s[:, None] / N)
    return np.fft.irfft(F, N, axis=1)


def around(T, wide):  # each row the mean of the rows near it
    out, n = np.zeros_like(T), np.zeros((len(T), 1))
    far = min(int(3 * wide), len(T) - 1)
    for j in range(-far, far + 1):
        w = np.exp(-.5 * (j / wide) ** 2)
        a, b = max(0, j), min(len(T), len(T) + j)
        out[a - j:b - j] += w * T[a:b]
        n[a - j:b - j] += w
    return out / n


def engine(T, secs, seed, breath):
    """A loop of whole turns, slowly there and back through the recording, so it closes by itself. What repeats from turn to turn is the engine;
    the rest (wind, tyres, the microphone) is noise, and only a breath of it stays."""
    M, N = T.shape
    A = around(T, max(2.5, RATE * 120 / N / 700))  # at idle few turns count: its unevenness is real
    rest = T - A
    rest *= min(1, breath * np.sqrt((A * A).mean() / (rest * rest).mean()))
    A = A + (A[:, :1] - A[:, -1:]) * np.arange(N) / N  # each turn ends where it begins
    L = round(secs * RATE / N)
    at = (M - 1) * (.5 - .5 * np.cos(2 * np.pi * np.arange(L * N) / (L * N)))  # which turn is heard, sample by sample
    i = np.clip(at.astype(int), 0, M - 2)
    n = np.tile(np.arange(N), L)
    y = A[i, n] * (1 - at + i) + A[i + 1, n] * (at - i)
    rng = np.random.default_rng(seed)
    a, b = (rest[rng.permutation(np.resize(np.arange(M), L))] * np.sin(np.pi * np.arange(N) / N) for _ in "ab")  # one swells while the other fades
    return y + a.ravel() + np.roll(b.ravel(), N // 2)


def balance(x, load):
    X = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / RATE)
    mid = 2 ** np.arange(np.log2(50), np.log2(15000), .25)
    have = np.array([10 * np.log10((np.abs(X[(f > c / 1.42) & (f < c * 1.42)]) ** 2).sum() + 1e-12) for c in mid])
    want = np.interp(np.log2(mid), np.log2(TONE[:, 0]), TONE[:, 1])
    if not load:  # foot off: duller
        want = want - 5 * np.maximum(np.log2(mid / 400), 0)
    use = (mid > 120) & (mid < 2500)
    gain = np.clip((want - have) - (want - have)[use].mean(), -24, 11)
    X *= 10 ** (np.interp(np.log2(np.maximum(f, 1)), np.log2(mid), gain) * np.where(f < 2000, .75, 1) / 20)
    X *= (1j * f / 85) / (1 + 1j * f / 85)
    return level_to(np.fft.irfft(X, len(x)), .24)


def level_to(x, rms):  # one loudness for all, sound.gd sets the level; rare peaks are rounded off
    x = x * rms / np.sqrt((x * x).mean())
    return np.where(np.abs(x) > .7, np.sign(x) * (.7 + .24 * np.tanh((np.abs(x) - .7) / .24)), x)


def roll(secs=2.0):
    """Rolling tyres, shaped noise: a loop by construction, because it is built from whole waves."""
    rng = np.random.default_rng(3)
    n = int(RATE * secs)
    f = np.fft.rfftfreq(n, 1 / RATE)
    peak = lambda hz, q: 1 / (1 + 1j * q * (f / hz - hz / np.maximum(f, 1)))
    out = np.fft.irfft(np.fft.rfft(rng.normal(size=n)) * (peak(230, 1.2) + .5 * peak(720, 1.0)) / (1 + 1j * f / 1800), n)
    return level_to(out * (1 + .12 * np.sin(9 * np.arange(n) / n * 2 * np.pi)), .20)


def save(name, x, loops=True):
    assert np.abs(x).max() < .95 and (not loops or abs(x[0] - x[-1]) <= np.abs(np.diff(x)).max()), name
    with wave.open(os.path.join(OUT, name + ".wav"), "wb") as w:
        w.setparams((1, 2, RATE, 0, "NONE", ""))
        w.writeframes((x * 32767).astype("<i2").tobytes())


def main():
    for name in sys.argv[1:] or CARS:
        cylinders, recs = CARS[name]
        bands = []
        for k, rec in enumerate(recs):
            on, off, *fast = rec if isinstance(rec, tuple) else (rec, rec)
            count, rpm = REC[on]
            twice = cylinders == 16
            bands.append(round(fast[0] if fast else count * np.mean(rpm) / (8 if twice else cylinders)))
            for load, r in ((1, on), (0, off)):
                T = turns(read(r)[400:-400], REC[r][1])  # without the mp3 padding
                N = round(RATE * 120 * REC[r][0] / (8 if twice else cylinders) / bands[-1])
                T = np.fft.irfft(np.fft.rfft(T, axis=1)[:, :N // 2 + 1], N, axis=1)
                if twice:
                    T = T + np.roll(T, N // 16, axis=1)
                save("%s_%d_%s" % (name, k, "on" if load else "off"), balance(engine(T, 2.4, 10 * k + load, ROAR.get(name, BREATH)), load))
        print(name, bands)
    if sys.argv[1:]:
        return
    save("tyre_roll", roll())
    save("tyre_squeal", level_to(longer(read("tyre_squeal"), 3.2, 1), .20))
    pop = read("bf2")
    pop[-1600:] *= np.linspace(1, 0, 1600)
    save("backfire", pop * .8 / np.abs(pop).max(), False)


if __name__ == "__main__":
    main()
