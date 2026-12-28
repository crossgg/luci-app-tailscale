-- luci-app-tailscale-lua -- basic daemon settings (Lua CBI, zerotier style)
--
-- Everything on this page is written to /etc/config/tailscale (section
-- "settings") where GuNanOvO's /etc/init.d/tailscale picks it up:
--   port, fw_mode, state_file, group, log_stdout, log_stderr
-- plus our own "enabled" switch, backed by the rc.d auto-start links.

local sys  = require "luci.sys"
local uci  = require "luci.model.uci"
local ctrl = require "luci.controller.tailscale"

local m, s, o

-- /etc/config/tailscale may be empty or missing (some Tailscale installs do
-- not ship it, or it was removed by a purge).  NamedSection does not render at
-- all when the section is absent, so make sure it exists before building the
-- map.  Use a separate cursor so the map's own cursor is not left loaded.
local bootstrap = uci.cursor()
if not bootstrap:get("tailscale", "settings") then
	bootstrap:section("tailscale", "settings", "settings")
	bootstrap:set("tailscale", "settings", "port", "41641")
	bootstrap:set("tailscale", "settings", "fw_mode", "iptables")
	bootstrap:set("tailscale", "settings", "state_file", "/etc/tailscale/tailscaled.state")
	bootstrap:set("tailscale", "settings", "log_stdout", "1")
	bootstrap:set("tailscale", "settings", "log_stderr", "1")
	bootstrap:commit("tailscale")
end

m = Map("tailscale", translate("Tailscale"),
	translate("Settings read by the tailscale init script. Node preferences live in tailscaled and are changed on the Node Preferences page."))

-- Commit hook: /etc/init.d/tailscale is not registered in ucitrack, so
-- "Save & Apply" alone does not restart it.  Only restart when the daemon is
-- supposed to be running; the "enabled" flag itself is handled in its own
-- write/remove handlers and only controls auto-start links.
function m.on_after_commit(self)
	if ctrl.ts_enabled() and ctrl.ts_running() then
		sys.call("/etc/init.d/tailscale restart")
	end
end

s = m:section(NamedSection, "settings", "settings")
s.anonymous = true
s.addremove = false

o = s:option(Flag, "enabled", translate("Enable"))
o.rmempty = false
o.default = "0"
o.description = translate("Start Tailscale automatically at boot. This does not stop the running service when disabled.")
o.cfgvalue = function(self, section)
	return ctrl.ts_enabled() and "1" or "0"
end
o.write = function(self, section, value)
	ctrl.ts_set_enabled(value == "1")
end
o.remove = function(self, section)
	-- do not disable auto-start just because the UCI mirror was removed
end

o = s:option(Value, "port", translate("UDP port"))
o.datatype = "range(1,65535)"
o.default = "41641"

o = s:option(ListValue, "fw_mode", translate("Firewall mode"))
o:value("iptables", "iptables")
o:value("nftables", "nftables")
o.default = "iptables"
o.rmempty = false
o.description = translate("Passed to tailscaled as TS_DEBUG_FIREWALL_MODE. Use iptables with the 21.02 fw3 firewall.")

o = s:option(Value, "state_file", translate("State file"))
o.default = "/etc/tailscale/tailscaled.state"
o.rmempty = false

o = s:option(Value, "group", translate("Run as group"))
o.description = translate("Optional group for tailscaled. It must exist in /etc/group, otherwise the init script refuses to start. Leave empty to run as root.")
o.rmempty = true
o.validate = function(self, value)
	if value and value ~= "" then
		local found = false
		local fh = io.open("/etc/group", "r")
		if fh then
			for line in fh:lines() do
				local name = line:match("^([^:]+):")
				if name == value then
					found = true
					break
				end
			end
			fh:close()
		end
		if not found then
			return nil, translate("Group not found in /etc/group")
		end
	end
	return value
end

o = s:option(Flag, "log_stdout", translate("Log stdout"))
o.rmempty = false
o.default = "1"

o = s:option(Flag, "log_stderr", translate("Log stderr"))
o.rmempty = false
o.default = "1"

return m
