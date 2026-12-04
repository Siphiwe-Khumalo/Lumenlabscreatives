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
 ("light text.primary/bg.canvas","#111820","#F4F6F8",4.5),
 ("light text.secondary/bg.surface","#56616B","#FFFFFF",4.5),
 ("light text.secondary/bg.canvas","#56616B","#F4F6F8",4.5),
 ("light accent/bg.surface (links)","#0B7470","#FFFFFF",4.5),
 ("light on.accent/accent","#FFFFFF","#0B7470",4.5),
 ("light on.bubble.out/bubble.out","#FFFFFF","#0B7470",4.5),
 ("light danger/bg.surface","#B3261E","#FFFFFF",4.5),
 ("light warning/bg.surface","#8A5A00","#FFFFFF",4.5),
 ("light success/bg.surface","#1E7A3C","#FFFFFF",4.5),
 ("dark text.primary/bg.canvas","#E9EEF2","#0B0F14",4.5),
 ("dark text.secondary/bg.surface","#9AA6B1","#151B22",4.5),
 ("dark accent/bg.surface","#5CC8BE","#151B22",4.5),
 ("dark on.accent/accent","#06201E","#5CC8BE",4.5),
 ("dark on.bubble.out/bubble.out","#EAF6F5","#1F5C58",4.5),
 ("dark text.primary/bubble.in","#E9EEF2","#1E262F",4.5),
 ("dark danger/bg.surface","#FF8A80","#151B22",4.5),
 ("dark warning/bg.surface","#F2C46D","#151B22",4.5),
 ("dark success/bg.surface","#7FD69A","#151B22",4.5),
]
fail=0
for label,fg,bg,m in PAIRS:
    r=ratio(fg,bg); ok=r>=m; fail+=not ok
    print(f"{'PASS' if ok else 'FAIL'} {r:5.2f}:1 (min {m}) {label}")
sys.exit(1 if fail else 0)
