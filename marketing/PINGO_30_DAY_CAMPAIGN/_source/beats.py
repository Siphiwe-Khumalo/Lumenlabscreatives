"""Original amapiano-style beats, synthesised from scratch (no samples, no third-party music).

Builds per-video soundtracks timed to each animation (pings on chat bubbles / notifications,
a tick-tock and drop on the 2027 countdown), then muxes them into WhatsApp-ready MP4s (<8 MB).
Also writes three 30 s loops as MP3s.

Needs numpy + scipy.  Run after video.cjs and events.cjs.
"""
import json, os, subprocess, wave
import numpy as np
from scipy.signal import butter, sosfilt

SR = 44100
BPM = 113
S16 = 60 / BPM / 4            # one 16th note
SWING = 0.17 * S16            # late off-16ths, the amapiano shuffle
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
rng = np.random.default_rng(7)

def hz(midi): return 440.0 * 2 ** ((midi - 69) / 12)
def t_(d): return np.arange(int(d * SR)) / SR
def lp(x, f, o=2): return sosfilt(butter(o, f, 'low', fs=SR, output='sos'), x)
def hp(x, f, o=2): return sosfilt(butter(o, f, 'high', fs=SR, output='sos'), x)
def bp(x, a, b, o=2): return sosfilt(butter(o, [a, b], 'band', fs=SR, output='sos'), x)

# ── instruments ────────────────────────────────────────────────────────────────────
def kick():
    t = t_(.42); f = 48 + 110 * np.exp(-t / .035)
    ph = 2 * np.pi * np.cumsum(f) / SR
    return np.sin(ph) * np.exp(-t / .2) + .25 * np.exp(-t / .004) * rng.standard_normal(len(t)) * .3

def log_drum(m):
    """The signature: pitched, gliding, slightly overdriven bass 'log'."""
    t = t_(.62); f0 = hz(m)
    f = f0 * (1 + .9 * np.exp(-t / .014))
    ph = 2 * np.pi * np.cumsum(f) / SR
    x = np.sin(ph) + .45 * np.sin(2 * ph + .3) + .12 * np.sin(3 * ph)
    x *= np.exp(-t / .26)
    x = np.tanh(2.6 * x)
    click = np.exp(-t / .003) * np.sin(2 * np.pi * 1200 * t) * .5
    return lp(x, 1100) + click

def shaker(v):
    t = t_(.07); n = hp(rng.standard_normal(len(t)), 6500)
    return n * np.exp(-t / .018) * v

def clap():
    t = t_(.3); n = bp(rng.standard_normal(len(t)), 900, 3200)
    env = np.exp(-t / .1) + sum(np.exp(-np.maximum(0, t - d) / .006) * (t >= d) for d in (0, .011, .022)) * .6
    return n * env * .8

def rim(f=1750):
    t = t_(.06)
    return np.sin(2 * np.pi * f * t) * np.exp(-t / .016) + .3 * np.sin(2 * np.pi * f * 2.4 * t) * np.exp(-t / .008)

def rhodes(midis, dur=1.1, v=1.0):
    t = t_(dur + .3); out = np.zeros(len(t))
    for m in midis:
        f = hz(m)
        out += (np.sin(2 * np.pi * f * t) + .28 * np.sin(2 * np.pi * 2 * f * t) * np.exp(-t / .25)
                + .12 * np.sin(2 * np.pi * 4.01 * f * t) * np.exp(-t / .05))
    env = (1 - np.exp(-t / .004)) * np.exp(-t / (dur * .55))
    trem = 1 + .12 * np.sin(2 * np.pi * 4.8 * t)
    return lp(out * env * trem, 4200) * v / len(midis)

def pad(midis, dur):
    t = t_(dur); out = np.zeros(len(t))
    for m in midis:
        for det in (-.07, .07):
            out += np.sin(2 * np.pi * hz(m + det) * t) + .3 * np.sin(2 * np.pi * 2 * hz(m + det) * t)
    env = np.minimum(1, t / .4) * np.minimum(1, (dur - t) / .4).clip(0)
    return lp(out * env, 1800) / (2 * len(midis))

def ping():
    """Pingo's two-note notification ping."""
    out = np.zeros(int(.5 * SR))
    for k, (m, d) in enumerate(((88, 0), (93, .075))):
        t = t_(.4); f = hz(m)
        s = (np.sin(2 * np.pi * f * t) + .25 * np.sin(2 * np.pi * 2.76 * f * t) * np.exp(-t / .04)) * np.exp(-t / .16)
        i = int(d * SR); out[i:i + len(s)] += s * (1 if k else .8)
    return out

def crash():
    t = t_(1.8); return hp(rng.standard_normal(len(t)), 4000) * np.exp(-t / .5) * .6

def riser(d):
    t = t_(d); n = rng.standard_normal(len(t))
    sweep = np.concatenate([bp(seg, 300 + 5000 * (i / 20) ** 2, 600 + 9000 * (i / 20) ** 2) for i, seg in enumerate(np.array_split(n, 20))])
    return sweep * (t / d) ** 2

# ── styles ─────────────────────────────────────────────────────────────────────────
# chord = (root for log drum, voicing for keys)
STYLES = {
    "Ping_Pong": [(41, [57, 60, 64, 67]), (40, [55, 59, 62, 66]), (45, [55, 60, 64, 71]), (38, [53, 57, 60, 64])],     # Fmaj7 Em7 Am9 Dm9
    "Sunset_Stoep": [(43, [59, 62, 66, 69]), (42, [57, 61, 64, 68]), (47, [57, 62, 66, 73]), (40, [55, 59, 62, 66])],  # Gmaj9 F#m7 Bm9 Em9
    "Ke_December": [(44, [55, 60, 63, 67]), (43, [53, 58, 62, 65]), (48, [58, 62, 63, 67]), (41, [56, 60, 63, 67])],   # Abmaj7 Gm7 Cm9 Fm9
}
LOGPAT = [[(0, 0), (3, 0), (6, 7), (8, 0), (10, 12), (11, 10), (14, 7)],
          [(0, 0), (2, 0), (6, 0), (7, 3), (10, 7), (13, 5), (15, 7)]]
SHAKE_V = [.35, .7, .45, .9]
KEY_HITS = [(0, 1.0, 1.1), (6, .75, .5), (11, .8, .6)]

def place(buf, snd, at, gain):
    i = int(at * SR)
    if i >= len(buf) or i + len(snd) <= 0: return
    j = min(len(buf), i + len(snd)); buf[max(0, i):j] += snd[max(0, -i):j - i] * gain

def groove(total, style, start=0.0, full_from=0.0):
    """Mix the beat into a buffer of `total` seconds; groove time 0 lands at `start`."""
    ch = STYLES[style]; out = np.zeros(int((total + 2) * SR))
    K, CL, RM = kick(), clap(), rim()
    n = 0
    while True:
        bar, step = divmod(n, 16)
        at = start + n * S16 + (SWING if step % 2 else 0)
        if at > total + 1: break
        if at >= 0:
            root, voicing = ch[bar % 4]
            full = at >= full_from
            if step % 4 == 0 and full: place(out, K, at, .62)
            if step in (4, 12) and full: place(out, CL, at, .2)
            if step in (3, 7, 14) and full: place(out, RM, at, .07)
            place(out, shaker(SHAKE_V[step % 4]), at, .1)
            if full:
                for s, iv in LOGPAT[bar % 2]:
                    if s == step: place(out, log_drum(root + iv - (12 if root > 44 else 0)), at, .55)
            for s, v, d in KEY_HITS:
                if s == step: place(out, rhodes(voicing, d, v), at, .5)
            if step == 0: place(out, pad(voicing, 16 * S16), at, .12)
        n += 1
    return out

def master(x, total):
    x = hp(x, 28)[: int(total * SR)]
    fo = int(.7 * SR); x[-fo:] *= np.linspace(1, 0, fo) ** 1.5
    x[: int(.02 * SR)] *= np.linspace(0, 1, int(.02 * SR))
    x = np.tanh(1.1 * x / (np.max(np.abs(x)) + 1e-9))
    return x / np.max(np.abs(x)) * .84

def write_wav(path, x):
    st = np.stack([x, x], 1)  # mono beat -> both channels
    with wave.open(path, 'wb') as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((st * 32767).astype('<i2').tobytes())

FESTIVE = ("24_December", "25_December", "30_December", "31_December")

def style_for(i, name):
    if name.startswith(FESTIVE): return "Ke_December"
    return ("Ping_Pong", "Sunset_Stoep")[i % 2]

def main():
    ev = json.load(open(os.path.join(HERE, "events.json")))
    vin, vout = os.path.join(ROOT, "Videos"), os.path.join(ROOT, "Videos_WhatsApp")
    os.makedirs(vout, exist_ok=True); tmp = os.path.join(HERE, "_tmp.wav")
    P, CR = ping(), crash()
    for i, (name, info) in enumerate(sorted(ev.items())):
        total = info["total"]; style = style_for(i, name)
        if "Countdown" in name:
            drop = 5.2
            mix = groove(total, style, start=drop - 16 * S16 * 3, full_from=drop)
            for s in (2, 3, 4): place(mix, rim(1300), s, .5)
            place(mix, rim(2000), 5.0, .6)
            place(mix, riser(drop - 2.6), 2.6, .25); place(mix, CR, drop, .5)
        else:
            mix = groove(total, style)
        for e in info["events"]: place(mix, P, e + .04, .3)
        x = master(mix, total); write_wav(tmp, x)
        out = os.path.join(vout, name)
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", os.path.join(vin, name), "-i", tmp,
                        "-map", "0:v", "-map", "1:a", "-c:v", "copy", "-c:a", "aac", "-b:a", "160k", "-shortest",
                        "-movflags", "+faststart", out], check=True)
        print(f"{name:55s} {style:13s} {os.path.getsize(out)/1e6:.2f} MB")
    md = os.path.join(ROOT, "Music"); os.makedirs(md, exist_ok=True)
    for style in STYLES:
        x = master(groove(30, style), 30); write_wav(tmp, x)
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", tmp, "-c:a", "libmp3lame", "-b:a", "192k",
                        os.path.join(md, f"Pingo_Beat_{style}_113bpm.mp3")], check=True)
    os.remove(tmp); print("loops done")

if __name__ == "__main__":
    main()
