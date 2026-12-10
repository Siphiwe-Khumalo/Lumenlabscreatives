"""Renders the 30-second Pingo intro video (1920×1080, 30 fps) with Pillow + FFmpeg.

Inputs: Unsplash photos in ../photos (see ../CREDITS.md), real app screenshots in ./screens
(captured by tools/e2e/launch_shots.cjs), the app icon, and the music from music.py.

    python3 music.py music.wav && python3 render.py music.wav pingo-intro-30s.mp4
"""
import math
import os
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFilter, ImageFont

HERE = os.path.dirname(os.path.abspath(__file__))
PHOTOS = os.path.join(HERE, '..', 'photos')
SCREENS = os.path.join(HERE, 'screens')
ICON = os.path.join(HERE, '..', '..', 'launch', 'icon.png')
W, H, FPS, DUR = 1920, 1080, 30, 30.0
NF = int(FPS * DUR)

# Brand tokens (apps/mobile/lib/design_system/tokens.dart)
ACCENT = (47, 102, 144)
CANVAS = (243, 245, 250)
INK = (27, 28, 30)
INK2 = (94, 97, 102)
MINT = (127, 214, 154)

FONT_DIR = '/usr/share/fonts/opentype/inter/'
_fonts = {}


def font(weight, size):
    key = (weight, size)
    if key not in _fonts:
        _fonts[key] = ImageFont.truetype(FONT_DIR + f'InterDisplay-{weight}.otf', size)
    return _fonts[key]


# ---------- easing ----------
def clamp(x, a=0.0, b=1.0):
    return max(a, min(b, x))


def ease_out(x):
    x = clamp(x)
    return 1 - (1 - x) ** 3


def ease_in_out(x):
    x = clamp(x)
    return 3 * x * x - 2 * x * x * x


def spring(x):
    """Overshooting ease (0→1) for the logo pop."""
    x = clamp(x)
    return 1 - math.exp(-6 * x) * math.cos(9 * x)


def window(t, a, b, fade=0.45):
    """0→1→0 visibility for a [a, b] window with fades."""
    return clamp((t - a) / fade) * clamp((b - t) / fade)


# ---------- assets ----------
def load_photo(name):
    im = Image.open(os.path.join(PHOTOS, name)).convert('RGB')
    # cover-fit to 1.18× the frame so Ken Burns has room to move
    s = max(W * 1.18 / im.width, H * 1.18 / im.height)
    return im.resize((int(im.width * s), int(im.height * s)), Image.LANCZOS)


def kenburns(im, p, zoom=(1.0, 1.08), pan=(0.5, 0.5, 0.5, 0.5)):
    """Crop a moving window. p∈[0,1]; zoom start/end; pan = (x0,y0,x1,y1) focus in 0..1."""
    z = zoom[0] + (zoom[1] - zoom[0]) * ease_in_out(p)
    cw, ch = im.width / 1.18 / z * 1.0, im.height / 1.18 / z * 1.0
    cw = min(cw, im.width)
    ch = cw * H / W
    if ch > im.height:
        ch = im.height
        cw = ch * W / H
    fx = pan[0] + (pan[2] - pan[0]) * ease_in_out(p)
    fy = pan[1] + (pan[3] - pan[1]) * ease_in_out(p)
    x = clamp(fx * im.width - cw / 2, 0, im.width - cw)
    y = clamp(fy * im.height - ch / 2, 0, im.height - ch)
    return im.resize((W, H), Image.BILINEAR, box=(x, y, x + cw, y + ch))


def rounded_mask(size, r):
    m = Image.new('L', size, 0)
    ImageDraw.Draw(m).rounded_rectangle([0, 0, size[0] - 1, size[1] - 1], r, fill=255)
    return m


def make_phone(path, height=860, crop_bottom=0):
    """Real app screenshot in a clean white device frame with a soft shadow (RGBA)."""
    shot = Image.open(path).convert('RGB')
    if crop_bottom:
        shot = shot.crop((0, 0, shot.width, shot.height - crop_bottom))
    bezel = 14
    sh = height - 2 * bezel
    sw = int(shot.width * sh / shot.height)
    shot = shot.resize((sw, sh), Image.LANCZOS)
    pw, ph = sw + 2 * bezel, height
    pad = 60
    out = Image.new('RGBA', (pw + 2 * pad, ph + 2 * pad), (0, 0, 0, 0))
    shadow = Image.new('RGBA', out.size, (0, 0, 0, 0))
    ImageDraw.Draw(shadow).rounded_rectangle([pad, pad + 24, pad + pw, pad + ph + 10], 64, fill=(31, 60, 96, 90))
    shadow = shadow.filter(ImageFilter.GaussianBlur(26))
    out.alpha_composite(shadow)
    body = Image.new('RGBA', (pw, ph), (255, 255, 255, 255))
    out.paste(body, (pad, pad), rounded_mask((pw, ph), 62))
    out.paste(shot, (pad + bezel, pad + bezel), rounded_mask((sw, sh), 50))
    return out


def text_img(txt, weight, size, fill, shadow=False, emoji=None):
    """Render a line of text (optionally followed by a colour emoji) to RGBA."""
    f = font(weight, size)
    bbox = f.getbbox(txt)
    tw, th = bbox[2] + 4, int(size * 1.25)
    e_img = None
    if emoji:
        ef = ImageFont.truetype('/usr/share/fonts/truetype/noto/NotoColorEmoji.ttf', 109)
        eb = Image.new('RGBA', (160, 140), (0, 0, 0, 0))
        ImageDraw.Draw(eb).text((0, 0), emoji, font=ef, embedded_color=True)
        eb = eb.crop(eb.getbbox())
        es = size * 0.82 / eb.height
        e_img = eb.resize((int(eb.width * es), int(eb.height * es)), Image.LANCZOS)
        tw += int(size * 0.3) + e_img.width
    pad = 30
    im = Image.new('RGBA', (tw + 2 * pad, th + 2 * pad), (0, 0, 0, 0))
    if shadow:
        sh = Image.new('RGBA', im.size, (0, 0, 0, 0))
        ImageDraw.Draw(sh).text((pad, pad + 3), txt, font=f, fill=(0, 0, 0, 150))
        im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(10)))
    ImageDraw.Draw(im).text((pad, pad), txt, font=f, fill=fill)
    if e_img:
        x = pad + bbox[2] + int(size * 0.3)
        y = pad + int((size * 1.02 - e_img.height) / 2) + int(size * 0.12)
        im.alpha_composite(e_img, (x, y))
    return im


_cache = {}


def cached(key, fn):
    if key not in _cache:
        _cache[key] = fn()
    return _cache[key]


def put(frame, img, cx, cy, alpha=1.0, scale=1.0, anchor='c'):
    """Alpha-composite img onto frame at centre (cx, cy) (or left-anchored with anchor='l')."""
    if alpha <= 0.003:
        return
    if scale != 1.0:
        img = img.resize((max(1, int(img.width * scale)), max(1, int(img.height * scale))), Image.BILINEAR)
    if alpha < 1.0:
        img = img.copy()
        a = img.getchannel('A').point(lambda v: int(v * alpha))
        img.putalpha(a)
    x = int(cx - (img.width / 2 if anchor == 'c' else 30))
    y = int(cy - img.height / 2)
    frame.alpha_composite(img, (x, y)) if x >= 0 and y >= 0 and x + img.width <= W and y + img.height <= H else _safe_paste(frame, img, x, y)


def _safe_paste(frame, img, x, y):
    layer = Image.new('RGBA', frame.size, (0, 0, 0, 0))
    layer.paste(img, (x, y), img)
    frame.alpha_composite(layer)


def animated_line(frame, key, txt, t, t_in, t_out, cx, cy, weight='Bold', size=96, fill=(255, 255, 255), shadow=True, emoji=None, anchor='c'):
    img = cached(('txt', key), lambda: text_img(txt, weight, size, fill, shadow, emoji))
    a = clamp((t - t_in) / 0.5) * clamp((t_out - t) / 0.4)
    rise = (1 - ease_out((t - t_in) / 0.7)) * 36
    put(frame, img, cx, cy + rise, a, anchor=anchor)


def scrim(frame, strength=0.55, top=0.35):
    """Soft bottom-to-middle darkening so white type stays readable on photos."""
    g = cached(('scrim', strength, top), lambda: _make_scrim(strength, top))
    frame.alpha_composite(g)


def _make_scrim(strength, top):
    col = Image.new('L', (1, H))
    for y in range(H):
        v = clamp((y / H - top) / (1 - top))
        col.putpixel((0, y), int(255 * strength * v ** 1.3))
    a = col.resize((W, H))
    g = Image.new('RGBA', (W, H), (10, 20, 35, 0))
    g.putalpha(a)
    return g


# ---------- scenes ----------
def photo_sequence(t, shots):
    """shots: list of (start, end, photo, zoom, pan). Cross-fades 0.5 s between overlapping shots."""
    frame = None
    for (a, b, name, zoom, pan) in shots:
        if t < a - 0.001 or t > b + 0.001:
            continue
        im = cached(('photo', name), lambda n=name: load_photo(n))
        layer = kenburns(im, (t - a) / (b - a), zoom, pan).convert('RGBA')
        if frame is None:
            frame = layer
        else:
            alpha = clamp((t - a) / 0.5)
            frame = Image.blend(frame, layer, ease_in_out(alpha))
    return frame


def brand_bg(t):
    def mk():
        bg = Image.new('RGBA', (W, H), CANVAS + (255,))
        # very soft accent wash in the corner (no blobs)
        wash = Image.new('L', (W, H))
        d = ImageDraw.Draw(wash)
        for i in range(40):
            v = int(70 * (1 - i / 40))
            d.rectangle([W - 60 * (40 - i) * 0 - (40 - i) * 30, 0, W, H], fill=v)
        tint = Image.new('RGBA', (W, H), (218, 230, 242, 255))
        tint.putalpha(wash.filter(ImageFilter.GaussianBlur(120)))
        bg.alpha_composite(tint)
        return bg
    return cached('brandbg', mk).copy()


FEATURES = [  # (screen file, label, emoji-free subtitle)
    ('l1-chats.png', 'Chats & groups', 'Chat by username. Your number stays private.'),
    ('l3-chat.png', 'Messages that feel like you', 'Voice notes, photos, reactions and replies.'),
    ('l4-call.png', 'Voice & video calls', 'Call one friend or the whole group.'),
    ('l6-story.png', 'Stories', 'Share the moment. Comment and react.'),
    ('l8-board.png', 'Communities', 'Boards for news, events and the hustle.'),
    ('l10-appearance.png', 'Make it yours', 'Themes, colours and wallpapers.'),
]
APP_A, APP_B = 10.0, 19.0


def scene_app(t):
    frame = brand_bg(t)
    # headline
    animated_line(frame, 'one', 'One place.', t, APP_A + 0.25, APP_B + 5, 150, 340, 'Black', 92, INK, False, anchor='l')
    animated_line(frame, 'more', 'More ways to connect.', t, APP_A + 0.55, APP_B + 5, 150, 452, 'Black', 92, ACCENT, False, anchor='l')
    seg = (APP_B - APP_A - 0.6) / len(FEATURES)
    # feature label under the headline
    for i, (fname, label, sub) in enumerate(FEATURES):
        a = APP_A + 0.6 + i * seg
        b = a + seg
        vis = window(t, a, b, 0.3)
        if vis <= 0:
            continue
        chip = cached(('chip', i), lambda l=label: _chip(l))
        subimg = cached(('sub', i), lambda s=sub: text_img(s, 'Medium', 40, INK2))
        dy = (1 - ease_out((t - a) / 0.5)) * 20
        put(frame, chip, 150 + chip.width / 2 - 30, 620 + dy, vis)
        put(frame, subimg, 150, 712 + dy, vis, anchor='l')
        # progress dots
    for i in range(len(FEATURES)):
        a = APP_A + 0.6 + i * seg
        active = a <= t < a + seg
        d = ImageDraw.Draw(frame)
        x = 156 + i * 34
        if active:
            d.rounded_rectangle([x, 806, x + 26, 818], 6, fill=ACCENT)
        else:
            d.ellipse([x, 806, x + 12, 818], fill=(190, 200, 214))
    # phones: current one centred on the right, slides in from the right; previous slides left and fades
    for i, (fname, _, _) in enumerate(FEATURES):
        a = APP_A + 0.6 + i * seg
        b = a + seg
        if t < a - 0.6 or t > b + 0.6:
            continue
        phone = cached(('phone', fname), lambda f=fname: make_phone(os.path.join(SCREENS, f), 900))
        p_in = ease_out((t - (a - 0.35)) / 0.7)
        p_out = ease_in_out((t - (b - 0.15)) / 0.6)
        x = 1490 + (1 - p_in) * 430 - p_out * 330
        alpha = clamp((t - (a - 0.35)) / 0.35) * (1 - p_out)
        scale = 1.0 - 0.06 * p_out
        if i == 0 and t < APP_A + 0.6:
            alpha = clamp((t - APP_A) / 0.5)
            x = 1490 + (1 - ease_out((t - APP_A) / 0.9)) * 430
        put(frame, phone, x, 540, alpha, scale)
    return frame


def _chip(label):
    f = font('Bold', 46)
    tw = f.getbbox(label)[2]
    im = Image.new('RGBA', (tw + 80, 84), (0, 0, 0, 0))
    ImageDraw.Draw(im).rounded_rectangle([0, 0, tw + 79, 83], 42, fill=ACCENT + (255,))
    ImageDraw.Draw(im).text((40, 12), label, font=f, fill=(255, 255, 255))
    return im


def scene_finale(t):
    t0 = 25.0
    frame = brand_bg(t)
    lt = t - t0
    icon = cached('icon', lambda: Image.open(ICON).convert('RGBA').resize((240, 240), Image.LANCZOS))
    icon_r = cached('icon_r', lambda: _round_icon(icon))
    # ripple rings
    d_layer = Image.new('RGBA', (W, H), (0, 0, 0, 0))
    dd = ImageDraw.Draw(d_layer)
    for k in range(3):
        rp = (lt - 0.3 - k * 0.35)
        if 0 < rp < 1.6:
            r = 140 + rp * 260
            a = int(120 * (1 - rp / 1.6))
            dd.ellipse([960 - r, 330 - r, 960 + r, 330 + r], outline=ACCENT + (a,), width=4)
    frame.alpha_composite(d_layer)
    s = 0.2 + 0.8 * spring(lt / 1.1)
    put(frame, icon_r, 960, 330, clamp(lt / 0.25), s)
    animated_line(frame, 'pingo', 'PINGO', t, t0 + 0.7, 99, 960, 585, 'Black', 150, INK, False, emoji='🇿🇦')
    animated_line(frame, 'tag', 'Your people. Your moments. Your space.', t, t0 + 1.4, 99, 960, 720, 'SemiBold', 56, INK2, False)
    # "Join us." pill
    pill = cached('pill', lambda: _pill('Join us.'))
    pa = clamp((lt - 2.1) / 0.4)
    put(frame, pill, 960, 850, pa, 0.85 + 0.15 * spring((lt - 2.1) / 0.8))
    animated_line(frame, 'url', 'pingo-uk23.onrender.com/download', t, t0 + 2.6, 99, 960, 965, 'Medium', 34, ACCENT, False)
    return frame


def _round_icon(icon):
    out = Image.new('RGBA', (icon.width + 120, icon.height + 120), (0, 0, 0, 0))
    sh = Image.new('RGBA', out.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle([60, 80, 60 + icon.width, 80 + icon.height], 70, fill=(47, 102, 144, 110))
    out.alpha_composite(sh.filter(ImageFilter.GaussianBlur(22)))
    out.paste(icon, (60, 60), rounded_mask(icon.size, 70))
    return out


def _pill(label):
    f = font('Black', 64)
    tw = f.getbbox(label)[2]
    w, h = tw + 150, 124
    im = Image.new('RGBA', (w + 80, h + 80), (0, 0, 0, 0))
    sh = Image.new('RGBA', im.size, (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle([40, 56, 40 + w, 56 + h], h // 2, fill=(47, 102, 144, 120))
    im.alpha_composite(sh.filter(ImageFilter.GaussianBlur(18)))
    ImageDraw.Draw(im).rounded_rectangle([40, 40, 40 + w, 40 + h], h // 2, fill=ACCENT + (255,))
    ImageDraw.Draw(im).text((40 + 75, 40 + 22), label, font=f, fill=(255, 255, 255))
    return im


OPENING = [
    (0.0, 2.9, 'jhb_golden.jpg', (1.12, 1.0), (0.5, 0.45, 0.5, 0.5)),
    (2.5, 5.3, 'crossing.jpg', (1.0, 1.08), (0.45, 0.55, 0.55, 0.5)),
]
CONNECT = [
    (5.0, 6.9, 'durban_run.jpg', (1.0, 1.07), (0.45, 0.45, 0.5, 0.4)),
    (6.5, 8.4, 'soweto_pose.jpg', (1.06, 1.0), (0.5, 0.35, 0.5, 0.4)),
    (8.0, 10.0, 'facepaint.jpg', (1.0, 1.07), (0.55, 0.35, 0.5, 0.3)),
]
BIGGER = [
    (19.0, 21.2, 'trad_dress.jpg', (1.0, 1.08), (0.5, 0.5, 0.5, 0.55)),
    (20.8, 23.2, 'soweto_towers.jpg', (1.08, 1.0), (0.45, 0.5, 0.55, 0.5)),
    (22.8, 25.0, 'tablemtn.jpg', (1.0, 1.08), (0.5, 0.5, 0.5, 0.5)),
]


def render_frame(t):
    if t < 10.0:
        frame = photo_sequence(t, OPENING if t < 5.0 else CONNECT)
        if 4.6 <= t < 5.0:  # bridge between the two photo groups
            frame = Image.blend(photo_sequence(t, OPENING), photo_sequence(5.0, CONNECT), ease_in_out((t - 4.6) / 0.4))
        scrim(frame)
        animated_line(frame, 'streets', 'From our streets…', t, 0.5, 2.75, 960, 800, 'Black', 104)
        animated_line(frame, 'people', 'To our people…', t, 2.85, 4.9, 960, 800, 'Black', 104)
        animated_line(frame, 'conn1', 'Connection brings', t, 5.6, 9.7, 960, 740, 'Black', 110)
        animated_line(frame, 'conn2', 'us together.', t, 5.9, 9.7, 960, 868, 'Black', 110)
        if t > 9.5:  # dissolve into the brand canvas
            frame = Image.blend(frame, brand_bg(t), ease_in_out((t - 9.5) / 0.5))
    elif t < 19.0:
        frame = scene_app(t)
    elif t < 25.0:
        frame = photo_sequence(t, BIGGER)
        if t < 19.5:
            frame = Image.blend(scene_app(t), frame, ease_in_out((t - 19.0) / 0.5))
        scrim(frame, 0.6, 0.3)
        animated_line(frame, 'made', 'Made for South Africans.', t, 19.6, 24.7, 960, 760, 'Black', 110)
        animated_line(frame, 'built', 'Built for connection.', t, 21.4, 24.7, 960, 885, 'Black', 110, (214, 232, 246))
        # the real welcome post floats in over the photos
        ph = cached('phone_official', lambda: make_phone(os.path.join(SCREENS, 'l2-official.png'), 620))
        pa = clamp((t - 22.0) / 0.5) * clamp((24.75 - t) / 0.35)
        put(frame, ph, 1600, 330 + (1 - ease_out((t - 22.0) / 0.7)) * 60, pa)
        if t > 24.6:
            frame = Image.blend(frame, scene_finale(25.0), ease_in_out((t - 24.6) / 0.4))
    else:
        frame = scene_finale(t)
    return frame.convert('RGB')


def main():
    music = sys.argv[1]
    out = sys.argv[2]
    only = sys.argv[3] if len(sys.argv) > 3 else None
    if only:  # preview stills: render.py music.wav out_dir 2,6,12
        os.makedirs(out, exist_ok=True)
        for s in only.split(','):
            render_frame(float(s)).save(os.path.join(out, f'still-{float(s):05.1f}.jpg'), quality=88)
        return
    ff = subprocess.Popen([
        'ffmpeg', '-y', '-hide_banner', '-loglevel', 'error',
        '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{W}x{H}', '-r', str(FPS), '-i', '-',
        '-i', music,
        '-map', '0:v', '-map', '1:a',
        '-c:v', 'libx264', '-preset', 'slow', '-crf', '18', '-profile:v', 'high', '-level', '4.1', '-pix_fmt', 'yuv420p',
        '-af', 'loudnorm=I=-14:TP=-1.5:LRA=11', '-c:a', 'aac', '-b:a', '192k', '-ar', '44100',
        '-t', f'{DUR:.3f}', '-movflags', '+faststart', out,
    ], stdin=subprocess.PIPE)
    for i in range(NF):
        ff.stdin.write(render_frame(i / FPS).tobytes())
        if i % 90 == 0:
            print(f'{i / FPS:5.1f}s', flush=True)
    ff.stdin.close()
    sys.exit(ff.wait())


if __name__ == '__main__':
    main()
