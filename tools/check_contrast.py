#!/usr/bin/env python3
"""WCAG 2.x contrast check for the colour pairs proposed in docs/UI_DESIGN_SYSTEM.md."""
import sys
def lum(h):
    c=[int(h[i:i+2],16)/255 for i in (1,3,5)]
    c=[x/12.92 if x<=0.03928 else ((x+0.055)/1.055)**2.4 for x in c]
    return 0.2126*c[0]+0.7152*c[1]+0.0722*c[2]
def ratio(a,b):
    la,lb=sorted((lum(a),lum(b)),reverse=True); return (la+0.05)/(lb+0.05)
# (label, foreground, background, minimum)
PAIRS=[
 ("light text.primary/canvas","#1B1C1E","#F4F4F2",4.5),
 ("light text.secondary/surface","#5E6166","#FFFFFF",4.5),
 ("light text.secondary/canvas","#5E6166","#F4F4F2",4.5),
 ("light danger/surface","#B3261E","#FFFFFF",4.5),
 ("light warning/surface","#8A5A00","#FFFFFF",4.5),
 ("light success/surface","#1E7A3C","#FFFFFF",4.5),
 ("dark text.primary/canvas","#ECEDEF","#111214",4.5),
 ("dark text.secondary/surface","#A2A6AD","#1B1D20",4.5),
 ("dark text.primary/bubble.in","#ECEDEF","#25282C",4.5),
 ("dark danger/surface","#FF8A80","#1B1D20",4.5),
 ("dark warning/surface","#F2C46D","#1B1D20",4.5),
 ("dark success/surface","#7FD69A","#1B1D20",4.5),
 ("ocean white on accent/bubble","#FFFFFF","#2F6690",4.5),
 ("ocean accent text on light surface","#2F6690","#FFFFFF",4.5),
 ("ocean dark-theme accent text on dark surface","#9CC4E4","#1B1D20",4.5),
 ("ocean on-accent (dark theme)","#0B1E2C","#9CC4E4",4.5),
 ("sage white on accent/bubble","#FFFFFF","#3F6E5B",4.5),
 ("sage accent text on light surface","#3F6E5B","#FFFFFF",4.5),
 ("sage dark-theme accent text on dark surface","#9CCBB5","#1B1D20",4.5),
 ("sage on-accent (dark theme)","#0F2119","#9CCBB5",4.5),
 ("terracotta white on accent/bubble","#FFFFFF","#A5523A",4.5),
 ("terracotta accent text on light surface","#A5523A","#FFFFFF",4.5),
 ("terracotta dark-theme accent text on dark surface","#F0A98F","#1B1D20",4.5),
 ("terracotta on-accent (dark theme)","#2B120A","#F0A98F",4.5),
 ("plum white on accent/bubble","#FFFFFF","#7A4E8C",4.5),
 ("plum accent text on light surface","#7A4E8C","#FFFFFF",4.5),
 ("plum dark-theme accent text on dark surface","#CDB0DA","#1B1D20",4.5),
 ("plum on-accent (dark theme)","#24132C","#CDB0DA",4.5),
 ("slate white on accent/bubble","#FFFFFF","#44546A",4.5),
 ("slate accent text on light surface","#44546A","#FFFFFF",4.5),
 ("slate dark-theme accent text on dark surface","#B4C0D0","#1B1D20",4.5),
 ("slate on-accent (dark theme)","#141A22","#B4C0D0",4.5),
 ("rose white on accent/bubble","#FFFFFF","#A8476B",4.5),
 ("rose accent text on light surface","#A8476B","#FFFFFF",4.5),
 ("rose dark-theme accent text on dark surface","#F0A8C2","#1B1D20",4.5),
 ("rose on-accent (dark theme)","#2C0F1B","#F0A8C2",4.5),
 ("teal white on accent/bubble","#FFFFFF","#0B7470",4.5),
 ("teal accent text on light surface","#0B7470","#FFFFFF",4.5),
 ("teal dark-theme accent text on dark surface","#5CC8BE","#1B1D20",4.5),
 ("teal on-accent (dark theme)","#06201E","#5CC8BE",4.5),
 ("graphite white on accent/bubble","#FFFFFF","#3A3A3C",4.5),
 ("graphite accent text on light surface","#3A3A3C","#FFFFFF",4.5),
 ("graphite dark-theme accent text on dark surface","#D1D1D6","#1B1D20",4.5),
 ("graphite on-accent (dark theme)","#1C1C1E","#D1D1D6",4.5),
 ("status background 2F6690 white text","#FFFFFF","#2F6690",4.5),
 ("status background 3F6E5B white text","#FFFFFF","#3F6E5B",4.5),
 ("status background A5523A white text","#FFFFFF","#A5523A",4.5),
 ("status background 7A4E8C white text","#FFFFFF","#7A4E8C",4.5),
 ("status background 44546A white text","#FFFFFF","#44546A",4.5),
 ("status background A8476B white text","#FFFFFF","#A8476B",4.5),
 ("status background 0B7470 white text","#FFFFFF","#0B7470",4.5),
 ("status background 3A3A3C white text","#FFFFFF","#3A3A3C",4.5),
 ("theme Midnight","#FFFFFF","#1F2A44",4.5),
 ("theme Forest","#FFFFFF","#2E5A43",4.5),
 ("theme Burgundy","#FFFFFF","#7A2E3A",4.5),
 ("theme Ocean","#FFFFFF","#1F5F8B",4.5),
 ("theme Charcoal","#FFFFFF","#36393F",4.5),
 ("theme Coral","#1B1C1E","#F7A48B",4.5),
 ("theme Lavender","#1B1C1E","#CDBEF2",4.5),
 ("theme Sunshine","#1B1C1E","#F6D365",4.5),
 ("theme Mint","#1B1C1E","#A8E0C6",4.5),
 ("theme Sky","#1B1C1E","#A9D4F5",4.5),
]
fail=0
for label,fg,bg,m in PAIRS:
    r=ratio(fg,bg); ok=r>=m; fail+=not ok
    print(f"{'PASS' if ok else 'FAIL'} {r:5.2f}:1 (min {m}) {label}")
sys.exit(1 if fail else 0)
