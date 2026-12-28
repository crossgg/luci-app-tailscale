"""Extract <%:...%> msgids from LuCI Lua templates and _()/translate() from Lua sources."""
import re
import sys
from pathlib import Path

root = Path(sys.argv[1] if len(sys.argv) > 1 else ".")

ids = []
seen = set()
for p in sorted(root.rglob("*")):
    if p.suffix == ".htm":
        txt = p.read_text(encoding="utf-8")
        for m in re.finditer(r"<%:(.*?)%>", txt, re.S):
            k = m.group(1).strip()
            if k not in seen:
                seen.add(k)
                ids.append(k)
    elif p.suffix == ".lua":
        txt = p.read_text(encoding="utf-8")
        for pat in (r'_\(\s*"((?:[^"\\]|\\.)*)"\s*\)',
                    r'translate\s*\(\s*"((?:[^"\\]|\\.)*)"'):
            for m in re.finditer(pat, txt):
                k = m.group(1)
                if k not in seen:
                    seen.add(k)
                    ids.append(k)

for k in ids:
    print(k)
print("----", len(ids), "msgids", file=sys.stderr)
