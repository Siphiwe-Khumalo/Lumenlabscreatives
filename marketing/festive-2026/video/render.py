"""Renders the 30-second Pingo festive video with Pillow + FFmpeg, in 16:9 or 9:16.

The story is South Africans' festive season; Pingo is the voice bringing the message (a small
watermark throughout, the logo and fireworks at the end). Photos: South African Unsplash
photos in ./photos (credits in ../POSTS.md). Fireworks, bokeh lights and type are drawn here.

    python3 music.py music.wav
    python3 render.py music.wav pingo-festive-16x9.mp4 landscape
    python3 render.py music.wav pingo-festive-9x16.mp4 portrait
    python3 render.py music.wav stills/ landscape 2,6,12      # preview stills
"""
import math
import os
import random
import subprocess
import sys

from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

from timeline import BURSTS, COUNTDOWN, DUR, FPS

HERE = os.path.dirname(os.path.abspath(__file__))
PHOTOS = os.path.join(HERE, 'photos')
ICON = os.path.join(HERE, '..', '..', 'launch', 'icon.png')
FONT_DIR = '/usr/share/fonts/opentype/inter/'
EMOJI_FONT = '/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf'

GOLD = (242, 196, 109)
WARM = (255, 244, 224)
ACCENT = (47, 102, 144)
PALETTES = {
    'gold': [(255, 214, 120), (255, 236, 180), (255, 180, 70)],
    'white': [(255, 255, 255), (230, 240, 255), (255, 246, 220)],
    'blue': [(120, 180, 240), (156, 196, 228), (220, 236, 255)],
    'flag': [(0, 160, 90), (255, 184, 28), (224, 60, 49), (60, 120, 220)],  # SA flag green, gold, red, blue
    'rose': [(255, 150, 190), (255, 200, 220), (255, 120, 160)],
}

W = H = 0  # set in main()
S = 1.0    # type scale (1.0 = 1080 px short side)


def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease_out(x):
    return 1 - (1 - clamp(x)) ** 3


def ease_io(x):
    x = clamp(x)
    return 3 * x * x - 2 * x ** 3


def spring(x):
    x = clamp(x)
    return 1 - math.exp(-6 * x) * math.cos(9 * x)


_fonts, _cache = {}, {}


def font(weight, size):
    k = (weight, size)
    if k not in _fonts:
        _fonts[k] = ImageFont.truetype(FONT_DIR + f'InterDisplay-{weight}.otf', size)
    return _fonts[k]


def cached(key, fn):
    if key not in _cache:
        _cache[key] = fn()
    return _cache[key]


# ---------- photos ----------
def load_photo(name, framed=False):
    im = Image.open(os.path.join(PHOTOS, name)).convert('RGB')
    s = max(W * 1.16 / im.width, H * 1.16 / im.height)
    cover = im.resize((max(W, int(im.width * s)), max(H, int(im.height * s))), Image.LANCZOS)
    if not framed:
        return cover
    # Portrait photo on a landscape frame: blurred, warm-tinted fill + the sharp photo as a card.
    bg = cover.resize((cover.width // 8, cover.height // 8)).filter(ImageFilter.GaussianBlur(6)).resize(cover.size, Image.BILINEAR)
    bg = Image.blend(bg, Image.new('RGB', bg.size, (60, 40, 30)), 0.25)
    ch = int(H * 0.86)
    cw = int(im.width * ch / im.height)
    card = im.resize((cw, ch), Image.LANCZOS)
    m = Image.new('L', card.size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, cw - 1, ch - 1], int(28 * S), fill=255)
    x, y = (bg.width - cw) // 2, (bg.height - ch) // 2
    sh = Image.new('L', bg.size, 0)
    ImageDraw.Draw(sh).rounded_rectangle([x, y + 20, x + cw, y + ch + 20], int(28 * S), fill=150)
    bg.paste((10, 10, 20), (0, 0), sh.filter(ImageFilter.GaussianBlur(30)))
    bg.paste(card, (x, y), m)
    return bg


def kenburns(im, p, zoom, focus):
    z = zoom[0] + (zoom[1] - zoom[0]) * ease_io(p)
    cw = im.width / 1.16 / z
    ch = cw * H / W
    if ch > im.height / 1.0:
        ch = im.height
        cw = ch * W / H
    if cw > im.width:
        cw = im.width
        ch = cw * H / W
    fx, fy = focus
    x = clamp(fx * im.width - cw / 2, 0, im.width - cw)
    y = clamp(fy * im.height - ch / 2, 0, im.height - ch)
    return im.resize((W, H), Image.BILINEAR, box=(x, y, x + cw, y + ch))


# (start, end, file, zoom(start,end), focus landscape (x,y), focus portrait (x,y), framed-in-landscape)
SHOTS = [
    (0.0, 2.3, 'umhlanga.jpg', (1.10, 1.0), (0.5, 0.25), (0.6, 0.3), False),
    (2.0, 4.3, 'campsbay.jpg', (1.0, 1.08), (0.5, 0.45), (0.45, 0.45), False),
    (4.0, 5.5, 'minibuses.jpg', (1.0, 1.07), (0.55, 0.6), (0.62, 0.6), False),
    (5.3, 6.8, 'sg_tie.jpg', (1.06, 1.0), (0.45, 0.4), (0.42, 0.4), False),
    (6.6, 8.1, 'soweto_pose.jpg', (1.0, 1.07), (0.5, 0.35), (0.62, 0.4), False),
    (7.9, 9.3, 'durban_run.jpg', (1.05, 1.0), (0.45, 0.4), (0.42, 0.4), False),
    (9.1, 10.4, 'dad_child_beach.jpg', (1.0, 1.06), (0.45, 0.5), (0.4, 0.5), False),
    (10.2, 11.9, 'tropical_tree.jpg', (1.0, 1.05), (0.5, 0.5), (0.5, 0.5), True),
    (11.7, 13.6, 'sweetlife_table.jpg', (1.0, 1.07), (0.5, 0.45), (0.55, 0.45), False),
    (13.4, 15.1, 'braai_fire.jpg', (1.08, 1.0), (0.4, 0.5), (0.35, 0.5), False),
    (14.9, 17.2, 'sg_car.jpg', (1.0, 1.06), (0.55, 0.4), (0.55, 0.4), False),
    (17.0, 19.4, 'jhb_night.jpg', (1.0, 1.05), (0.5, 0.55), (0.45, 0.55), False),
    (19.2, 20.9, 'sg_night.jpg', (1.05, 1.0), (0.45, 0.45), (0.48, 0.45), False),
    (20.7, 22.2, 'sparkler.jpg', (1.0, 1.06), (0.55, 0.5), (0.6, 0.5), False),
    (22.0, 24.4, 'durban_pier.jpg', (1.0, 1.06), (0.45, 0.45), (0.3, 0.45), False),
]


def photo_at(t):
    frame = None
    for (a, b, name, zoom, fl, fp, framed) in SHOTS:
        if t < a - 1e-3 or t > b + 1e-3:
            continue
        im = cached(('ph', name), lambda n=name, f=framed: load_photo(n, f and W > H))
        layer = kenburns(im, (t - a) / (b - a), zoom, fl if W > H else fp)
        if frame is None:
            frame = layer
        else:
            frame = Image.blend(frame, layer, ease_io((t - a) / 0.35))
    return frame


def grade_warm(frame, amount):
    """Warm summer grade: lift reds/golds a touch."""
    if amount <= 0:
        return frame
    tint = cached('warmtint', lambda: Image.new('RGB', (W, H), (255, 214, 160)))
    return Image.blend(frame, ImageChops.soft_light(frame, tint), amount)


def scrim(frame, strength=0.6, top=0.38):
    def mk():
        col = Image.new('L', (1, H))
        for y in range(H):
            v = clamp((y / H - top) / (1 - top))
            col.putpixel((0, y), int(255 * strength * v ** 1.25))
        g = Image.new('RGBA', (W, H), (20, 14, 10, 0))
        g.putalpha(col.resize((W, H)))
        return g
    out = frame.convert('RGBA')
    out.alpha_composite(cached(('scrim', strength, top), mk))
    return out


# ---------- type ----------
def wrap(txt, f, maxw):
    if '\n' in txt:
        return [l for part in txt.split('\n') for l in wrap(part, f, maxw)]
    words, lines, cur = txt.split(), [], ''
    for w in words:
        nxt = (cur + ' ' + w).strip()
        if f.getlength(nxt) <= maxw or not cur:
            cur = nxt
        else:
            lines.append(cur)
            cur = w
    lines.append(cur)
    return lines


def text_block(txt, weight, size, fill, maxw, shadow=True, align='c', emoji=None, line_h=1.12):
    f = font(weight, size)
    lines = wrap(txt, f, maxw)
    lh = int(size * line_h)
    width = int(max(f.getlength(l) for l in lines)) + 8
    e_img = None
    if emoji:
        ef = ImageFont.truetype(EMOJI_FONT, 109)
        eb = Image.new('RGBA', (360, 140), (0, 0, 0, 0))
        ImageDraw.Draw(eb).text((0, 0), emoji, font=ef, embedded_color=True)
        eb = eb.crop(eb.getbbox())
        es = size * 1.05 / eb.height
        e_img = eb.resize((int(eb.width * es), int(eb.height * es)), Image.LANCZOS)
        width = max(width, int(f.getlength(lines[-1])) + int(size * 0.3) + e_img.width + 8)
    pad = int(40 * S)
    im = Image.new('RGBA', (width + 2 * pad, lh * len(lines) + int(size * 0.3) + 2 * pad), (0, 0, 0, 0))
    def draw(d, dy, col):
        for i, l in enumerate(lines):
            lw = f.getlength(l) + (int(size * 0.3) + e_img.width if (e_img and i == len(lines) - 1) else 0)
            x = pad + ((width - lw) / 2 if align == 'c' else 0)
            d.text((x, pad + i * lh + dy), l, font=f, fill=col)
    if shadow:
        sh = Image.new('RGBA', im.size, (0, 0, 0, 0))
        draw(ImageDraw.Draw(sh), int(3 * S), (0, 0, 0, 170))
        im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(int(12 * S))))
    draw(ImageDraw.Draw(im), 0, fill)
    if e_img:
        l = lines[-1]
        lw = f.getlength(l) + int(size * 0.3) + e_img.width
        x = pad + ((width - lw) / 2 if align == 'c' else 0) + f.getlength(l) + int(size * 0.3)
        y = pad + (len(lines) - 1) * lh + int((size * 1.05 - e_img.height) / 2) + int(size * 0.1)
        im.alpha_composite(e_img, (int(x), int(y)))
    return im


def put(frame, img, cx, cy, alpha=1.0, scale=1.0):
    if alpha <= 0.004:
        return
    if scale != 1.0:
        img = img.resize((max(1, int(img.width * scale)), max(1, int(img.height * scale))), Image.BILINEAR)
    if alpha < 1.0:
        img = img.copy()
        img.putalpha(img.getchannel('A').point(lambda v: int(v * alpha)))
    layer = Image.new('RGBA', frame.size, (0, 0, 0, 0))
    layer.paste(img, (int(cx - img.width / 2), int(cy - img.height / 2)), img)
    frame.alpha_composite(layer)


def line_in(frame, key, txt, t, t_in, t_out, cy, weight='Black', size=96, fill=(255, 255, 255), shadow=True, emoji=None, maxw=None, rise=34):
    img = cached(('t', key), lambda: text_block(txt, weight, int(size * S), fill, maxw or W * 0.84, shadow, emoji=emoji))
    a = clamp((t - t_in) / 0.45) * clamp((t_out - t) / 0.35)
    put(frame, img, W / 2, cy + (1 - ease_out((t - t_in) / 0.7)) * rise * S, a)


def caption(frame, key, t, cy, t_out, a_spec, b_spec):
    """Two stacked lines (each may wrap): measured, then centred as a group on cy."""
    imgs = []
    for i, (txt, weight, size, fill, t_in) in enumerate((a_spec, b_spec)):
        img = cached(('cap', key, i), lambda txt=txt, weight=weight, size=size, fill=fill:
                     text_block(txt, weight, int(size * S), fill, W * (0.86 if W > H else 0.84), True))
        imgs.append((img, t_in))
    pad = int(40 * S)
    gap = int(6 * S)
    hs = [img.height - 2 * pad for img, _ in imgs]
    y = cy - (sum(hs) + gap) / 2
    for (img, t_in), h in zip(imgs, hs):
        a = clamp((t - t_in) / 0.45) * clamp((t_out - t) / 0.35)
        put(frame, img, W / 2, y + h / 2 + (1 - ease_out((t - t_in) / 0.7)) * 34 * S, a)
        y += h + gap


def watermark(frame, alpha):
    """Small Pingo chip: the brand carrying the message, never the subject."""
    def mk():
        f = font('Bold', int(30 * S))
        ic = Image.open(ICON).convert('RGBA').resize((int(46 * S), int(46 * S)), Image.LANCZOS)
        tw = int(f.getlength('Pingo'))
        w, h = int(46 * S + 16 * S + tw + 26 * S + 8 * S), int(62 * S)
        im = Image.new('RGBA', (w + 40, h + 40), (0, 0, 0, 0))
        sh = Image.new('RGBA', im.size, (0, 0, 0, 0))
        ImageDraw.Draw(sh).rounded_rectangle([20, 24, 20 + w, 24 + h], h // 2, fill=(0, 0, 0, 70))
        im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(10)))
        ImageDraw.Draw(im).rounded_rectangle([20, 20, 20 + w, 20 + h], h // 2, fill=(255, 255, 255, 225))
        m = Image.new('L', ic.size, 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, ic.width - 1, ic.height - 1], int(14 * S), fill=255)
        im.paste(ic, (20 + int(8 * S), 20 + int(8 * S)), m)
        ImageDraw.Draw(im).text((20 + int(8 * S + 46 * S + 14 * S), 20 + int(12 * S)), 'Pingo', font=f, fill=(27, 28, 30))
        return im
    chip = cached('wm', mk)
    m = int(36 * S)
    put(frame, chip, m + chip.width / 2 - 20, m + int(10 * S) + chip.height / 2 - 20, alpha)


# ---------- light: bokeh + fireworks ----------
def bokeh(frame, t, strength, warm=True, seed=3, count=34):
    if strength <= 0.01:
        return frame
    def sprite(r):
        im = Image.new('L', (r * 2 + 8, r * 2 + 8), 0)
        ImageDraw.Draw(im).ellipse([4, 4, 4 + 2 * r, 4 + 2 * r], fill=255)
        return im.filter(ImageFilter.GaussianBlur(max(2, r // 4)))
    rnd = random.Random(seed)
    layer = Image.new('RGB', (W, H), (0, 0, 0))
    for i in range(count):
        r = int(rnd.uniform(10, 42) * S)
        x = (rnd.random() * W + t * rnd.uniform(-12, 12) * S) % W
        y = (rnd.random() * H - t * rnd.uniform(6, 22) * S) % H
        tw = 0.55 + 0.45 * math.sin(t * rnd.uniform(1.0, 2.6) + i)
        col = rnd.choice([(255, 210, 140), (255, 236, 190), (255, 190, 120)] if warm else [(255, 220, 160), (190, 215, 255)])
        a = cached(('bk', r), lambda r=r: sprite(r))
        c = tuple(int(v * 0.42 * tw * strength) for v in col)
        layer.paste(c, (int(x - r - 4), int(y - r - 4)), a)
    return ImageChops.add(frame.convert('RGB'), layer)


class Burst:
    def __init__(self, t0, x, y, pal, size, seed):
        self.t0, self.cx, self.cy, self.size = t0, x * W, y * H, size
        rnd = random.Random(seed)
        cols = PALETTES[pal]
        n = int(150 * size) + 50
        self.parts = []
        for i in range(n):
            ang = rnd.random() * 2 * math.pi
            sp = (rnd.uniform(0.2, 1.0) ** 0.35) * 600 * size * S
            self.parts.append((math.cos(ang) * sp, math.sin(ang) * sp, cols[i % len(cols)], rnd.uniform(0.85, 1.15), rnd.random()))
        self.x0 = self.cx + rnd.uniform(-60, 60) * S

    def pos(self, vx, vy, dt):
        k = 2.2
        f = (1 - math.exp(-k * dt)) / k
        return self.cx + vx * f, self.cy + vy * f + 0.5 * 140 * S * dt * dt

    def draw(self, d, t, scale):
        # rocket
        if self.t0 - 0.7 <= t < self.t0:
            p = (t - (self.t0 - 0.7)) / 0.7
            e = ease_out(p)
            x = self.x0 + (self.cx - self.x0) * e
            y = H + 20 + (self.cy - H - 20) * e
            for k in range(6):
                yy = y + k * 14 * S
                v = int(255 * (1 - k / 6))
                r = (3.2 - k * 0.4) * S * scale
                d.ellipse([(x * scale - r), (yy * scale - r), (x * scale + r), (yy * scale + r)], fill=(v, int(v * 0.85), int(v * 0.6)))
        dt = t - self.t0
        life = 2.1
        if dt < 0 or dt > life:
            return
        if dt < 0.09:  # brief soft flash (bloom spreads it)
            r = 12 * S * self.size * scale * (1 - dt / 0.09) + 2
            d.ellipse([self.cx * scale - r, self.cy * scale - r, self.cx * scale + r, self.cy * scale + r], fill=(255, 236, 200))
        fade = (1 - dt / life) ** 1.3
        w = max(1, int(3.0 * S * scale))
        hr = 2.4 * S * scale
        for (vx, vy, col, lf, ph) in self.parts:
            pdt = dt * lf
            pts = [self.pos(vx, vy, max(0.0, pdt - lag)) for lag in (0.0, 0.06, 0.13, 0.22)]
            tw = 1.0 if dt < 1.0 else (0.35 + 0.65 * (math.sin(dt * 38 + ph * 20) > 0))
            for k, br in enumerate((1.0, 0.55, 0.28)):
                c = tuple(min(255, int(v * fade * tw * br * 1.15)) for v in col)
                d.line([(pts[k + 1][0] * scale, pts[k + 1][1] * scale), (pts[k][0] * scale, pts[k][1] * scale)], fill=c, width=w)
            x1, y1 = pts[0]
            hc = tuple(min(255, int((v * 0.5 + 128) * fade * tw)) for v in col)
            d.ellipse([x1 * scale - hr, y1 * scale - hr, x1 * scale + hr, y1 * scale + hr], fill=hc)


_bursts = None


def fireworks(frame, t, dim_center=False):
    global _bursts
    if _bursts is None:
        _bursts = [Burst(*b, seed=i + 7) for i, b in enumerate(BURSTS)]
    active = [b for b in _bursts if b.t0 - 0.7 <= t <= b.t0 + 2.1]
    if not active:
        return frame
    sc = 0.5
    layer = Image.new('RGB', (int(W * sc), int(H * sc)), (0, 0, 0))
    d = ImageDraw.Draw(layer)
    for b in active:
        b.draw(d, t, sc)
    glow = layer.filter(ImageFilter.GaussianBlur(5 * S))
    bloom = layer.filter(ImageFilter.GaussianBlur(18 * S))
    layer = ImageChops.add(ImageChops.add(layer, ImageChops.add(glow, glow)), ImageChops.add(bloom, bloom))
    layer = layer.resize((W, H), Image.BILINEAR)
    if dim_center:
        layer = ImageChops.multiply(layer, cached('dimmask', _dim_mask))
    return ImageChops.screen(frame.convert('RGB'), layer)


def _dim_mask():
    m = Image.new('L', (W, H), 255)
    d = ImageDraw.Draw(m)
    if W > H:
        d.rounded_rectangle([W * 0.18, H * 0.42, W * 0.82, H * 0.95], 80, fill=70)
    else:
        d.rounded_rectangle([W * 0.05, H * 0.40, W * 0.95, H * 0.85], 80, fill=70)
    return Image.merge('RGB', [m.filter(ImageFilter.GaussianBlur(80))] * 3)


# ---------- finale ----------
def finale_bg():
    def mk():
        top, mid, bot = (22, 30, 62), (58, 44, 86), (150, 92, 52)
        col = Image.new('RGB', (1, H))
        for y in range(H):
            v = y / H
            a, b, k = (top, mid, v / 0.55) if v < 0.55 else (mid, bot, (v - 0.55) / 0.45)
            col.putpixel((0, y), tuple(int(a[i] + (b[i] - a[i]) * k) for i in range(3)))
        bg = col.resize((W, H))
        glow = Image.new('L', (W, H), 0)
        ImageDraw.Draw(glow).ellipse([W * 0.15, H * 0.72, W * 0.85, H * 1.25], fill=150)
        glow = glow.filter(ImageFilter.GaussianBlur(160 * S))
        bg.paste((255, 186, 100), (0, 0), glow)
        return bg
    return cached('finbg', mk).copy()


def logo_img():
    def mk():
        size = int(230 * S)
        ic = Image.open(ICON).convert('RGBA').resize((size, size), Image.LANCZOS)
        out = Image.new('RGBA', (size + 200, size + 200), (0, 0, 0, 0))
        halo = Image.new('RGBA', out.size, (0, 0, 0, 0))
        ImageDraw.Draw(halo).rounded_rectangle([100 - 10, 100 - 10, 100 + size + 10, 100 + size + 10], int(78 * S), fill=(255, 220, 150, 150))
        out.alpha_composite(halo.filter(ImageFilter.GaussianBlur(34)))
        m = Image.new('L', ic.size, 0)
        ImageDraw.Draw(m).rounded_rectangle([0, 0, size - 1, size - 1], int(66 * S), fill=255)
        out.paste(ic, (100, 100), m)
        return out
    return cached('logo', mk)


def scene_finale(t):
    lt = t - 24.0
    frame = finale_bg()
    frame = bokeh(frame, t, 1.0, seed=9, count=46)
    frame = fireworks(frame, t, dim_center=True).convert('RGBA')
    land = W > H
    ly = H * (0.24 if land else 0.26)
    put(frame, logo_img(), W / 2, ly, clamp(lt / 0.25), 0.25 + 0.75 * spring(lt / 1.0))
    line_in(frame, 'merry', 'Wishing you a happy festive season ahead,\nSouth Africa!' if land else 'Wishing you a happy\nfestive season ahead,\nSouth Africa!',
            t, 24.75, 99, H * (0.48 if land else 0.47), 'Black', 76 if land else 96, (255, 255, 255), True, maxw=W * 0.94)
    sub_y = H * (0.70 if land else 0.64)
    line_in(frame, 'thanks', 'Thank you for being part of our first season. Merry Christmas and a happy New Year when they come!',
            t, 26.0, 28.05, sub_y, 'SemiBold', 48 if land else 50, WARM, True, emoji='🎄✨', maxw=W * (0.62 if land else 0.80))
    line_in(frame, 'pingo', 'PINGO', t, 28.15, 99, sub_y - 26 * S, 'Black', 96 if land else 112, GOLD, True, emoji='🇿🇦', rise=20)
    line_in(frame, 'closer', 'Bringing people closer.', t, 28.45, 99, sub_y + 92 * S, 'SemiBold', 50 if land else 56, WARM, True, rise=20)
    return frame


# ---------- frame ----------
def render_frame(t):
    land = W > H
    big = 100 if land else 104
    ty = H * (0.78 if land else 0.70)
    if t < 24.0:
        frame = photo_at(t)
        frame = grade_warm(frame, 0.22 if t < 17 else 0.08)
        if t < 4.4:
            frame = bokeh(frame, t, 1.0 - clamp((t - 3.6) / 0.8))
        if 10.2 <= t < 17.2:
            frame = bokeh(frame, t, 0.55, seed=5, count=22)
        if 17.0 <= t < 24.0:
            frame = fireworks(frame, t)
        frame = scrim(frame, 0.62 if t < 17 else 0.5)

        # 0–4: opening, Pingo's logo appears elegantly.
        put(frame, logo_img(), W / 2, H * (0.30 if land else 0.32), clamp((t - 0.4) / 0.5) * clamp((3.7 - t) / 0.5), 0.55 * (0.85 + 0.15 * ease_out((t - 0.4) / 0.8)))
        cap = ty
        caption(frame, 'open', t, cap, 3.95, ('South Africa,', 'Black', big, (255, 255, 255), 0.9),
                ('it’s almost that time of the year!', 'Bold', 64 if land else 62, WARM, 1.25))
        # 4–10: our people.
        caption(frame, 'people', t, cap, 9.85, ('Different stories. Different journeys.', 'Bold', 64 if land else 60, WARM, 4.4),
                ('One beautiful community.', 'Black', big, (255, 255, 255), 6.3))
        # 10–17: Christmas.
        caption(frame, 'xmas', t, cap, 16.8, ('May your festive season be filled with', 'Bold', 60 if land else 58, WARM, 10.6),
                ('love, laughter and unforgettable moments.', 'Black', 84 if land else 80, (255, 255, 255), 11.2))
        # 17–22: New Year.
        caption(frame, 'ny', t, cap, 21.85, ('Here’s to new beginnings,', 'Black', big, (255, 255, 255), 17.5),
                ('bigger dreams and brighter possibilities!', 'Bold', 64 if land else 60, WARM, 18.3))
        # Countdown.
        for i, (ct, num) in enumerate(COUNTDOWN):
            end = COUNTDOWN[i + 1][0] if i + 1 < len(COUNTDOWN) else 24.0
            if ct <= t < end:
                p = (t - ct) / (end - ct)
                img = cached(('cd', num), lambda n=num: text_block(n, 'Black', int(300 * S), GOLD, W))
                put(frame, img, W / 2, H * 0.5, clamp(p / 0.15) * clamp((1 - p) / 0.25), 1.25 - 0.25 * ease_out(p * 2))
        watermark(frame, clamp((t - 4.0) / 0.5) * clamp((23.8 - t) / 0.4))
        if t > 23.8:  # flash into the finale
            frame = Image.blend(frame.convert('RGB'), scene_finale(24.0).convert('RGB'), ease_io((t - 23.8) / 0.2)).convert('RGBA')
        return frame.convert('RGB')
    return scene_finale(t).convert('RGB')


def main():
    global W, H, S
    music, out = sys.argv[1], sys.argv[2]
    orient = sys.argv[3] if len(sys.argv) > 3 else 'landscape'
    W, H = (1920, 1080) if orient == 'landscape' else (1080, 1920)
    S = min(W, H) / 1080 * (1.0 if orient == 'landscape' else 1.0)
    if len(sys.argv) > 4:
        os.makedirs(out, exist_ok=True)
        for s in sys.argv[4].split(','):
            render_frame(float(s)).save(os.path.join(out, f'{orient}-{float(s):05.2f}.jpg'), quality=88)
        return
    ff = subprocess.Popen([
        'ffmpeg', '-y', '-hide_banner', '-loglevel', 'error',
        '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{W}x{H}', '-r', str(FPS), '-i', '-', '-i', music,
        '-map', '0:v', '-map', '1:a', '-c:v', 'libx264', '-preset', 'slow', '-crf', '19', '-profile:v', 'high', '-pix_fmt', 'yuv420p',
        '-af', 'loudnorm=I=-14:TP=-1.5:LRA=11', '-c:a', 'aac', '-b:a', '192k', '-ar', '44100',
        '-t', f'{DUR:.3f}', '-movflags', '+faststart', out,
    ], stdin=subprocess.PIPE)
    for i in range(int(DUR * FPS)):
        ff.stdin.write(render_frame(i / FPS).tobytes())
        if i % 150 == 0:
            print(f'{i / FPS:5.1f}s', flush=True)
    ff.stdin.close()
    sys.exit(ff.wait())


if __name__ == '__main__':
    main()
