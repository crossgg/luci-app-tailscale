-- Router-side diagnostic: dump what LuCI 21.02's dispatcher tree really contains
-- under admin/vpn.  Run with:  lua /tmp/ts_diag.lua
--
-- Some controller index() functions read luci.http (formvalue/getenv), so the
-- http context has to exist before createtree() runs, exactly like a CGI call.

local ltn12 = require "luci.ltn12"
local http = require "luci.http"

http.context.request = http.Request(
	{
		QUERY_STRING = "",
		REQUEST_METHOD = "GET",
		SCRIPT_NAME = "/cgi-bin/luci",
		PATH_INFO = "/admin",
		REQUEST_URI = "/cgi-bin/luci/admin",
		HTTP_HOST = "127.0.0.1",
		REMOTE_ADDR = "127.0.0.1"
	},
	ltn12.source.string(""),
	function() return true end
)

local d = require "luci.dispatcher"
d.context.path = {}
d.context.request = { "admin" }

local ok, err = pcall(function()
	local t = d.createtree()

	local function find(...)
		local cur = t
		for _, k in ipairs({...}) do
			cur = cur and cur.nodes and cur.nodes[k]
		end
		return cur
	end

	local admin = find("admin")
	print("admin node :", admin and admin.title)

	local vpn = find("admin", "vpn")
	print("vpn node   :", vpn and vpn.title)
	if vpn then
		for k, c in pairs(vpn.nodes or {}) do
			print(string.format("  %-16s title=%-16s target=%-8s hidden=%s visible=%s",
				tostring(k), tostring(c.title), type(c.target),
				tostring(c.hidden), tostring(d.node_visible(c))))
		end
	end

	local ts = find("admin", "vpn", "tailscale")
	print("tailscale  :", ts and ts.title, "visible=" .. tostring(ts and d.node_visible(ts)))
	if ts then
		for k, c in pairs(ts.nodes or {}) do
			print(string.format("    %-16s title=%-16s target=%-8s",
				tostring(k), tostring(c.title), type(c.target)))
		end
	end
end)

if not ok then
	print("ERROR: " .. tostring(err))
end
