"""Generates the two ambient music loops procedurally (no samples, so no licence
is needed: they are original to this project and released CC0 along with it).

    python tools/make_music.py   ->  assets/audio/ambient_calm.wav, ambient_tense.wav

Each loop renders a little longer than LOOP seconds and the tail is crossfaded
into the head, so it repeats without a click.
"""
import math
import os
import random
import struct
import wave

RATE = 22050
LOOP = 24.0
FADE = 2.0
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "audio")


def note(n):
    """MIDI note number -> Hz."""
    return 440.0 * 2 ** ((n - 69) / 12.0)


def render(fn, seconds):
    return [fn(i / RATE) for i in range(int(seconds * RATE))]


def make_loop(fn, seed):
    random.seed(seed)
    total = LOOP + FADE
    data = render(fn, total)
    n = int(LOOP * RATE)
    f = int(FADE * RATE)
    out = data[:n]
    for i in range(f):
        a = i / f
        out[i] = out[i] * a + data[n + i] * (1.0 - a)
    peak = max(abs(x) for x in out) or 1.0
    return [x / peak * 0.8 for x in out]


def save(name, samples):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(max(-1, min(1, s)) * 32000)) for s in samples))
    print("wrote", path, len(samples) / RATE, "s")


class Noise:
    """Smoothed noise for wind/hiss (one-pole low-pass)."""

    def __init__(self, cutoff):
        self.y = 0.0
        self.k = 1.0 - math.exp(-2 * math.pi * cutoff / RATE)

    def __call__(self):
        self.y += (random.uniform(-1, 1) - self.y) * self.k
        return self.y


# ------------------------------------------------------------------ calm (Earth / base)
# Warm A-minor-9 pad that slowly breathes, a soft wind bed and sparse
# pentatonic bell notes, like a quiet morning before the heat.
CALM_CHORDS = [[45, 52, 60, 64, 71], [41, 48, 57, 64, 67], [43, 50, 59, 62, 69], [40, 47, 55, 64, 71]]
BELLS = [69, 72, 74, 76, 79, 81, 84]
calm_wind = Noise(400)
bell_times = [(t, random.Random(int(t * 10)).choice(BELLS)) for t in
              [1.3, 3.9, 5.1, 8.2, 10.6, 11.4, 14.0, 16.7, 18.1, 20.9, 22.4, 25.0]]


def calm(t):
    seg = LOOP / len(CALM_CHORDS)
    idx = int(t / seg) % len(CALM_CHORDS)
    nxt = (idx + 1) % len(CALM_CHORDS)
    local = (t % seg) / seg
    mix = max(0.0, (local - 0.8) / 0.2)   # glide into the next chord
    s = 0.0
    for k, (a, b) in enumerate(zip(CALM_CHORDS[idx], CALM_CHORDS[nxt])):
        f = note(a) * (1 - mix) + note(b) * mix
        amp = 0.16 if k == 0 else 0.09
        breathe = 0.75 + 0.25 * math.sin(2 * math.pi * t / 8.0 + k)
        s += amp * breathe * (math.sin(2 * math.pi * f * t) + 0.5 * math.sin(2 * math.pi * f * 1.003 * t + k))
    s += calm_wind() * 0.35 * (0.6 + 0.4 * math.sin(2 * math.pi * t / 12.0))
    for bt, bn in bell_times:
        d = t - bt
        if 0 <= d < 3.0:
            f = note(bn)
            env = math.exp(-d * 2.2) * min(1.0, d * 200)
            s += 0.12 * env * (math.sin(2 * math.pi * f * t) + 0.3 * math.sin(2 * math.pi * f * 2.76 * t))
    return s


# ------------------------------------------------------------------ tense (expedition)
# Low D drone with a rubbing minor second, a pulsing 108 bpm heartbeat and a
# hiss that swells: time is running out.
BPM = 108
beat = 60.0 / BPM
tense_hiss = Noise(2500)
tense_rumble = Noise(90)


def tense(t):
    s = 0.0
    for f, a in [(note(38), 0.28), (note(45), 0.12), (note(50), 0.1), (note(51), 0.05)]:
        wob = 1.0 + 0.002 * math.sin(2 * math.pi * 0.25 * t)
        s += a * math.sin(2 * math.pi * f * wob * t)
    # Heartbeat: two thumps per bar of 2 beats.
    pos = t % (beat * 2)
    for off, amp in [(0.0, 1.0), (0.22, 0.6)]:
        d = pos - off
        if 0 <= d < 0.25:
            env = math.exp(-d * 18)
            s += 0.55 * amp * env * math.sin(2 * math.pi * (55 + 40 * math.exp(-d * 30)) * d)
    # Ticking pulse on off-beats.
    p8 = t % (beat / 2)
    if p8 < 0.03:
        s += 0.08 * math.sin(2 * math.pi * 1800 * p8) * (1 - p8 / 0.03)
    swell = 0.5 + 0.5 * math.sin(2 * math.pi * t / 12.0 - 1.5)
    s += tense_hiss() * 0.25 * swell + tense_rumble() * 0.9
    # A high, uneasy motif every 6 s.
    m = t % 6.0
    if 3.0 <= m < 5.5:
        d = m - 3.0
        f = note(74) if d < 1.2 else note(75)
        s += 0.05 * math.sin(2 * math.pi * f * t) * math.sin(math.pi * d / 2.5)
    return s


if __name__ == "__main__":
    save("ambient_calm.wav", make_loop(calm, 7))
    save("ambient_tense.wav", make_loop(tense, 11))
