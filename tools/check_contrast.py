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
 ("light text.primary/bg.canvas","#17142B","#F4F2FA",4.5),
 ("light text.secondary/bg.surface","#625E78","#FFFFFF",4.5),
 ("light text.secondary/bg.canvas","#625E78","#F4F2FA",4.5),
 ("light accent/bg.surface (links)","#5B3FE6","#FFFFFF",4.5),
 ("light on.accent/accent","#FFFFFF","#5B3FE6",4.5),
 ("light on.bubble.out/bubble.out","#FFFFFF","#5B3FE6",4.5),
 ("light danger/bg.surface","#C62828","#FFFFFF",4.5),
 ("light warning/bg.surface","#8A5A00","#FFFFFF",4.5),
 ("light success/bg.surface","#1B7F45","#FFFFFF",4.5),
 ("dark text.primary/bg.canvas","#F1EFFA","#0E0C17",4.5),
 ("dark text.secondary/bg.surface","#A7A3BE","#1A1729",4.5),
 ("dark accent/bg.surface","#A493FF","#1A1729",4.5),
 ("dark on.accent/accent","#150F33","#A493FF",4.5),
 ("dark on.bubble.out/bubble.out","#FFFFFF","#5A45DB",4.5),
 ("dark text.primary/bubble.in","#F1EFFA","#252036",4.5),
 ("dark danger/bg.surface","#FF8A80","#1A1729",4.5),
 ("dark warning/bg.surface","#F2C46D","#1A1729",4.5),
 ("dark success/bg.surface","#6FD69A","#1A1729",4.5),
 ("hero white/hero top","#FFFFFF","#4A31D6",4.5),
 ("hero white/hero bottom","#FFFFFF","#2A1C7A",4.5),
 ("light out-bubble gradient end","#FFFFFF","#6E4FFA",4.5),
]
fail=0
for label,fg,bg,m in PAIRS:
    r=ratio(fg,bg); ok=r>=m; fail+=not ok
    print(f"{'PASS' if ok else 'FAIL'} {r:5.2f}:1 (min {m}) {label}")
sys.exit(1 if fail else 0)
