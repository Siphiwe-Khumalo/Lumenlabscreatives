"""Synthesises Pingo's original ringtones (no samples, no third-party audio: no licensing).
Run: python3 tools/ringtones/make_ringtones.py  → apps/mobile/assets/sounds/*.mp3
Each file is a seamless loop."""
import os, subprocess, wave
import numpy as np

SR = 44100
OUT = os.path.join(os.path.dirname(__file__), '..', '..', 'apps', 'mobile', 'assets', 'sounds')
rng = np.random.default_rng(7)

def t(sec): return np.arange(int(SR * sec)) / SR
def env(n, a=0.005, r=0.1):
    e = np.ones(n); A = max(1, int(a*SR)); R = max(1, int(r*SR))
    e[:A] = np.linspace(0, 1, A); e[-R:] *= np.linspace(1, 0, R); return e
def place(buf, snd, at):
    i = int(at*SR); j = min(len(buf), i+len(snd)); buf[i:j] += snd[:j-i]
def note(f): return 440.0 * 2 ** ((f - 69) / 12)

def kick(d=0.35):
    x = t(d); f = 50 + 110*np.exp(-x*28)
    return np.sin(2*np.pi*np.cumsum(f)/SR) * np.exp(-x*9)
def snare(d=0.22):
    x = t(d); n = rng.standard_normal(len(x))
    return (0.7*n*np.exp(-x*22) + 0.4*np.sin(2*np.pi*190*x)*np.exp(-x*30))
def hat(d=0.05):
    x = t(d); n = rng.standard_normal(len(x)); n = np.diff(n, prepend=0)
    return n*np.exp(-x*90)*0.5
def reverb(x, delays=(0.029, 0.037, 0.051, 0.067), fb=0.45):
    y = x.copy()
    for d in delays:
        k = int(d*SR); z = np.zeros_like(x)
        for i in range(1, 6): 
            if k*i < len(x): z[k*i:] += x[:-k*i] * (fb**i)
        y += z*0.35
    return y

def classic():
    # Old bell telephone: hammer striking two bells (~20 Hz), 2 s ring, 2 s pause, twice.
    L = 6.0; buf = np.zeros(int(SR*L)); x = t(1.8)
    strike = (np.sin(2*np.pi*20*x) > 0).astype(float)
    bell = sum(a*np.sin(2*np.pi*f*x) for f, a in [(1250, 1), (1720, .6), (2650, .3), (3300, .15)])
    ring = bell * (0.55 + 0.45*strike) * env(len(x), .01, .25)
    place(buf, ring, 0.0)
    place(buf, ring, 2.9)
    return buf * 0.5

def ringback():
    # Classic ringback heard by the caller: 440+480 Hz, 2 s on, 4 s off.
    L = 6.0; buf = np.zeros(int(SR*L)); x = t(2.0)
    place(buf, (np.sin(2*np.pi*440*x)+np.sin(2*np.pi*480*x)) * env(len(x), .02, .05) * 0.35, 0)
    return buf

def rock():
    bpm = 132; beat = 60/bpm; L = beat*16; buf = np.zeros(int(SR*L))
    riff = [40, 40, 43, 45, 40, 40, 47, 45]  # E E G A E E B A (power chords)
    for i, n in enumerate(riff):
        d = beat*2*0.95; x = t(d); s = np.zeros(len(x))
        for m in (n, n+7, n+12):
            ph = (note(m)*x) % 1.0; s += (2*ph-1)  # sawtooth
        s = np.tanh(s*3.0) * env(len(x), .004, .06)  # distortion
        s *= np.where((x % beat) < beat*0.9, 1, 0.3)  # palm-mute chug
        place(buf, s*0.28, i*beat*2)
    for b in range(16):
        place(buf, kick()*0.9, b*beat) if b % 2 == 0 else place(buf, snare()*0.6, b*beat)
        place(buf, hat()*0.5, b*beat + beat/2)
    return buf

def hiphop():
    bpm = 88; beat = 60/bpm; L = beat*8; buf = np.zeros(int(SR*L))
    for b, k in enumerate([1,0,0,1, 1,0,0,0]):
        if k: place(buf, kick()*1.0, b*beat)
    for b in (1, 3, 5, 7): place(buf, snare()*0.55, b*beat)
    for s in range(16):
        place(buf, hat()*(0.35 if s % 2 else 0.5), s*beat/2 + (0.02 if s % 2 else 0))
    for at, n, d in [(0, 33, 1.5), (2, 36, 1.0), (4, 31, 1.5), (6, 28, 1.6)]:  # 808 bass
        x = t(d*beat); place(buf, np.tanh(np.sin(2*np.pi*note(n)*x)*1.6)*env(len(x), .005, .2)*0.55, at*beat)
    keys = [69, 72, 76, 74, 72, 69, 67, 64]
    for i, n in enumerate(keys):  # soft e-piano melody
        x = t(beat*0.9); s = np.sin(2*np.pi*note(n)*x)*np.exp(-x*3) + 0.3*np.sin(2*np.pi*note(n)*2*x)*np.exp(-x*6)
        place(buf, s*0.22, i*beat)
    return buf

def ambient():
    L = 8.0; buf = np.zeros(int(SR*L))
    for at, chord in [(0, [57, 64, 67, 71, 74]), (4, [53, 60, 64, 69, 72])]:  # Am9 → Fmaj9
        x = t(4.0); pad = sum(np.sin(2*np.pi*note(n)*x + 0.3*np.sin(2*np.pi*0.25*x)) for n in chord) / len(chord)
        e = np.minimum(1, x/1.2) * np.minimum(1, (4.0-x)/1.2)
        place(buf, pad*e*0.35, at)
    for i, n in enumerate([76, 79, 83, 88, 86, 83, 79, 81]):  # chimes
        x = t(1.5); place(buf, np.sin(2*np.pi*note(n)*x)*np.exp(-x*4)*0.18, i*1.0)
    return reverb(buf)

def save(name, x, loop_fade=0.03):
    n = int(loop_fade*SR); x = x.copy(); x[:n] *= np.linspace(0, 1, n); x[-n:] *= np.linspace(1, 0, n)
    x = x / (np.max(np.abs(x)) + 1e-9) * 0.85
    pcm = (x*32767).astype(np.int16)
    wav = os.path.join(OUT, name + '.wav')
    with wave.open(wav, 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR); w.writeframes(pcm.tobytes())
    mp3 = os.path.join(OUT, name + '.mp3')
    subprocess.run(['ffmpeg', '-v', 'error', '-y', '-i', wav, '-c:a', 'libmp3lame', '-b:a', '96k', mp3], check=True)
    os.remove(wav)
    print(name, os.path.getsize(mp3)//1024, 'KB')

os.makedirs(OUT, exist_ok=True)
for name, fn in [('ring_classic', classic), ('ring_rock', rock), ('ring_hiphop', hiphop), ('ring_ambient', ambient), ('ringback', ringback)]:
    save(name, fn())
