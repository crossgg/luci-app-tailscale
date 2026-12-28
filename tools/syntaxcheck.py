"""Syntax-check the controller Lua and the Lua blocks embedded in .htm templates.

Uses lupa (Lua 5.5) only as a parser; the target runtime is Lua 5.1, so only
syntax is validated here.
"""
import re
import sys
from pathlib import Path

from lupa import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)
LOAD = lua.eval("function(src, name) local f, e = load(src, name); return e end")

ROOT = Path(__file__).resolve().parent.parent
PKG = ROOT / "luci-app-tailscale-lua"

bad = 0

# LuCI's C template parser chokes on CRLF line endings ("unfinished string"),
# so make sure no shipped file contains a carriage return.
for p in sorted(PKG.rglob("*")):
    if p.is_file() and b"\r" in p.read_bytes():
        bad += 1
        print(f"CRLF line endings: {p}")

for p in sorted(PKG.rglob("*.lua")):
    err = LOAD(p.read_text(encoding="utf-8"), str(p))
    if err:
        bad += 1
        print(f"SYNTAX ERROR {p}: {err}")

for p in sorted(PKG.rglob("*.htm")):
    txt = p.read_text(encoding="utf-8")
    # rough template tokenizer: <%...%>, <%=...%>, <%:...%>, <%+name%>
    for m in re.finditer(r"<%(=?)([^%].*?)%>", txt, re.S):
        kind, code = m.group(1), m.group(2)
        if code.startswith(":") or code.startswith("+") or code.startswith("#"):
            continue
        if kind == "=":
            code = "return (" + code + ")"
        err = LOAD(code, f"{p}:{txt[:m.start()].count(chr(10)) + 1}")
        if err:
            bad += 1
            print(f"SYNTAX ERROR {p}:{txt[:m.start()].count(chr(10)) + 1}: {err}")

print("errors:", bad)
sys.exit(1 if bad else 0)
