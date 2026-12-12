import os, json, subprocess
from collections import Counter
from PIL import Image, ImageDraw, ImageFont
from content import SERIES, POSTS
from build import folder, ROOT
jobs = json.load(open(os.path.join(os.path.dirname(__file__), "jobs.json")))
def font(name, size): return ImageFont.truetype(subprocess.check_output(["fc-match", "-f", "%{file}", name]).decode(), size)

# captions + sources
L = ["# Pingo Daily: launch batch (21 posts)", "", "Facts checked on 12 December 2026. Sources are listed under every post.",
     "Carousels: upload the slides in order as a TikTok photo post. Singles: post the one image.", ""]
for k, p in enumerate(POSTS, 1):
    n = len(p["slides"]); name = SERIES[p["series"]][0]
    L += [f"## {k:02d} · {name}: {p['title']}", "", f"- **Format:** {'Carousel, ' + str(n) + ' slides' if n > 1 else 'Single image'}",
          f"- **Files:** `Posts/{folder(k, p)}/`", "", "**Caption (copy-paste):**", "", "```", p["caption"], "", p["tags"], "```", "", "**Sources / basis:**", ""]
    L += [f"- {s}" for s in p["sources"]] + [""]
os.makedirs(os.path.join(ROOT, "Captions"), exist_ok=True)
open(os.path.join(ROOT, "Captions", "Pingo_Daily_Captions_and_Sources.md"), "w").write("\n".join(L))

# contact sheet: one row per post
W, H, pad = 216, 384, 16
rows = len(POSTS); maxs = max(len(p["slides"]) for p in POSTS)
img = Image.new("RGB", (pad + 420 + maxs * (W + pad), 140 + rows * (H + pad) + pad), "#F3F5FA"); d = ImageDraw.Draw(img)
d.text((pad, 40), "Pingo Daily · launch batch · 21 posts · 48 images", font=font("Inter Display:black", 54), fill="#1C2240")
f1, f2 = font("Inter Display:black", 30), font("JetBrains Mono", 20)
for k, p in enumerate(POSTS, 1):
    y = 140 + (k - 1) * (H + pad); name, bg, fg = SERIES[p["series"]][:3]
    d.rounded_rectangle((pad, y, pad + 400, y + H), 24, fill=bg)
    d.text((pad + 24, y + 24), f"{k:02d}", font=f1, fill=fg); d.text((pad + 24, y + 70), name.upper(), font=f2, fill=fg)
    d.multiline_text((pad + 24, y + 110), "\n".join(__import__("textwrap").wrap(p["title"], 22)), font=f1, fill=fg, spacing=8)
    for i, j in enumerate([j for j in jobs if j["post"] == k]):
        img.paste(Image.open(j["png"]).convert("RGB").resize((W, H), Image.LANCZOS), (pad + 420 + i * (W + pad), y))
os.makedirs(os.path.join(ROOT, "Preview"), exist_ok=True)
img.save(os.path.join(ROOT, "Preview", "Pingo_Daily_Contact_Sheet.png"), optimize=True)

# series identity sheet: first slide of first post per series
seen = {}
for k, p in enumerate(POSTS, 1): seen.setdefault(p["series"], k)
order = list(SERIES)
sh = Image.new("RGB", (5 * (300 + 20) + 20, 140 + 2 * (533 + 70) + 20), "#FFFFFF"); d = ImageDraw.Draw(sh)
d.text((20, 40), "Pingo Daily · 10 series, one family", font=font("Inter Display:black", 50), fill="#1C2240")
for i, s in enumerate(order):
    j = next(j for j in jobs if j["post"] == seen[s]); x = 20 + (i % 5) * 320; y = 140 + (i // 5) * 603
    sh.paste(Image.open(j["png"]).convert("RGB").resize((300, 533), Image.LANCZOS), (x, y))
    d.text((x, y + 545), SERIES[s][0], font=font("Inter Display:black", 26), fill="#1C2240")
sh.save(os.path.join(ROOT, "Preview", "Pingo_Daily_Series_Identities.png"), optimize=True)
print("ok", Counter(p["series"] for p in POSTS))
