"""Run the controller's index() against a stubbed dispatcher to see what it registers.

Only index() is exercised. Stubs live in Lua, so the module body's requires resolve
to empty tables; `module()` is stubbed out.
"""
from pathlib import Path
from lupa import LuaRuntime

lua = LuaRuntime(unpack_returned_tuples=True)

CTRL = Path(__file__).resolve().parent.parent / "luci-app-tailscale-lua/root/usr/lib/lua/luci/controller/tailscale.lua"

lua.execute(
    """
    registered = {}
    module = function() end
    function entry(path, target, title, order)
        registered[#registered+1] = {path=path, target=target, title=title, order=order}
        return {}
    end
    function firstchild() return {type="firstchild", target=function() end} end
    function template(name) return {type="template", view=name, target=function() end} end
    function call(name) return {type="call", name=name, target=function() end} end
    package.loaded["luci.http"] = {}
    package.loaded["luci.jsonc"] = {}
    package.loaded["luci.model.uci"] = {}
    package.loaded["luci.sys"] = {}
    package.loaded["nixio.fs"] = {}
    package.loaded["luci.dispatcher"] = {}
    """
)

src = CTRL.read_text(encoding="utf-8")
lua.execute(src)

idx = lua.globals().index
assert idx is not None, "index() is not global after module() -> index missing!"

idx()

reg = lua.globals().registered
print(lua.eval("function() for i,v in ipairs(registered) do print(i, table.concat(v.path, '/'), tostring(v.title), v.order, type(v.target), v.target.type) end end")()) 
