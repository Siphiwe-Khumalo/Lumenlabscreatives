"""Pingo Daily generator: content.py -> html/*.html + jobs.json (render with render.cjs)."""
import json, os, re
from content import SERIES, POSTS

SRC = os.path.dirname(os.path.abspath(__file__)); ROOT = os.path.dirname(SRC)
HTML = os.path.join(SRC, "html"); os.makedirs(HTML, exist_ok=True)
ICON = "file://" + os.path.join(ROOT, "..", "PINGO_30_DAY_CAMPAIGN", "_source", "icon.png")
ICON = "file://" + os.path.normpath(ICON[7:])

CSS = r"""
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:1080px;height:1920px;overflow:hidden}
body{font-family:Inter,sans-serif;background:var(--bg);color:var(--fg);-webkit-font-smoothing:antialiased}
.p{position:relative;width:1080px;height:1920px;overflow:hidden;background:var(--bg)}
.safe{position:absolute;left:84px;right:144px;top:168px;bottom:520px;display:flex;flex-direction:column}
.mast{display:flex;align-items:center;gap:14px;flex:none}
.mast img{width:50px;height:50px;border-radius:14px}
.mast .w{font:900 30px/1 'Inter Display';letter-spacing:-.5px}.mast .w span{font-weight:500;opacity:.7}
.badge{margin-left:auto;display:flex;align-items:center;gap:10px;padding:10px 18px;border-radius:999px;background:var(--fg);color:var(--bg);font:700 20px 'JetBrains Mono';letter-spacing:2px;text-transform:uppercase}
.count{position:absolute;top:96px;right:144px;font:700 22px 'JetBrains Mono';letter-spacing:2px;color:var(--muted)}
h1,.h{font-family:'Inter Display';font-weight:900;letter-spacing:-2.5px;line-height:1}
em{font-style:normal;color:var(--acc)}
.serif h1,.serif .h{font-family:'Bitstream Charter',Georgia,serif;font-weight:700;letter-spacing:-1.5px;line-height:1.05}
.serif em{font-style:italic}
.kick{font:600 22px/1.3 'JetBrains Mono';letter-spacing:4px;text-transform:uppercase;color:var(--muted)}
.body{font-size:36px;line-height:1.42;font-weight:500}
.body b{font-weight:800}
.muted{color:var(--muted)}
.card{background:var(--card);color:var(--cardfg);border-radius:34px}
.src{font:500 19px/1.35 'JetBrains Mono';color:var(--muted);letter-spacing:.3px}
.foot{position:absolute;left:84px;right:144px;top:1428px;display:flex;align-items:center;gap:12px;font:600 19px/1 'JetBrains Mono';letter-spacing:1.5px;color:var(--muted)}
.foot i{flex:1;height:2px;background:currentColor;opacity:.3}
.grow{flex:1;min-height:0}
.art{font-size:150px;line-height:1}
.num{font:900 30px 'Inter Display';width:64px;height:64px;border-radius:50%;display:grid;place-items:center;background:var(--acc);color:var(--bg);flex:none}
.q{display:inline-block;margin-top:26px;padding:18px 24px;border-radius:22px;background:var(--fg);color:var(--bg);font:800 30px/1.25 'Inter Display';letter-spacing:-.3px}
.swipe{font:800 28px 'Inter Display';display:inline-flex;align-items:center;gap:12px;padding:16px 26px;border-radius:999px;border:3px solid currentColor}
.dots{display:flex;gap:10px}.dots i{width:14px;height:14px;border-radius:50%;background:var(--fg);opacity:.25}.dots i.on{opacity:1;width:38px;border-radius:8px}
/* motifs */
.m-stripe::before{content:"";position:absolute;left:0;top:0;bottom:0;width:30px;background:linear-gradient(#007A4D 0 16.6%,#FFB612 0 33.3%,#DE3831 0 50%,#002395 0 66.6%,#1B1C1E 0 83.3%,#FFFFFF 0)}
.m-ledger{background-image:repeating-linear-gradient(transparent 0 71px,rgba(16,48,42,.10) 71px 73px)}
.m-grid{background-image:linear-gradient(rgba(28,34,64,.09) 2px,transparent 2px),linear-gradient(90deg,rgba(28,34,64,.09) 2px,transparent 2px);background-size:120px 120px}
.m-blueprint{background-image:linear-gradient(rgba(47,102,144,.10) 1.5px,transparent 1.5px),linear-gradient(90deg,rgba(47,102,144,.10) 1.5px,transparent 1.5px),linear-gradient(rgba(47,102,144,.05) 1px,transparent 1px),linear-gradient(90deg,rgba(47,102,144,.05) 1px,transparent 1px);background-size:180px 180px,180px 180px,36px 36px,36px 36px}
.radar{position:absolute;right:-260px;top:-260px;width:900px;height:900px;border-radius:50%;border:2px solid rgba(156,196,228,.16);box-shadow:0 0 0 110px rgba(28,34,64,0),inset 0 0 0 110px rgba(28,34,64,0)}
.radar::before,.radar::after{content:"";position:absolute;inset:120px;border-radius:50%;border:2px solid rgba(156,196,228,.14)}
.radar::after{inset:250px;border-color:rgba(156,196,228,.12)}
.ghost{position:absolute;font-family:'Inter Display';font-weight:900;color:var(--fg);opacity:.07;line-height:.8;pointer-events:none}
.rule{height:6px;background:var(--acc);width:120px;margin:28px 0}
/* components */
.stepcard{padding:44px 46px}
.li{display:flex;gap:24px;padding:26px 0;border-top:2px solid color-mix(in srgb,var(--fg) 18%,transparent)}
.li b{display:block;font:800 36px/1.15 'Inter Display';letter-spacing:-.5px}.li span{display:block;font-size:28px;line-height:1.38;color:var(--muted);margin-top:6px}
.node{display:flex;gap:24px;align-items:center;padding:17px 26px;border-radius:26px;background:var(--card);color:#1B1C1E}
.node .e{font-size:54px;width:70px;text-align:center;flex:none}.node b{display:block;font:800 31px/1.15 'Inter Display'}.node span{display:block;font-size:24px;line-height:1.35;color:#565C68;margin-top:4px}
.arrow{text-align:center;font:900 26px/1 'Inter Display';color:var(--acc);margin:3px 0}
.bar{margin-top:30px}.bar .lab{display:flex;justify-content:space-between;align-items:baseline;font:800 33px 'Inter Display'}.bar .lab small{font:600 22px 'Inter';color:var(--muted)}
.bar .track{height:74px;border-radius:18px;background:color-mix(in srgb,var(--fg) 10%,transparent);margin-top:12px;overflow:hidden}
.bar .fill{height:100%;border-radius:18px;background:var(--acc);display:flex;align-items:center;justify-content:flex-end;padding-right:22px;font:800 30px 'Inter Display';color:var(--bg);white-space:nowrap}
.opt{display:flex;align-items:center;gap:20px;padding:30px 30px;border-radius:26px;background:var(--card);color:#1B1C1E;font:800 36px 'Inter Display';margin-top:18px}
.opt i{width:40px;height:40px;border-radius:50%;border:4px solid #1F4E73;flex:none}
.chip{display:inline-block;padding:16px 24px;border-radius:999px;background:var(--card);color:#1B1C1E;font:700 28px 'Inter';margin:0 12px 14px 0}
.ev{display:flex;gap:28px;padding:24px 0;border-left:4px solid var(--acc);padding-left:30px;position:relative}
.ev::before{content:"";position:absolute;left:-14px;top:34px;width:24px;height:24px;border-radius:50%;background:var(--acc)}
.ev b{font:900 34px 'Inter Display';min-width:150px;flex:none}.ev span{font-size:31px;line-height:1.35}
.fx{padding:28px 30px;border-radius:28px;background:var(--card);color:#1B1C1E}
.fx .e{font-size:50px}.fx b{display:block;font:800 31px/1.15 'Inter Display';margin:10px 0 6px}.fx span{font-size:24px;line-height:1.35;color:#565C68}
.mythrow{border-radius:30px;overflow:hidden;margin-top:24px}
.mythrow .m,.mythrow .f{padding:26px 30px;display:flex;gap:20px;align-items:flex-start}
.mythrow .m{background:#3A2A2E;color:#fff}.mythrow .f{background:#fff;color:#1B1C1E}
.mythrow .tag{font:800 20px 'JetBrains Mono';letter-spacing:2px;padding:8px 14px;border-radius:10px;flex:none;margin-top:4px}
.mythrow .m .tag{background:#E2382B;color:#fff}.mythrow .f .tag{background:#7FD69A;color:#10302A}
.mythrow p{font-size:30px;line-height:1.35;font-weight:600}.mythrow .m p{text-decoration:line-through;text-decoration-thickness:3px;text-decoration-color:rgba(255,255,255,.5)}
"""

FIT = r"""<script>
document.fonts.ready.then(()=>{for(const el of document.querySelectorAll('[data-fit]')){let s=+el.dataset.fit;const min=+(el.dataset.min||40),h=+(el.dataset.h||1e5),w=el.parentElement.clientWidth;el.style.fontSize=s+'px';while(s>min&&(el.scrollWidth>w+1||el.offsetHeight>h)){s-=2;el.style.fontSize=s+'px';}}document.body.dataset.ready='1';});
</script>"""

def muted(fg):
    return "rgba(255,255,255,.74)" if fg.upper() == "#FFFFFF" else "rgba(20,24,40,.66)"

def page(ser, inner, idx, total, src=None):
    name, bg, fg, acc, card, motif = SERIES[ser]
    deco = ""
    if motif == "radar": deco = '<div class="radar"></div>'
    if motif == "qmark": deco = '<div class="ghost" style="font-size:1300px;right:-120px;top:240px">?</div>'
    if motif == "quote": deco = '<div class="ghost" style="font-family:\'Bitstream Charter\';font-size:900px;left:30px;top:120px">“</div>'
    if motif == "wide": deco = '<div style="position:absolute;left:84px;top:150px;width:200px;height:6px;background:var(--acc)"></div>'
    count = f'<div class="count">{idx}/{total}</div>' if total > 1 else ""
    srcl = f'<div class="src" style="margin-top:20px">Source: {src}</div>' if src else ""
    cls = f"p m-{motif}" + (" serif" if motif in ("serif", "quote") else "")
    return f"""<!DOCTYPE html><html><head><meta charset="utf-8"><style>{CSS}
:root{{--bg:{bg};--fg:{fg};--acc:{acc};--card:{card};--muted:{muted(fg)};--cardfg:{'#FFFFFF' if card.upper()=='#2A2B2F' else '#1B1C1E'};--cardbody:{'rgba(255,255,255,.85)' if card.upper()=='#2A2B2F' else '#30343C'}}}</style></head><body>
<div class="{cls}">{deco}{count}<div class="safe">
<div class="mast"><img src="{ICON}"><div class="w">pingo <span>daily</span></div><div class="badge">{name}</div></div>
{inner}{srcl}</div>
<div class="foot"><span>PINGO DAILY</span><i></i><span>INTERESTING THINGS HAPPEN EVERYWHERE</span></div>
</div>{FIT}</body></html>"""

def dots(i, n):
    return '<div class="dots">' + "".join(f'<i class="{"on" if k == i else ""}"></i>' for k in range(1, n + 1)) + "</div>"

# ── slide types ─────────────────────────────────────────────────────────────────────
def s_cover(s, i, n):
    sw = '<div style="margin-top:46px"><span class="swipe">Swipe →</span></div>' if n > 1 else ""
    return f"""<div class="grow"></div><div class="art">{s['art']}</div>
<h1 data-fit="120" data-min="70" data-h="560" style="margin-top:40px">{s['title']}</h1>
<div class="body muted" style="margin-top:30px">{s['deck']}</div>{sw}<div class="grow"></div>"""

def s_step(s, i, n):
    src = f'<div class="src" style="margin-top:24px;color:#6B7283">Source: {s["src"]}</div>' if s.get("src") else ""
    return f"""<div class="grow"></div><div style="display:flex;align-items:flex-end;justify-content:space-between">
<div class="art" style="font-size:130px">{s['art']}</div>{dots(i, n)}</div>
<div class="card stepcard" style="margin-top:34px"><div style="display:flex;gap:22px;align-items:center"><div class="num">{s['n']}</div>
<div class="h" style="font-size:60px;letter-spacing:-1.5px">{s['title']}</div></div>
<div class="body" style="margin-top:28px;font-size:40px;color:var(--cardbody)">{s['body']}</div>{src}</div><div class="grow"></div>"""

def s_takeaway(s, i, n):
    return f"""<div class="grow"></div><div class="kick">The takeaway</div>
<h1 style="font-size:96px;margin-top:20px">{s['title']}</h1><div class="rule"></div>
<div class="body">{s['body']}</div>
<div><span class="q">💬 {s['question']}</span></div><div class="grow"></div>"""

def s_stat(s, i, n):
    return f"""<div class="grow"></div>{dots(i, n)}
<div class="h" data-fit="420" data-min="160" style="color:var(--acc);letter-spacing:-12px;line-height:.85;margin-top:40px;white-space:nowrap">{s['big']}</div>
<div class="h" style="font-size:58px;letter-spacing:-1.5px;margin-top:22px">{s['label']}</div>
<div class="body muted" style="margin-top:28px">{s['body']}</div>
<div class="src" style="margin-top:24px">Source: {s['src']}</div><div class="grow"></div>"""

def s_fact(s, i, n):
    q = f'<div><span class="q">💬 {s["question"]}</span></div>' if s.get("question") else ""
    return f"""<div class="kick" style="margin-top:56px">{s['kicker']}</div><div class="art" style="margin-top:34px;font-size:130px">{s['art']}</div>
<h1 data-fit="98" data-min="60" data-h="420" style="margin-top:30px">{s['big']}</h1><div class="rule"></div>
<div class="body" style="font-size:33px">{s['body']}</div>
<div class="body muted" style="font-size:30px;margin-top:22px;font-style:italic">{s['foot']}</div>{q}"""

def s_grid12(s, i, n):
    cells = "".join(f'<div style="background:var(--card);border-radius:20px;padding:20px 18px;font:800 26px \'Inter Display\';color:#1B1C1E{";background:var(--acc);color:#fff" if k == 11 else ""}">{x}</div>' for k, x in enumerate(s["items"]))
    return f"""<div class="kick" style="margin-top:56px">{s['kicker']}</div>
<h1 data-fit="104" data-min="60" data-h="260" style="margin-top:26px">{s['big']}</h1>
<div style="display:grid;grid-template-columns:repeat(3,1fr);gap:14px;margin-top:36px">{cells}</div>
<div class="body" style="font-size:31px;margin-top:30px">{s['body']}</div>
<div><span class="q">💬 {s['question']}</span></div>"""

def s_bars(s, i, n):
    mx = max(b[1] for b in s["bars"])
    bars = "".join(f'<div class="bar"><div class="lab"><span>{l}</span><small>{sub}</small></div><div class="track"><div class="fill" style="width:{max(24, v / mx * 100):.1f}%">{d}</div></div></div>' for l, v, d, sub in s["bars"])
    dts = dots(i, n) if n > 1 else ""
    return f"""<div style="margin-top:50px">{dts}</div><div class="kick" style="margin-top:30px">{s['kicker']}</div>
<h1 data-fit="92" data-min="56" data-h="300" style="margin-top:22px">{s['title']}</h1>
<div style="margin-top:20px">{bars}</div>
<div class="body" style="font-size:32px;margin-top:40px">{s['body']}</div>
<div class="src" style="margin-top:26px">{s['note']}</div>"""

def s_list(s, i, n):
    items = "".join(f'<div class="li"><div class="num" style="width:56px;height:56px;font-size:26px">{k + 1}</div><div><b>{a}</b><span>{b}</span></div></div>' for k, (a, b) in enumerate(s["items"]))
    return f"""<div class="kick" style="margin-top:56px">{s['kicker']}</div>
<h1 data-fit="88" data-min="56" data-h="300" style="margin:24px 0 30px">{s['title']}</h1>{items}
<div class="grow"></div><div class="body" style="font-size:29px;font-weight:700">{s['foot']}</div>"""

def s_flow(s, i, n):
    nodes = '<div class="arrow">↓</div>'.join(f'<div class="node"><div class="e">{e}</div><div><b>{a}</b><span>{b}</span></div></div>' for e, a, b in s["nodes"])
    return f"""<div class="kick" style="margin-top:44px">{s['kicker']}</div>
<h1 data-fit="84" data-min="54" data-h="200" style="margin:20px 0 28px">{s['title']}</h1>{nodes}
<div class="grow"></div><div class="body" style="font-size:27px;font-weight:600">{s['foot']}</div>"""

def s_question(s, i, n):
    opts = "".join(f'<div class="opt"><i></i>{o}</div>' for o in s.get("options", []))
    chips = "".join(f'<span class="chip">{c}</span>' for c in s.get("chips", []))
    chips = f'<div style="margin-top:36px">{chips}</div>' if chips else ""
    return f"""<div class="grow"></div><div class="kick">Today’s question</div>
<h1 data-fit="120" data-min="70" data-h="560" style="margin-top:24px">{s['q']}</h1>
<div style="margin-top:40px">{opts}</div>{chips}
<div class="body" style="font-size:31px;margin-top:34px;font-weight:600">{s['prompt']}</div><div class="grow"></div>"""

def s_opinion(s, i, n):
    args = "".join(f'<div class="li" style="border-color:rgba(27,28,30,.2)"><div style="font:900 40px \'Inter Display\';width:40px;flex:none">—</div><div><span style="color:#1B1C1E;font-size:31px;margin:0">{a}</span></div></div>' for a in s["args"])
    return f"""<div class="grow"></div><div class="kick" style="color:#1B1C1E">Opinion · not fact</div>
<h1 data-fit="112" data-min="66" data-h="520" style="margin:26px 0 36px">{s['statement']}</h1>{args}
<div style="margin-top:34px;display:flex;gap:16px"><span class="q" style="margin:0">👍🏾 Agree</span><span class="q" style="margin:0;background:transparent;color:#1B1C1E;border:4px solid #1B1C1E">👎🏾 Disagree</span></div>
<div class="grow"></div>"""

def s_timeline(s, i, n):
    evs = "".join(f'<div class="ev"><b>{y}</b><span>{t}</span></div>' for y, t in s["events"])
    return f"""<div class="kick" style="margin-top:56px">{s['kicker']}</div>
<h1 data-fit="104" data-min="60" data-h="260" style="margin:24px 0 40px">{s['title']}</h1>
<div style="margin-left:14px">{evs}</div><div class="grow"></div>
<div class="body" style="font-size:31px;font-weight:700">{s['foot']}</div>"""

def s_factors(s, i, n):
    cells = "".join(f'<div class="fx"><div class="e">{e}</div><b>{a}</b><span>{b}</span></div>' for e, a, b in s["items"])
    return f"""<div class="kick" style="margin-top:50px">{s['kicker']}</div>
<h1 data-fit="92" data-min="56" data-h="280" style="margin:22px 0 34px">{s['title']}</h1>
<div style="display:grid;grid-template-columns:1fr 1fr;gap:18px">{cells}</div><div class="grow"></div>
<div class="body" style="font-size:29px;font-weight:700">{s['foot']}</div>"""

def s_myth(s, i, n):
    rows = "".join(f'<div class="mythrow"><div class="m"><span class="tag">MYTH</span><p>{m}</p></div><div class="f"><span class="tag">FACT</span><p>{f}</p></div></div>' for m, f in s["pairs"])
    return f"""<div class="kick" style="margin-top:56px">{s['kicker']}</div>
<h1 style="font-size:100px;margin:22px 0 16px">Phone battery <em>myths</em></h1>{rows}
<div class="grow"></div><div class="body" style="font-size:30px;font-weight:700">{s['foot']}</div>"""

T = {k[2:]: v for k, v in globals().items() if k.startswith("s_")}

def folder(k, p):
    return f"{k:02d}_{SERIES[p['series']][0].replace(' ', '_').replace('?', '')}_{p['slug']}"

def main():
    jobs = []
    for k, p in enumerate(POSTS, 1):
        n = len(p["slides"])
        for i, s in enumerate(p["slides"], 1):
            html = page(p["series"], T[s["t"]](s, i, n), i, n)
            hp = os.path.join(HTML, f"{k:02d}_{i}.html"); open(hp, "w").write(html)
            out = os.path.join(ROOT, "Posts", folder(k, p), f"Slide_{i}_of_{n}.png" if n > 1 else "Post.png")
            jobs.append({"n": len(jobs) + 1, "post": k, "html": hp, "png": out})
    json.dump(jobs, open(os.path.join(SRC, "jobs.json"), "w"), indent=1)
    print(len(POSTS), "posts,", len(jobs), "images")

if __name__ == "__main__":
    main()
