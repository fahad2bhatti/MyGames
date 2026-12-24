#!/usr/bin/env python3
# Game loops from real engine recordings (tools/recordings, all CC0, see SOURCES.md there): python3 tools/make_engines.py   (needs numpy and ffmpeg)
# Every car but MUSCLE GT and WRC RALLY, whose computed sound the player likes. Writes assets/sound/<car>_<k>_on.wav and _off.wav,
# one pair per engine speed. The speeds (`bands` in sound.gd) are printed at the end: a recording of another engine counts by its firing rate.
import os
import subprocess
import wave
import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "sound")
RATE = 32000
# recording: (cylinders, rpm)
REC = {"f1_v6_b": (6, 5715), "f1_v6_c": (6, 7037), "f1_v8_a": (8, 7141), "f1_v8_b": (8, 8048), "v10a_idle": (10, 1602), "v10a_rev": (10, 3735),
       "v8f_idle": (8, 1087), "v8f_rev": (8, 1657), "v8f_hi": (8, 4342), "v8x57_idle": (8, 805), "v8x57_rev": (8, 1444), "v8xbb_rev": (8, 2265),
       "v8xsc_hi": (8, 6478), "v8xcam_idle": (8, 1036), "i6_idle": (6, 757), "i6big_idle": (6, 1419), "i6t_rev": (6, 3530),
       "190e_off_idle": (4, 1000), "190e_off_mid": (4, 2430), "190e_off_high": (4, 6300), "190e_on_mid": (4, 2560), "190e_on_high": (4, 6210)}
# car: cylinders its rpm counts with, recordings from slow to fast (a pair = with load, without)
CARS = {
    "f1": (8, ["f1_v6_b", "f1_v8_a", "f1_v8_b"]),
    "sapphire": (8, ["v8f_idle", "v8f_rev", "v8f_hi"]),
    "coupe": (4, ["190e_off_idle", ("190e_on_mid", "190e_off_mid"), ("190e_on_high", "190e_off_high")]),
    "jdm": (6, ["i6_idle", "i6big_idle", "i6t_rev", "f1_v6_c"]),
    "retro": (8, ["v8x57_idle", "v8x57_rev", "v8xbb_rev", "v8xsc_hi"]),
    "shaheen": (10, ["v10a_idle", "v10a_rev", "f1_v8_a"]),
    "sultan": (8, ["v8xcam_idle", "v8xbb_rev", "v10a_rev", "v8xsc_hi"]),
    "sehra": (6, ["i6_idle", "i6big_idle", "v8f_rev", "i6t_rev"]),
    "bagola": (4, ["v8x57_idle", "v8f_rev", "v8xbb_rev", "190e_off_high"]),
}
# loudness wanted per octave (Hz, dB): the recordings were made with all kinds of microphones, a phone plays little below 150 Hz,
# and a loud 2-5 kHz hurt the player's ears
TONE = np.array([(60, -14), (100, -6), (160, -1), (300, 0), (600, 0), (1000, -3), (2000, -9), (3000, -15), (5000, -24), (8000, -38), (16000, -60)], float)


def read(name):
    raw = subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-i", os.path.join(HERE, "recordings", name + ".mp3"), "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"],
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
    for car, (cylinders, recs) in CARS.items():
        bands = []
        for k, rec in enumerate(recs):
            pair = rec if isinstance(rec, tuple) else (rec, rec)
            speeds = [REC[r][0] * REC[r][1] / cylinders for r in pair]
            bands.append(round(speeds[0]))
            for load in (1, 0):
                x = read(pair[1 - load])
                pitch = speeds[0] / speeds[1 - load]  # both of a pair at the same speed
                x = np.interp(np.arange(0, len(x) - 1, pitch), np.arange(len(x)), x)
                save("%s_%d_%s" % (car, k, "on" if load else "off"), balance(longer(x, 3.2, 10 * k + load), load))
        print(car, bands)
    save("tyre_roll", roll())
    save("tyre_squeal", level_to(longer(read("tyre_squeal"), 3.2, 1), .20))
    pop = read("bf2")
    pop[-1600:] *= np.linspace(1, 0, 1600)
    save("backfire", pop * .8 / np.abs(pop).max(), False)


if __name__ == "__main__":
    main()
