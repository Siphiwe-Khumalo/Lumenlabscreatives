"""Original 30-second festive soundtrack for the Pingo festive video, synthesised with numpy.

No samples or third-party audio. Amapiano / Afro-pop flavour at 112 BPM in F major:
warm pads and sleigh-bell shakers to open, log drum and groove from 4 s, claps and a marimba
hook for Christmas, a build with a snare roll into the New Year countdown, then a big
chord, bells and firework sound effects (synced to timeline.BURSTS) for the finale.

    python3 music.py music.wav
"""
import sys
import wave

import numpy as np

from timeline import BURSTS, DUR

SR = 44100
BPM = 112.0
BEAT = 60.0 / BPM
N = int(SR * DUR)
rng = np.random.default_rng(12)
T = np.arange(N) / SR


def hz(m):
    return 440.0 * 2 ** ((m - 69) / 12)


def env(n, a, d, s=0.0):
    t = np.arange(n) / SR
    return np.where(t < a, t / max(a, 1e-4), s + (1 - s) * np.exp(-(t - a) / max(d, 1e-4)))


def add(buf, start, sig, gain=1.0):
    i = int(start * SR)
    if i < 0:
        sig, i = sig[-i:], 0
    if i >= len(buf):
        return
    sig = sig[: len(buf) - i]
    buf[i: i + len(sig)] += sig * gain


def lp(x, cutoff):
    f = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(np.fft.rfft(x) / np.sqrt(1 + (f / cutoff) ** 4), len(x))


def hp(x, cutoff):
    f = np.fft.rfftfreq(len(x), 1 / SR)
    return np.fft.irfft(np.fft.rfft(x) / np.sqrt(1 + (cutoff / np.maximum(f, 1)) ** 4), len(x))


def reverb(x, seconds, mix):
    n = int(seconds * SR)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / SR * (6.9 / seconds))
    ir = lp(ir, 6500)
    ir /= np.sqrt(np.sum(ir ** 2))
    m = len(x) + n
    wet = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(ir, m), m)[: len(x)]
    return x * (1 - mix) + wet * mix * 1.6


def ramp(a, b, t0, t1):
    return a + (b - a) * np.clip((T - t0) / max(t1 - t0, 1e-6), 0, 1)


bars = int(np.ceil(DUR / (4 * BEAT)))
CHORDS = [[53, 57, 60, 64, 67], [50, 57, 60, 62, 65], [46, 53, 58, 62, 65], [48, 52, 55, 60, 64]]  # Fmaj7 Dm7 Bbmaj7 C
ROOTS = [41, 38, 34, 36]

pads, bass, drums, keys, fx = (np.zeros(N) for _ in range(5))

# Pads: detuned saws, gentle from the first second, bloom at the finale.
for b in range(bars):
    n = int(4 * BEAT * SR) + int(0.5 * SR)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    for m in CHORDS[b % 4]:
        for det in (-0.07, 0.0, 0.07):
            sig += (2 * ((hz(m + det) * t) % 1.0) - 1) * 0.055
    add(pads, b * 4 * BEAT, sig * env(n, 0.3, 99, 1.0))
pads = lp(pads, 3200) * (ramp(0, 0.7, 0, 1.5) + ramp(0, 0.35, 24.0, 24.6))

# Sleigh bells: bright metallic noise on 8ths (16ths from 10 s), the festive signature.
def bell_shake(acc):
    n = int(0.09 * SR)
    s = hp(rng.standard_normal(n), 7000)
    jingle = sum(np.sin(2 * np.pi * f * np.arange(n) / SR) for f in (5200, 6900, 8800)) * 0.25
    return (s + jingle) * env(n, 0.003, 0.03) * (0.22 if acc else 0.13)


for b in range(bars):
    for s16 in range(16):
        st = b * 4 * BEAT + s16 * BEAT / 4
        if st >= 24.0:
            break
        if (st < 10 and s16 % 2 == 0) or (10 <= st):
            add(drums, st, bell_shake(s16 % 4 == 2), 0.6 if st < 4 else 1.0)

# Log drum (amapiano) and kick from bar 3 (~4.3 s) until the drop at 24 s.
def kick():
    n = int(0.35 * SR)
    t = np.arange(n) / SR
    return np.sin(2 * np.pi * np.cumsum(50 + 110 * np.exp(-t * 30)) / SR) * env(n, 0.002, 0.12)


def clap():
    n = int(0.25 * SR)
    s = hp(lp(rng.standard_normal(n), 5000), 900)
    e = sum(np.roll(env(n, 0.001, 0.05), int(o * SR)) for o in (0, 0.01, 0.022))
    return s * e * 0.35


K, C = kick(), clap()
LOG = [0, 3, 6, 10, 11, 14]
for b in range(bars):
    t0 = b * 4 * BEAT
    if not (8 * BEAT - 0.01 <= t0 < 24.0):
        continue
    for i, step in enumerate(LOG):
        st = t0 + step * BEAT / 4
        n = int(0.42 * SR)
        t = np.arange(n) / SR
        f0 = hz(ROOTS[b % 4] + 12 + (12 if i in (2, 4) else 0))
        s = np.tanh(2.2 * np.sin(2 * np.pi * np.cumsum(f0 * (1 + 1.2 * np.exp(-t * 40))) / SR)) * env(n, 0.003, 0.16)
        add(bass, st, s, 0.24)
    for s16 in (0, 6, 8):
        add(drums, t0 + s16 * BEAT / 4, K, 0.75)
    if t0 >= 10.0 - 0.2:
        for s16 in (4, 12):
            add(drums, t0 + s16 * BEAT / 4, C)

# Snare roll + riser into the countdown (21–24 s), then a finale hit.
roll_t = 21.0
while roll_t < 24.0:
    n = int(0.08 * SR)
    s = hp(lp(rng.standard_normal(n), 6000), 1200) * env(n, 0.001, 0.03)
    add(drums, roll_t, s, 0.12 + 0.3 * (roll_t - 21.0) / 3.0)
    roll_t += BEAT / 4 if roll_t < 22.5 else BEAT / 8
n = int(3.0 * SR)
add(fx, 21.0, hp(rng.standard_normal(n), 2500) * np.linspace(0, 1, n) ** 2.5 * 0.10)
add(drums, 24.0, K, 1.1)
add(drums, 24.0, C, 1.0)

# Marimba hook from 4 s (soft) — full from 10 s — an octave up for the New Year build.
HOOK = [(0, 72), (3, 74), (6, 77), (8, 76), (10, 72), (12, 74), (14, 69)]
for b in range(bars):
    t0 = b * 4 * BEAT
    if not (4.2 <= t0 < 24.0):
        continue
    lvl = 0.5 if t0 < 9.9 else 1.0
    up = 12 if t0 >= 17.0 else 0
    shift = [0, -3, -7, -5][b % 4]
    for step, m in HOOK:
        n = int(0.6 * SR)
        t = np.arange(n) / SR
        f = hz(m + shift + up)
        s = (np.sin(2 * np.pi * f * t) + 0.35 * np.sin(2 * np.pi * 4 * f * t) * np.exp(-t * 30)) * env(n, 0.002, 0.22)
        add(keys, t0 + step * BEAT / 4, s, 0.30 * lvl)

# Opening and finale bells (celesta-like).
def bell(m, dur=3.0):
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = hz(m)
    return (np.sin(2 * np.pi * f * t) + 0.3 * np.sin(2 * np.pi * 2.76 * f * t) * np.exp(-t * 3)
            + 0.15 * np.sin(2 * np.pi * 5.4 * f * t) * np.exp(-t * 6)) * np.exp(-t * 1.1)


for i, m in enumerate([77, 81, 84, 89]):  # opening sparkle arpeggio
    add(keys, 0.35 + i * 0.22, bell(m), 0.10)
for m in (65, 69, 72, 77, 81):  # finale chord
    add(keys, 24.0, bell(m, 5.5), 0.08)
for i, m in enumerate([84, 81, 77, 81, 84, 89]):  # finale melody
    add(keys, 24.9 + i * BEAT, bell(m, 2.5), 0.085)

# Fireworks: launch whistle, boom and crackle at each burst.
for (tb, x, y, pal, size) in BURSTS:
    n = int(0.7 * SR)
    t = np.arange(n) / SR
    whistle = np.sin(2 * np.pi * np.cumsum(900 + 1400 * t / 0.7) / SR) * np.linspace(0.2, 1, n) * 0.025
    add(fx, tb - 0.7, whistle + hp(rng.standard_normal(n), 3000) * np.linspace(0, 1, n) * 0.012)
    n = int(1.4 * SR)
    t = np.arange(n) / SR
    boom = np.sin(2 * np.pi * np.cumsum(70 * np.exp(-t * 3) + 30) / SR) * np.exp(-t * 9) * 0.5
    boom += lp(rng.standard_normal(n), 1200) * np.exp(-t * 7) * 0.35
    add(fx, tb, boom, 0.55 * min(size, 1.2))
    for _ in range(int(26 * size)):  # crackle tail
        ct = tb + 0.25 + rng.random() * 1.2
        m = int(0.012 * SR)
        add(fx, ct, hp(rng.standard_normal(m), 4000) * env(m, 0.0005, 0.003), 0.10 * rng.random())

mix = (reverb(pads + keys, 2.4, 0.32) + reverb(bass, 0.6, 0.08) + reverb(drums, 0.8, 0.12)
       + reverb(fx, 1.6, 0.25))
mix *= np.clip(T / 0.25, 0, 1) * np.clip((DUR - T) / 1.4, 0, 1)
mix /= np.max(np.abs(mix)) + 1e-9
mix *= 0.89
stereo = np.stack([mix, np.roll(mix, int(0.004 * SR)) * 0.98 + mix * 0.02], axis=1)
with wave.open(sys.argv[1] if len(sys.argv) > 1 else 'music.wav', 'wb') as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes((np.clip(stereo, -1, 1) * 32767).astype('<i2').tobytes())
print('wrote', DUR, 's')
