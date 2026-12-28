"""Extract <script> blocks from the view templates and run `node --check` on them.

Template tokens are substituted with a placeholder literal so the JS can be parsed
outside of LuCI.
"""
import re
import subprocess
import sys
import tempfile
from pathlib import Path

PKG = Path(__file__).resolve().parent.parent / "luci-app-tailscale-lua"
bad = 0

for p in sorted(PKG.rglob("*.htm")):
    txt = p.read_text(encoding="utf-8")
    for i, m in enumerate(re.finditer(r"<script[^>]*>(.*?)</script>", txt, re.S)):
        js = m.group(1)
        js = re.sub(r"<%.*?%>", "PLACEHOLDER", js, flags=re.S)
        with tempfile.NamedTemporaryFile("w", suffix=".js", delete=False, encoding="utf-8") as fh:
            fh.write(js)
            name = fh.name
        r = subprocess.run(["node", "--check", name], capture_output=True, text=True, shell=False)
        if r.returncode != 0:
            bad += 1
            print(f"JS SYNTAX ERROR {p} block #{i}: {r.stderr.strip()[:500]}")
        Path(name).unlink()

print("js errors:", bad)
sys.exit(1 if bad else 0)
