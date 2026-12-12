"""Captions markdown, xlsx schedule, contact sheet, and QC. Run after build.py + render.cjs."""
import os, re, json
from datetime import date, timedelta
from collections import Counter
from PIL import Image, ImageDraw, ImageFont
from openpyxl import Workbook
from openpyxl.styles import Font, PatternFill, Alignment, Border, Side
from openpyxl.utils import get_column_letter
from posts import POSTS
from build import target, ROOT

URL = "https://pingo-uk23.onrender.com/download"
PHASES = [("2026-12-12", "2026-12-18", "Introducing Pingo's personality"), ("2026-12-19", "2026-12-25", "Festive season"),
          ("2026-12-26", "2026-12-31", "December realities"), ("2027-01-01", "2027-01-05", "Fresh beginnings"),
          ("2027-01-06", "2027-01-10", "Building the Pingo community")]

def phase(d):
    for a, b, n in PHASES:
        if a <= d <= b: return n

def nice(d):
    x = date.fromisoformat(d); return x.strftime("%A, ") + str(x.day) + x.strftime(" %B %Y")

def slot_name(p): return "Post 1 · Morning" if p["post"].endswith("Morning") else "Post 2 · Evening"

def rel(p): return os.path.relpath(target(p), ROOT)

# ── QC ──────────────────────────────────────────────────────────────────────────────
def qc():
    errs = []
    days = [date(2026, 12, 12) + timedelta(i) for i in range(30)]
    want = {(d.isoformat(), s) for d in days for s in ("Post_01_Morning", "Post_02_Evening")}
    have = {(p["date"], p["post"]) for p in POSTS}
    if want != have: errs.append(f"date/slot mismatch: missing {want-have} extra {have-want}")
    if len(POSTS) != 60: errs.append(f"{len(POSTS)} posts")
    for p in POSTS:
        f = target(p)
        if not os.path.exists(f): errs.append("missing " + f); continue
        if Image.open(f).size != (1080, 1920): errs.append("size " + f)
        for k in ("concept", "caption", "cta", "tags", "cat", "slot"):
            if not p.get(k): errs.append(f"{p['date']} {p['post']} missing {k}")
        if len(p["caption"]) + len(p["tags"]) > 2000: errs.append("caption too long " + p["date"])
        if not p["tags"].startswith("#Pingo"): errs.append("tags " + p["date"])
    # banned claims: never say encrypted/E2EE, no follower mechanics, no store listings
    banned = re.compile(r"end-to-end|encrypt|follower|trending|App Store|Play Store|Google Play", re.I)
    for p in POSTS:
        blob = json.dumps(p, ensure_ascii=False)
        m = banned.search(blob)
        if m: errs.append(f"banned word '{m.group(0)}' in {p['date']} {p['post']}")
    return errs

# ── captions md ─────────────────────────────────────────────────────────────────────
def captions():
    out = ["# Pingo: 30-Day TikTok Campaign: all 60 captions", "",
           "12 December 2026 – 10 January 2027 · 2 posts a day · 1080×1920 posters", "",
           f"Download link for every CTA: **{URL}** (Android: tap Download · iPhone: open in Safari → Share → Add to Home Screen).",
           "Put the link in your TikTok bio and say “link in bio” in comments; TikTok doesn't make links in captions clickable.", ""]
    cur = None
    for p in POSTS:
        ph = phase(p["date"])
        if ph != cur:
            out += ["", f"## {ph}", ""]; cur = ph
        out += [f"### Post {p['n']:02d} · {nice(p['date'])} · {slot_name(p)} ({p['slot']})", "",
                f"- **Category:** {p['cat']}", f"- **Concept:** {p['concept']}", f"- **Poster:** `{rel(p)}`",
                f"- **CTA:** {p['cta']}", "", "**Caption (copy-paste):**", "", "```", p["caption"], "", p["tags"], "```", ""]
    os.makedirs(os.path.join(ROOT, "Captions"), exist_ok=True)
    open(os.path.join(ROOT, "Captions", "All_60_Captions.md"), "w").write("\n".join(out))

# ── xlsx ────────────────────────────────────────────────────────────────────────────
def xlsx():
    wb = Workbook(); ws = wb.active; ws.title = "Schedule"
    hdr = ["#", "Date", "Day", "Post", "Time (SAST)", "Phase", "Category", "Concept", "Poster file", "TikTok caption", "CTA", "Hashtags", "Posted? ✓"]
    ws.append(hdr)
    for p in POSTS:
        d = date.fromisoformat(p["date"])
        ws.append([p["n"], d, d.strftime("%A"), slot_name(p), p["slot"], phase(p["date"]), p["cat"], p["concept"], rel(p), p["caption"], p["cta"], p["tags"], ""])
    widths = [5, 12, 11, 17, 11, 26, 18, 48, 44, 60, 30, 40, 10]
    for i, w in enumerate(widths, 1): ws.column_dimensions[get_column_letter(i)].width = w
    head = PatternFill("solid", fgColor="2F6690"); thin = Side(style="thin", color="D5DBE6")
    for c in ws[1]:
        c.font = Font(bold=True, color="FFFFFF"); c.fill = head; c.alignment = Alignment(vertical="center", wrap_text=True)
    band = PatternFill("solid", fgColor="F3F5FA")
    for r in range(2, ws.max_row + 1):
        for c in ws[r]:
            c.alignment = Alignment(vertical="top", wrap_text=True); c.border = Border(bottom=thin)
            if (r // 2) % 2 == 0: c.fill = band
        ws.cell(r, 2).number_format = "DD MMM YYYY"
    ws.freeze_panes = "C2"; ws.auto_filter.ref = ws.dimensions
    # summary sheet
    s = wb.create_sheet("Mix")
    s.append(["Category", "Posts"]); [s.append([k, v]) for k, v in sorted(Counter(p["cat"] for p in POSTS).items(), key=lambda x: -x[1])]
    s.append([]); s.append(["Phase", "Dates"]); [s.append([n, f"{a} → {b}"]) for a, b, n in PHASES]
    s.append([]); s.append(["Download link", URL])
    for c in (s["A1"], s["B1"]): c.font = Font(bold=True)
    s.column_dimensions["A"].width = 34; s.column_dimensions["B"].width = 44
    os.makedirs(os.path.join(ROOT, "Campaign_Schedule"), exist_ok=True)
    wb.save(os.path.join(ROOT, "Campaign_Schedule", "30_Day_Publication_Schedule.xlsx"))

# ── contact sheet ───────────────────────────────────────────────────────────────────
def sheet():
    W, Hh, pad, cols = 270, 480, 20, 10
    lab = 54; rows = 6
    img = Image.new("RGB", (cols * W + (cols + 1) * pad, 150 + rows * (Hh + lab) + (rows + 1) * pad), "#F3F5FA")
    d = ImageDraw.Draw(img)
    big = ImageFont.truetype("/usr/share/fonts/truetype/inter/InterDisplay-Black.ttf", 60) if os.path.exists("/usr/share/fonts/truetype/inter/InterDisplay-Black.ttf") else ImageFont.load_default()
    try:
        import subprocess
        fb = subprocess.check_output(["fc-match", "-f", "%{file}", "Inter Display:black"]).decode()
        fr = subprocess.check_output(["fc-match", "-f", "%{file}", "JetBrains Mono"]).decode()
        big = ImageFont.truetype(fb, 60); small = ImageFont.truetype(fr, 17)
    except Exception:
        small = ImageFont.load_default()
    d.text((pad, 40), "Pingo · 30-day TikTok campaign · 12 Dec 2026 – 10 Jan 2027 · 60 posters", font=big, fill="#1C2240")
    for i, p in enumerate(POSTS):
        x = pad + (i % cols) * (W + pad); y = 150 + pad + (i // cols) * (Hh + lab + pad)
        im = Image.open(target(p)).convert("RGB").resize((W, Hh), Image.LANCZOS)
        img.paste(im, (x, y))
        dd = date.fromisoformat(p["date"])
        d.text((x, y + Hh + 8), f"{p['n']:02d} · {dd.day} {dd.strftime('%b')} · {'AM' if 'Morning' in p['post'] else 'PM'}", font=small, fill="#1C2240")
        d.text((x, y + Hh + 30), p["cat"].upper(), font=small, fill="#2F6690")
    os.makedirs(os.path.join(ROOT, "Campaign_Preview"), exist_ok=True)
    img.save(os.path.join(ROOT, "Campaign_Preview", "All_60_Posters_Contact_Sheet.png"), optimize=True)

if __name__ == "__main__":
    for i, p in enumerate(POSTS, 1): p["n"] = i
    errs = qc()
    print("QC:", "PASS" if not errs else errs)
    captions(); xlsx(); sheet()
    print(Counter(p["cat"] for p in POSTS))
