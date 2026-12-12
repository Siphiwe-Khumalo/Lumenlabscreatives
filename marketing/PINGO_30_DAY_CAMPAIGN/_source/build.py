"""Generate one HTML file per post (html/NN.html) plus jobs.json for render.cjs.

Run:  python3 build.py && NODE_PATH=$(npm root -g) node render.cjs
"""
import json, os, html as H
from datetime import date
from posts import POSTS

SRC = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(SRC)
OUT_HTML = os.path.join(SRC, "html")
os.makedirs(OUT_HTML, exist_ok=True)

PAL = {  # bg, fg, accent (em), card, muted
    "blue":   ("#2F6690", "#FFFFFF", "#F2C46D", "#FFFFFF", "rgba(255,255,255,.78)"),
    "canvas": ("#F3F5FA", "#1C2240", "#2F6690", "#FFFFFF", "rgba(28,34,64,.66)"),
    "sun":    ("#F2C46D", "#1B1C1E", "#1F4E73", "#FFFFFF", "rgba(27,28,30,.72)"),
    "ink":    ("#1B1C1E", "#FFFFFF", "#F2C46D", "#2A2B2F", "rgba(255,255,255,.74)"),
    "navy":   ("#1C2240", "#FFFFFF", "#9CC4E4", "#FFFFFF", "rgba(255,255,255,.74)"),
    "mint":   ("#BFEBD6", "#10302A", "#0B7470", "#FFFFFF", "rgba(16,48,42,.72)"),
    "pink":   ("#F7C6D4", "#1B1C1E", "#C42A1E", "#FFFFFF", "rgba(27,28,30,.70)"),
    "cream":  ("#FFF6E6", "#1B1C1E", "#B4581A", "#FFFFFF", "rgba(27,28,30,.68)"),
    "sky":    ("#9CC4E4", "#1C2240", "#9A3A12", "#FFFFFF", "rgba(28,34,64,.74)"),
    "coral":  ("#FF6B4A", "#1B1C1E", "#FFF6E6", "#FFF6E6", "rgba(27,28,30,.78)"),
    "lime":   ("#D8F26B", "#1B1C1E", "#0B7470", "#FFFFFF", "rgba(27,28,30,.72)"),
    "teal":   ("#0B7470", "#FFFFFF", "#F2C46D", "#FFFFFF", "rgba(255,255,255,.78)"),
    "red":    ("#C8322A", "#FFFFFF", "#F2C46D", "#FFFFFF", "rgba(255,255,255,.80)"),
}

def f(p):  # file url
    return "file://" + p

ICON = f(os.path.join(SRC, "icon.png"))
def photo(n): return f(os.path.join(SRC, "photos", n + ".jpg"))
def screen(n): return f(os.path.join(SRC, "screens", n + ".png"))
def e(s): return H.escape(s, quote=True)
def rich(s): return s  # copy fields may hold <em>/<br>; authored by us

CSS = r"""
@page{size:1080px 1920px;margin:0}
*{box-sizing:border-box;margin:0;padding:0}
html,body{width:1080px;height:1920px;overflow:hidden}
body{font-family:'Inter',sans-serif;background:var(--bg);color:var(--fg);-webkit-font-smoothing:antialiased}
.poster{position:relative;width:1080px;height:1920px;overflow:hidden;background:var(--bg)}
/* safe area: y 170..1470, x 84..936 */
.safe{position:absolute;left:84px;right:144px;top:168px;bottom:528px;display:flex;flex-direction:column}
.lock{display:flex;align-items:center;gap:14px;height:64px;flex:none}
.lock img{width:58px;height:58px;border-radius:16px}
.lock b{font:900 42px/1 'Inter Display';letter-spacing:-1px}
.lock .k{margin-left:auto;font:600 20px/1.2 'JetBrains Mono',monospace;letter-spacing:2px;text-transform:uppercase;text-align:right;max-width:520px;opacity:.9}
.kick{font:600 22px/1.3 'JetBrains Mono',monospace;letter-spacing:3px;text-transform:uppercase;color:var(--muted)}
h1,.h{font-family:'Inter Display';font-weight:900;letter-spacing:-2.5px;line-height:.98}
em{font-style:normal;color:var(--acc)}
.serif{font-family:'Bitstream Charter',Georgia,serif;font-weight:700;letter-spacing:-1px}
.serif em{font-style:italic}
.sub{font-size:33px;line-height:1.36;color:var(--muted);font-weight:500}
.sign{position:absolute;left:84px;right:144px;top:1428px;display:flex;align-items:center;gap:12px;font:600 21px/1 'JetBrains Mono',monospace;letter-spacing:1.5px;color:var(--muted)}
.sign i{flex:1;height:2px;background:currentColor;opacity:.35}
.grow{flex:1;min-height:0}
.card{background:var(--card);color:#1B1C1E;border-radius:36px}
.stamp{position:absolute;left:70px;top:1530px;font:900 250px/1 'Inter Display';letter-spacing:-10px;color:var(--fg);opacity:.07;white-space:nowrap}
/* chat */
.chat{border-radius:40px;overflow:hidden;background:#F6F8FB;box-shadow:0 30px 60px rgba(0,0,0,.18);color:#1B1C1E}
.chat .top{display:flex;align-items:center;gap:18px;padding:22px 28px;background:#fff;border-bottom:1px solid #E6E9F0}
.chat .av{width:64px;height:64px;border-radius:50%;background:#2F6690;color:#fff;display:grid;place-items:center;font:800 30px 'Inter Display'}
.chat .nm{font:800 30px/1.1 'Inter Display'}.chat .mt{font-size:21px;color:#0B7470;margin-top:4px}
.chat .body{padding:22px 26px 26px;display:flex;flex-direction:column;gap:12px}
.b{max-width:78%;padding:16px 22px;border-radius:26px;font-size:28px;line-height:1.3}
.b.in{background:#fff;align-self:flex-start;border-bottom-left-radius:8px;box-shadow:0 1px 2px rgba(0,0,0,.06)}
.b.me{background:#2F6690;color:#fff;align-self:flex-end;border-bottom-right-radius:8px}
.b .who{display:block;font:700 21px/1.2 'Inter';color:#B4581A;margin-bottom:4px}
.b .fw{display:block;font-size:20px;color:#7A8090;font-style:italic;margin-bottom:4px}
.sep{align-self:center;font:600 19px 'JetBrains Mono';color:#6B7283;background:#E9EDF4;padding:6px 16px;border-radius:20px}
.voice{display:flex;align-items:center;gap:16px;width:62%;padding:14px 20px}
.voice .pl{width:46px;height:46px;border-radius:50%;background:#2F6690;color:#fff;display:grid;place-items:center;font-size:20px;flex:none}
.voice .wv{flex:1;height:30px;background:repeating-linear-gradient(90deg,#9CC4E4 0 5px,transparent 5px 10px);mask:linear-gradient(#000,#000);border-radius:4px}
.voice .d{font:600 21px 'JetBrains Mono';color:#6B7283}
/* phone */
.phone{width:500px;height:1024px;border-radius:66px;background:#111;padding:12px;box-shadow:0 40px 80px rgba(0,0,0,.28);flex:none}
.phone img{width:100%;height:100%;border-radius:54px;object-fit:cover;object-position:top;display:block}
.chip{display:inline-flex;align-items:center;gap:10px;padding:14px 22px;border-radius:999px;border:2.5px solid currentColor;font:700 25px/1 'Inter';margin:0 0 14px}
/* list */
.li{display:flex;gap:26px;padding:26px 0;border-top:2px solid color-mix(in srgb,var(--fg) 18%,transparent)}
.li .n{font:900 54px/1 'Inter Display';color:var(--acc);width:62px;flex:none}
.li b{display:block;font:800 36px/1.15 'Inter Display';letter-spacing:-.5px}
.li span{display:block;font-size:27px;line-height:1.35;color:var(--muted);margin-top:6px}
/* photo */
.ph{position:absolute;inset:0;background-size:cover}
.scrim{position:absolute;inset:0;background:linear-gradient(180deg,rgba(0,0,0,.55) 0,rgba(0,0,0,.05) 26%,rgba(0,0,0,.05) 40%,rgba(0,0,0,.78) 70%,rgba(0,0,0,.86) 100%)}
/* poll */
.poll{padding:34px;display:flex;flex-direction:column;gap:18px}
.opt{display:flex;align-items:center;gap:20px;padding:24px 26px;border-radius:24px;background:#F1F4F9;font:700 31px/1.2 'Inter'}
.opt i{width:36px;height:36px;border-radius:50%;border:3.5px solid #2F6690;flex:none}
.poll .ph2{display:flex;justify-content:space-between;font:600 21px 'JetBrains Mono';color:#6B7283;letter-spacing:1px}
/* notif */
.nt{display:flex;gap:18px;align-items:flex-start;padding:22px 24px;border-radius:30px;background:rgba(255,255,255,.18);border:1px solid rgba(255,255,255,.28);backdrop-filter:blur(24px);color:#fff}
.nt .ic{width:58px;height:58px;border-radius:15px;background:#fff;flex:none;overflow:hidden}
.nt .ic img{width:100%;height:100%}
.nt b{font:700 25px 'Inter'}.nt small{font-size:20px;opacity:.7;margin-left:10px}
.nt p{font-size:27px;line-height:1.3;margin-top:4px}
/* stat */
.big{font-family:'Inter Display';font-weight:900;letter-spacing:-12px;line-height:.82}
/* grid */
.cells{display:grid;grid-template-columns:1fr 1fr;gap:20px}
.cell{padding:26px;border-radius:30px;background:var(--card);color:#1B1C1E}
.cell .em{font-size:52px}.cell b{display:block;font:800 31px/1.15 'Inter Display';margin:12px 0 6px}.cell span{font-size:24px;line-height:1.3;color:#555B66}
/* tier */
.tr{display:flex;align-items:stretch;border-radius:22px;overflow:hidden;background:#fff;color:#1B1C1E;min-height:132px}
.tr .L{width:132px;display:grid;place-items:center;font:900 70px 'Inter Display';color:#1B1C1E;flex:none}
.tr .I{display:flex;align-items:center;padding:20px 28px;font:700 31px/1.3 'Inter'}
/* receipt/ticket */
.mono{font-family:'Courier 10 Pitch','Courier New',monospace}
"""

FIT_JS = r"""
<script>
document.fonts.ready.then(()=>{
  for(const el of document.querySelectorAll('[data-fit]')){
    const max=+el.dataset.fit, min=+(el.dataset.min||30), w=el.parentElement.clientWidth;
    const maxH=+(el.dataset.h||99999);
    let s=max; el.style.fontSize=s+'px'; el.style.whiteSpace=el.dataset.nowrap?'nowrap':'';
    while(s>min && (el.scrollWidth>w+1 || el.offsetHeight>maxH)){s-=2; el.style.fontSize=s+'px';}
  }
  document.body.dataset.ready='1';
});
</script>"""

def page(p, inner, sign=True, extra_css="", signtext="CHAT BY @USERNAME"):
    bg, fg, acc, card, muted = PAL[p["pal"]]
    signoff = ""
    if sign:
        signoff = f'<div class="sign"><span>PINGO</span><i></i><span>{e(signtext)}</span></div>'
    from datetime import date as _d
    d=_d.fromisoformat(p["date"]); stamp=f'<div class="stamp">{d.day:02d} {"DEC" if d.month==12 else "JAN"}</div>' if p["layout"] not in ("photo","notif") else ""
    return f"""<!DOCTYPE html><html><head><meta charset="utf-8"><style>{CSS}
:root{{--bg:{bg};--fg:{fg};--acc:{acc};--card:{card};--muted:{muted}}}{extra_css}</style></head>
<body><div class="poster">{stamp}{inner}{signoff}</div>{FIT_JS}</body></html>"""

def lock(kicker=""):
    k = f'<span class="k">{e(kicker)}</span>' if kicker else ""
    return f'<div class="lock"><img src="{ICON}"><b>pingo</b>{k}</div>'

# ── layouts ───────────────────────────────────────────────────────────────────────────
def L_chat(p):
    rows = []
    for kind, txt in p["msgs"]:
        if kind == "sep":
            rows.append(f'<div class="sep">{e(txt)}</div>')
        elif kind == "voice":
            rows.append(f'<div class="b in voice"><span class="pl">▶</span><span class="wv"></span><span class="d">{e(txt)}</span></div>')
        else:
            side, _, who = kind.partition(":")
            fw, body = ("", txt)
            if "|" in txt:
                fw, body = txt.split("|", 1)
                fw = f'<span class="fw">{e(fw)}</span>'
            w = f'<span class="who">{e(who)}</span>' if who else ""
            rows.append(f'<div class="b {side}">{w}{fw}{e(body)}</div>')
    initial = p["chat_title"][0]
    inner = f"""<div class="safe">{lock()}
      <div class="kick" style="margin-top:46px">{e(p['kicker'])}</div>
      <h1 data-fit="92" data-min="56" data-h="250" style="margin-top:16px">{rich(p['title'])}</h1>
      <div class="chat" style="margin-top:38px"><div class="top"><div class="av">{e(initial)}</div><div><div class="nm">{e(p['chat_title'])}</div><div class="mt">{e(p['chat_meta'])}</div></div></div>
      <div class="body">{''.join(rows)}</div></div>
      <div class="grow"></div><div class="sub" style="font-weight:700;color:var(--fg)">{e(p['foot'])}</div></div>"""
    return page(p, inner)

def L_phone(p):
    pts = "".join(f'<div class="chip">{e(x)}</div><br>' for x in p.get("points", []))
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <h1 data-fit="84" data-min="56" data-h="190" style="margin-top:40px">{rich(p['headline'])}</h1>
      <div style="display:flex;gap:40px;margin-top:34px;align-items:flex-start">
        <div class="phone" style="height:984px;width:480px"><img src="{screen(p['screen'])}"></div>
        <div style="padding-top:20px"><div class="sub" style="font-size:30px">{e(p['sub'])}</div><div style="margin-top:34px">{pts}</div></div>
      </div></div>"""
    return page(p, inner, signtext="FREE ON ANDROID & IPHONE")

def L_list(p):
    items = "".join(f'<div class="li"><div class="n">{i+1}</div><div><b>{e(a)}</b><span>{e(b)}</span></div></div>' for i, (a, b) in enumerate(p["items"]))
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <h1 data-fit="96" data-min="58" data-h="220" style="margin-top:50px;margin-bottom:34px">{rich(p['title'])}</h1>
      {items}<div class="grow"></div>
      <div class="sub" style="font-weight:700;color:var(--fg)">{e(p['foot'])}</div></div>"""
    return page(p, inner)

def L_bigtype(p):
    inner = f"""<div class="safe">{lock()}
      <div class="grow"></div>
      <div class="kick">{e(p['kicker'])}</div>
      <h1 data-fit="140" data-min="70" data-h="640" style="margin:26px 0 40px">{rich(p['big'])}</h1>
      <div class="sub" style="max-width:820px">{e(p['sub'])}</div>
      <div class="grow"></div></div>"""
    return page(p, inner)

def L_photo(p):
    inner = f"""<div class="ph" style="background-image:url('{photo(p['photo'])}');background-position:{p.get('pos','50% 50%')}"></div><div class="scrim"></div>
      <div class="safe" style="color:#fff">{lock()}
      <div class="kick" style="color:rgba(255,255,255,.9);margin-top:28px">{e(p['kicker'])}</div>
      <div class="grow"></div>
      <h1 class="serif" data-fit="104" data-min="60" data-h="400" style="line-height:1.02;letter-spacing:-2px">{rich(p['headline'])}</h1>
      <div class="sub" style="color:rgba(255,255,255,.88);margin-top:26px">{e(p['sub'])}</div></div>"""
    css = "em{color:#F2C46D}.sign{color:rgba(255,255,255,.8)}"
    return page(p, inner, extra_css=css)

def L_poll(p):
    opts = "".join(f'<div class="opt"><i></i>{e(o)}</div>' for o in p["options"])
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <h1 data-fit="100" data-min="60" data-h="300" style="margin-top:60px">{rich(p['question'])}</h1>
      <div class="card poll" style="margin-top:46px;box-shadow:0 24px 50px rgba(0,0,0,.14)">
        <div class="ph2"><span>📊 POLL</span><span>TAP TO VOTE</span></div>{opts}</div>
      <div class="grow"></div><div class="sub" style="font-weight:700;color:var(--fg)">{e(p['sub'])}</div></div>"""
    return page(p, inner)

def L_notif(p):
    ns = "".join(f'<div class="nt"><div class="ic"><img src="{ICON}"></div><div style="flex:1"><b>{e(who)}</b><small>{["now","2m ago","5m ago","6m ago"][i]}</small><p>{e(msg)}</p></div></div>' for i, (_, who, msg) in enumerate(p["notes"]))
    inner = f"""<div class="ph" style="background-image:url('{photo("jhb_night")}');background-position:50% 50%;filter:saturate(.9)"></div>
      <div style="position:absolute;inset:0;background:rgba(10,14,30,.55)"></div>
      <div class="safe" style="color:#fff">
      <div style="text-align:center;margin-top:4px"><div style="font:600 28px 'Inter'">{e(p['date_label'])}</div>
      <div style="font:700 180px/1 'Inter Display';letter-spacing:-6px;margin-top:6px">{e(p['time'])}</div></div>
      <div style="display:flex;flex-direction:column;gap:14px;margin-top:40px">{ns}</div>
      <div class="grow"></div>
      <h1 data-fit="70" data-min="48" data-h="250" style="letter-spacing:-1.5px">{rich(p['headline'])}</h1></div>"""
    return page(p, inner, extra_css=".sign{color:rgba(255,255,255,.8)}")

def L_mosaic(p):
    ph = p["photos"]
    tiles = "".join(f'<div style="background:url(\'{photo(n)}\') center/cover;border-radius:30px"></div>' for n in ph)
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <h1 data-fit="100" data-min="60" data-h="230" style="margin-top:44px">{rich(p['headline'])}</h1>
      <div style="display:grid;grid-template-columns:1.15fr .85fr;grid-template-rows:330px 330px;gap:16px;margin-top:36px">{tiles}</div>
      <div class="grow"></div><div class="sub">{e(p['sub'])}</div></div>"""
    return page(p, inner)

def L_split(p):
    def half(t, bg, fg):
        name, quote, lst = t
        lis = "".join(f'<div style="font-size:29px;line-height:1.35;margin-top:10px">— {e(x)}</div>' for x in lst)
        return f'<div style="background:{bg};color:{fg};border-radius:34px;padding:32px 36px"><div class="kick" style="color:inherit;opacity:.75">{e(name)}</div><div class="h" style="font-size:58px;margin:14px 0 10px;letter-spacing:-1.5px">{e(quote)}</div>{lis}</div>'
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <div style="display:flex;flex-direction:column;gap:22px;margin-top:50px">
      {half(p['left'], '#F2C46D', '#1B1C1E')}
      <div style="text-align:center;font:900 44px 'Inter Display';color:var(--fg)">↓ 3 weeks later ↓</div>
      {half(p['right'], '#1C2240', '#FFFFFF')}</div></div>"""
    return page(p, inner)

def L_stat(p):
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <div class="grow"></div>
      <div class="big" data-fit="520" data-min="160" data-nowrap="1" style="color:var(--acc)">{e(p['big'])}</div>
      <div class="h" style="font-size:66px;letter-spacing:-1.5px;margin-top:24px">{e(p['label'])}</div>
      <div class="sub" style="margin-top:28px;max-width:820px">{e(p['sub'])}</div>
      <div class="grow"></div></div>"""
    css = {"blue": "em,.big{color:#F2C46D!important}", "coral": ".big{color:#FFF6E6!important}", "pink": ".big{color:#C42A1E!important}", "sky": ".big{color:#1C2240!important}"}.get(p["pal"], "")
    return page(p, inner, extra_css=css)

def L_grid(p):
    cells = "".join(f'<div class="cell"><div class="em">{em_}</div><b>{e(a)}</b><span>{e(b)}</span></div>' for em_, a, b in p["cells"])
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <h1 data-fit="92" data-min="58" data-h="200" style="margin-top:44px;margin-bottom:34px">{rich(p['title'])}</h1>
      <div class="cells">{cells}</div></div>"""
    return page(p, inner, extra_css=".cell{box-shadow:0 10px 24px rgba(0,0,0,.07)}")

def L_tier(p):
    col = {"S": "#FF6B4A", "A": "#F2C46D", "B": "#7FD69A", "C": "#9CC4E4"}
    rows = "".join(f'<div class="tr"><div class="L" style="background:{col[t]}">{t}</div><div class="I">{e(x)}</div></div>' for t, x in p["tiers"])
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <h1 data-fit="100" data-min="60" data-h="220" style="margin-top:50px;margin-bottom:40px">{rich(p['title'])}</h1>
      <div style="display:flex;flex-direction:column;gap:16px;background:#1B1C1E;padding:16px;border-radius:32px">{rows}</div>
      <div class="grow"></div><div class="sub" style="font-weight:700;color:var(--fg)">{e(p['sub'])}</div></div>"""
    return page(p, inner)

def L_countdown(p):
    digits = "".join(f'<span style="display:inline-grid;place-items:center;width:120px;height:160px;background:#2A3156;border-radius:18px;margin:0 6px;font:800 110px \'JetBrains Mono\';color:#fff">{d}</span>' if d != ":" else '<span style="font:800 90px \'JetBrains Mono\';color:#9CC4E4">:</span>' for d in "23:59:59")
    inner = f"""<div class="safe">{lock(p['kicker'])}
      <div class="grow"></div>
      <div style="text-align:center;white-space:nowrap;transform:scale(.86);transform-origin:center">{digits}</div>
      <div class="big" style="font-size:330px;text-align:center;color:#F2C46D;margin-top:30px">{e(p['big'])}</div>
      <div class="sub" style="text-align:center;margin-top:34px">{e(p['sub'])}</div>
      <div class="grow"></div></div>"""
    return page(p, inner)

def L_calendar(p):
    inner = f"""<div class="safe">{lock()}
      <div class="grow"></div>
      <div style="margin:0 auto;width:600px;border-radius:40px;overflow:hidden;background:#fff;box-shadow:0 30px 60px rgba(0,0,0,.15);transform:rotate(-3deg)">
        <div style="background:#E2382B;color:#fff;text-align:center;font:800 48px/1 'Inter Display';letter-spacing:8px;padding:34px 0">{e(p['month'])}</div>
        <div style="text-align:center;font:900 330px/1 'Inter Display';letter-spacing:-14px;color:#1B1C1E;padding:30px 0 0">{e(p['number'])}</div>
        <div style="text-align:center;font:600 26px 'JetBrains Mono';letter-spacing:4px;color:#6B7283;padding:10px 0 40px">{e(p['sub_line'])}</div></div>
      <h1 data-fit="88" data-min="56" data-h="260" style="margin-top:80px;text-align:center">{rich(p['headline'])}</h1>
      <div class="grow"></div></div>"""
    return page(p, inner, extra_css="em{color:#E2382B}")

def L_ticket(p):
    inner = f"""<div class="safe">{lock()}
      <h1 data-fit="96" data-min="58" data-h="240" style="margin-top:56px">{rich(p['headline'])}</h1>
      <div style="margin-top:56px;position:relative;background:#FFF6E6;color:#1B1C1E;border-radius:28px;display:flex;box-shadow:0 26px 50px rgba(0,0,0,.16);transform:rotate(-2deg)">
        <div style="flex:1;padding:40px 40px 36px;border-right:4px dashed #1B1C1E33">
          <div class="mono" style="font-size:26px;letter-spacing:6px;color:#B4581A">ADMIT ONE CREW</div>
          <div class="h" style="font-size:78px;letter-spacing:-2px;margin:14px 0">pingo</div>
          <div class="mono" style="font-size:28px">ADMIT: {e(p['admit']).upper()}</div>
          <div class="mono" style="font-size:24px;margin-top:10px;color:#555">PRICE: FREE · SEAT: ANY</div></div>
        <div style="width:190px;display:grid;place-items:center;padding:20px">
          <div class="mono" style="writing-mode:vertical-rl;font-size:30px;letter-spacing:6px">Nº 2027-0109</div></div>
        <span style="position:absolute;top:-22px;right:168px;width:44px;height:44px;border-radius:50%;background:var(--bg)"></span>
        <span style="position:absolute;bottom:-22px;right:168px;width:44px;height:44px;border-radius:50%;background:var(--bg)"></span></div>
      <div class="sub" style="margin-top:70px;font-weight:700;color:var(--fg)">{e(p['sub'])}</div>
      <div class="mono" style="font-size:30px;margin-top:16px">pingo-uk23.onrender.com/download</div></div>"""
    return page(p, inner)

def L_cta(p):
    steps = "".join(f'<div style="display:flex;align-items:center;gap:26px;padding:26px 0;border-top:2px solid rgba(255,255,255,.25)"><span style="font:900 64px/1 \'Inter Display\';color:#F2C46D;width:60px">{i+1}</span><span style="font:800 44px \'Inter Display\';letter-spacing:-1px">{e(s)}</span></div>' for i, s in enumerate(p["steps"]))
    inner = f"""<div class="safe">{lock("FREE · ANDROID & IPHONE")}
      <img src="{ICON}" style="width:190px;height:190px;border-radius:48px;margin-top:70px;box-shadow:0 24px 50px rgba(0,0,0,.25)">
      <h1 data-fit="104" data-min="60" data-h="240" style="margin-top:44px;margin-bottom:40px">{rich(p['headline'])}</h1>
      {steps}<div class="grow"></div>
      <div style="background:#fff;color:#1C2240;border-radius:26px;padding:26px 30px;font:700 33px 'JetBrains Mono';text-align:center">pingo-uk23.onrender.com/download</div></div>"""
    return page(p, inner, sign=False)

LAYOUTS = {k[2:]: v for k, v in globals().items() if k.startswith("L_")}

def target(p):
    d = date.fromisoformat(p["date"])
    month = "December_2026" if d.month == 12 else "January_2027"
    mname = "December" if d.month == 12 else "January"
    return os.path.join(ROOT, month, f"{d.day:02d}_{mname}", p["post"] + ".png")

def main():
    jobs = []
    for i, p in enumerate(POSTS, 1):
        p["n"] = i
        h = LAYOUTS[p["layout"]](p)
        hp = os.path.join(OUT_HTML, f"{i:02d}.html")
        open(hp, "w").write(h)
        jobs.append({"n": i, "html": hp, "png": target(p)})
    json.dump(jobs, open(os.path.join(SRC, "jobs.json"), "w"), indent=1)
    print(len(jobs), "html files")

if __name__ == "__main__":
    main()
