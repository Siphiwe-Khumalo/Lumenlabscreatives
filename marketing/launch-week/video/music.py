"""Original 30-second background track for the Pingo intro video, synthesised from scratch with numpy.

No samples or third-party audio, so there is nothing to license. Amapiano-flavoured: 112 BPM,
log-drum bass, shakers, warm chords and a marimba-style hook in F major (F – C – Dm – Bb).

    python3 music.py out.wav
"""
import sys
import wave

import numpy as np

SR = 44100
DUR = 30.0
BPM = 112.0
BEAT = 60.0 / BPM
N = int(SR * DUR)
rng = np.random.default_rng(7)


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def env(n, a, d, s=0.0, r=0.0):
    """Attack/decay (exponential) envelope of n samples; a, d, r in seconds."""
    t = np.arange(n) / SR
    e = np.where(t < a, t / max(a, 1e-4), s + (1 - s) * np.exp(-(t - a) / max(d, 1e-4)))
    if r > 0:
        tail = int(r * SR)
        if tail < n:
            e[-tail:] *= np.linspace(1, 0, tail)
    return e


def add(buf, start, sig, gain=1.0):
    i = int(start * SR)
    if i >= len(buf):
        return
    sig = sig[: len(buf) - i]
    buf[i : i + len(sig)] += sig * gain


def onepole_fast(x, cutoff):
    """Fast one-pole low-pass using FFT-domain filtering (zero-phase, fine for pads)."""
    f = np.fft.rfftfreq(len(x), 1 / SR)
    h = 1 / np.sqrt(1 + (f / cutoff) ** 4)
    return np.fft.irfft(np.fft.rfft(x) * h, len(x))


def highpass_fft(x, cutoff):
    f = np.fft.rfftfreq(len(x), 1 / SR)
    h = 1 / np.sqrt(1 + (cutoff / np.maximum(f, 1)) ** 4)
    return np.fft.irfft(np.fft.rfft(x) * h, len(x))


def reverb(x, seconds=1.8, mix=0.25):
    n = int(seconds * SR)
    ir = rng.standard_normal(n) * np.exp(-np.arange(n) / SR * (6.9 / seconds))
    ir = onepole_fast(ir, 6000)
    ir /= np.sqrt(np.sum(ir**2))
    m = len(x) + n
    wet = np.fft.irfft(np.fft.rfft(x, m) * np.fft.rfft(ir, m), m)[: len(x)]
    return x * (1 - mix) + wet * mix * 1.6


# Song layout (seconds) mirrors the video: intro 0–5, groove 5–10, app 10–19, bigger picture 19–25, finale 25–30.
bars = int(np.ceil(DUR / (4 * BEAT)))
CHORDS = [  # F, C/E, Dm, Bb  (voicings in MIDI)
    [53, 57, 60, 64, 67],
    [52, 55, 60, 64, 67],
    [50, 57, 60, 62, 65],
    [46, 53, 58, 62, 65],
]
ROOTS = [41, 36, 38, 34]

pads = np.zeros(N)
bass = np.zeros(N)
drums = np.zeros(N)
hook = np.zeros(N)

# Pads: detuned saw stack, swells in over the first 2 s, holds through, blooms at the finale.
for b in range(bars):
    t0 = b * 4 * BEAT
    ch = CHORDS[b % 4]
    n = int(4 * BEAT * SR) + int(0.4 * SR)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    for m in ch:
        for det in (-0.08, 0.0, 0.08):
            f = hz(m + det)
            ph = (f * t) % 1.0
            sig += (2 * ph - 1) * 0.06
    sig *= env(n, 0.25, 99, 1.0, 0.5)
    add(pads, t0, sig)
pads = onepole_fast(pads, 3400)
t_all = np.arange(N) / SR
pad_level = np.clip(t_all / 1.2, 0, 1) * 0.75
pad_level = np.where(t_all > 25, 0.75 + 0.35 * np.clip((t_all - 25) / 1.0, 0, 1), pad_level)
pads *= pad_level

# Log drum: sine with a fast downward pitch glide and soft saturation; syncopated pattern from 5 s.
LOG_PATTERN = [0, 3, 6, 10, 11, 14]  # 16th steps in a bar
for b in range(bars):
    t0 = b * 4 * BEAT
    if t0 < 8 * BEAT or t0 >= 25:  # enters on bar 3 (~4.3 s)
        continue
    root = ROOTS[b % 4]
    for i, step in enumerate(LOG_PATTERN):
        st = t0 + step * BEAT / 4
        n = int(0.42 * SR)
        t = np.arange(n) / SR
        f0 = hz(root + (12 if i in (2, 4) else 0) + 12)
        f = f0 * (1 + 1.2 * np.exp(-t * 40))
        ph = 2 * np.pi * np.cumsum(f) / SR
        s = np.tanh(2.2 * np.sin(ph)) * env(n, 0.003, 0.16)
        add(bass, st, s, 0.24)

# Kick on 1 and the "and of 2"; claps on 2 & 4 from 10 s; shakers on 16ths from 2.5 s.
def kick():
    n = int(0.35 * SR)
    t = np.arange(n) / SR
    f = 50 + 110 * np.exp(-t * 30)
    return np.sin(2 * np.pi * np.cumsum(f) / SR) * env(n, 0.002, 0.12)


def clap():
    n = int(0.25 * SR)
    s = rng.standard_normal(n)
    s = highpass_fft(onepole_fast(s, 5000), 900)
    e = np.zeros(n)
    for off in (0, 0.01, 0.022):
        e += np.roll(env(n, 0.001, 0.05), int(off * SR))
    return s * e * 0.35


def shaker(acc):
    n = int(0.07 * SR)
    s = highpass_fft(rng.standard_normal(n), 6000)
    return s * env(n, 0.004, 0.025) * (0.30 if acc else 0.18)


K, C = kick(), clap()
for b in range(bars):
    t0 = b * 4 * BEAT
    for s16 in range(16):
        st = t0 + s16 * BEAT / 4
        if st >= DUR:
            break
        if 2.5 <= st < 25.0:
            add(drums, st, shaker(s16 % 4 == 2))
        if 4.3 <= st < 25.0 and s16 in (0, 6, 8):
            add(drums, st, K, 0.75)
        if 10.0 <= st < 25.0 and s16 in (4, 12):
            add(drums, st, C)
# Little riser into 10 s and 19 s (filtered noise swell).
for end in (10.0, 19.0):
    n = int(1.2 * SR)
    s = highpass_fft(rng.standard_normal(n), 3000) * np.linspace(0, 1, n) ** 2 * 0.08
    add(drums, end - 1.2, s)
# Finale hit at 25 s.
add(drums, 25.0, K, 1.0)

# Marimba-style hook: bright sine + 4th harmonic, quick decay; soft from ~4 s, full from 10 s.
HOOK = [  # (16th step, scale degree offset in semitones from chord top)
    (0, 72), (3, 74), (6, 77), (8, 76), (10, 72), (12, 74), (14, 69),
]
for b in range(bars):
    t0 = b * 4 * BEAT
    if not (4.2 <= t0 < 25.0):
        continue
    lvl = 1.0 if t0 >= 9.9 else 0.55
    shift = [0, -5, -3, -7][b % 4]
    for step, m in HOOK:
        st = t0 + step * BEAT / 4
        n = int(0.6 * SR)
        t = np.arange(n) / SR
        f = hz(m + shift + 12 if b % 8 >= 4 and step == 6 else m + shift)
        s = (np.sin(2 * np.pi * f * t) + 0.35 * np.sin(2 * np.pi * 4 * f * t) * np.exp(-t * 30)) * env(n, 0.002, 0.22)
        add(hook, st, s, 0.36 * lvl)

# Finale: a bell chord at 25 s that rings out.
n = int(5 * SR)
t = np.arange(n) / SR
bell = np.zeros(n)
for m in (65, 69, 72, 77, 81):
    f = hz(m)
    bell += (np.sin(2 * np.pi * f * t) + 0.3 * np.sin(2 * np.pi * 2.76 * f * t) * np.exp(-t * 3)) * np.exp(-t * 0.9)
add(hook, 25.0, bell, 0.09)

mix = reverb(pads + hook, 2.2, 0.3) + reverb(bass, 0.6, 0.08) + reverb(drums, 0.8, 0.12)
fade_in = np.clip(t_all / 0.3, 0, 1)
fade_out = np.clip((DUR - t_all) / 1.6, 0, 1)
mix *= fade_in * fade_out
mix /= np.max(np.abs(mix)) + 1e-9
mix *= 0.89  # ~ -1 dBFS peak

stereo = np.stack([mix, np.roll(mix, int(0.004 * SR)) * 0.98 + mix * 0.02], axis=1)
pcm = (np.clip(stereo, -1, 1) * 32767).astype("<i2")
with wave.open(sys.argv[1] if len(sys.argv) > 1 else "music.wav", "wb") as w:
    w.setnchannels(2)
    w.setsampwidth(2)
    w.setframerate(SR)
    w.writeframes(pcm.tobytes())
print("wrote", len(pcm) / SR, "s")
