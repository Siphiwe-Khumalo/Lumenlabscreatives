#!/usr/bin/env python3
"""Checks required docs exist, relative Markdown links and #anchors resolve, and ADR/OD/R ids referenced are defined."""
import re, sys, pathlib
root = pathlib.Path(__file__).resolve().parent.parent
req = ["PRODUCT_REQUIREMENTS","SYSTEM_ARCHITECTURE","DATABASE_DESIGN","SECURITY_ARCHITECTURE","OFFLINE_SYNC",
       "UI_DESIGN_SYSTEM","API_SPECIFICATION","DEVELOPMENT_ROADMAP","ARCHITECTURAL_DECISIONS","TESTING_STRATEGY",
       "DEPLOYMENT_STRATEGY","RISK_REGISTER"]
errors = []
for r in req:
    if not (root/"docs"/f"{r}.md").exists(): errors.append(f"missing docs/{r}.md")
for f in ["README.md","CLAUDE.md"]:
    if not (root/f).exists(): errors.append(f"missing {f}")
def slug(h):
    h = h.strip().lower()
    h = re.sub(r"[^\w\- ]", "", h)
    return h.replace(" ", "-")
files = list(root.glob("*.md")) + list((root/"docs").glob("*.md"))
anchors = {p.resolve(): {slug(m) for m in re.findall(r"^#+\s+(.*)$", p.read_text(), re.M)} for p in files}
alltext = "\n".join(p.read_text() for p in files)
for p in files:
    prose = re.sub(r"```.*?```", "", p.read_text(), flags=re.S)  # ignore fenced code
    for target in re.findall(r"\]\(([^)\s]+)\)", prose):
        if target.startswith(("http", "mailto")): continue
        path, _, frag = target.partition("#")
        dest = (p.parent/path).resolve() if path else p.resolve()
        if not dest.exists(): errors.append(f"{p.name}: broken link {target}"); continue
        if frag and dest in anchors and frag not in anchors[dest]:
            errors.append(f"{p.name}: missing anchor #{frag} in {dest.name}")
adr = (root/"docs/ARCHITECTURAL_DECISIONS.md").read_text()
risk = (root/"docs/RISK_REGISTER.md").read_text()
for i in sorted(set(re.findall(r"ADR-(\d{3})", alltext))):
    if f"## ADR-{i}:" not in adr: errors.append(f"ADR-{i} referenced but not defined")
for i in sorted(set(re.findall(r"\bOD-(\d{2})\b", alltext))):
    if f"| OD-{i} |" not in adr: errors.append(f"OD-{i} referenced but not defined")
for i in sorted(set(re.findall(r"\bR-(\d{2})\b", alltext))):
    if f"| R-{i} |" not in risk: errors.append(f"R-{i} referenced but not defined")
print("\n".join(errors) if errors else f"docs: OK ({len(files)} files, links/anchors/ids consistent)")
sys.exit(1 if errors else 0)
