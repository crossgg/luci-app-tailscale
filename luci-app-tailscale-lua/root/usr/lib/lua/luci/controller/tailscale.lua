-- luci-app-tailscale-lua -- Lua LuCI interface for Tailscale on OpenWrt 21.02 (Lua LuCI)
-- SPDX-License-Identifier: Apache-2.0
--
-- Drives an existing Tailscale installation (GuNanOvO single-binary build or
-- upstream): the CLI /usr/sbin/tailscale and /etc/init.d/tailscale.
-- No ucode, no rpcd plugin.

module("luci.controller.tailscale", package.seeall)

local http  = require "luci.http"
local jsonc = require "luci.jsonc"
local uci   = require "luci.model.uci"
local sys   = require "luci.sys"
local fs    = require "nixio.fs"
local disp  = require "luci.dispatcher"

local TS_BIN   = "/usr/sbin/tailscale"
local TS_ALT   = "/usr/bin/tailscale"
local TS_INIT  = "/etc/init.d/tailscale"
local TS_SOCK  = "/var/run/tailscale/tailscaled.sock"
local TS_LOGIN_LOG = "/tmp/tailscale-login.log"

local TS_INSTALL_SCRIPT = "/usr/libexec/tailscale-install"
local TS_INSTALL_LOG    = "/tmp/tailscale-install.log"
local TS_INSTALL_RC     = "/tmp/tailscale-install.rc"

local TS_FW_STATE  = "/etc/tailscale-luci.state"
local FW_ZONE_NAME = "tailscale"

-- --------------------------------------------------------------------------
-- helpers
-- --------------------------------------------------------------------------

local function trim(s)
	s = tostring(s or "")
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function q(s)
	return "'" .. tostring(s or ""):gsub("'", "'\\''") .. "'"
end

local function bin()
	if fs.access(TS_BIN) then return TS_BIN end
	if fs.access(TS_ALT) then return TS_ALT end
	return nil
end

-- stdout only (stderr dropped)
local function out(cmd)
	local p = io.popen(cmd .. " 2>/dev/null")
	if not p then return "" end
	local s = p:read("*a") or ""
	p:close()
	return s
end

-- stdout+stderr merged, plus the exit code
local function run(cmd)
	local p = io.popen(cmd .. " 2>&1; printf '\\n__RC__=%d\\n' $?")
	if not p then return "", -1 end
	local s = p:read("*a") or ""
	p:close()
	local rc = tonumber(s:match("__RC__=(%d+)%s*$")) or -1
	s = s:gsub("\n?__RC__=%d+%s*$", "")
	return (s:gsub("%s+$", "")), rc
end

local function ts(args)
	local b = bin()
	if not b then return "", -1 end
	return run(b .. " " .. args)
end

local function running()
	if fs.access(TS_INIT) and sys.call(TS_INIT .. " running >/dev/null 2>&1") == 0 then
		return true
	end
	return sys.call("pidof tailscaled >/dev/null 2>&1") == 0
end

local function enabled()
	-- nixio.fs.glob returns an iterator, not a table
	for f in (fs.glob("/etc/rc.d/S*tailscale") or function() end) do
		return true
	end
	return false
end

-- Single source of truth for "auto-start": /etc/rc.d/S*tailscale (procd links).
-- Keep UCI settings.enabled as a mirror for UCI consumers, but never trust it
-- as the authoritative state.
function ts_set_enabled(on)
	if not fs.access(TS_INIT) then
		return false, "init script not found"
	end

	local op = on and "enable" or "disable"
	local o, rc = run(TS_INIT .. " " .. op)
	if rc ~= 0 then
		return false, (o ~= "") and o or (op .. " failed")
	end

	local c = uci.cursor()
	c:load("tailscale")
	if c:get("tailscale", "settings") then
		c:set("tailscale", "settings", "enabled", on and "1" or "0")
		c:commit("tailscale")
	end

	return true, o
end

function ts_enabled()
	return enabled()
end

function ts_running()
	return running()
end

local function ts_version()
	local b = bin()
	if not b then return "" end
	local s = out(b .. " version")
	return s:match("(%d+%.%d+%.%d+)") or trim((s:gsub("\n.*$", "")))
end

local function read_json(cmd)
	local s = out(cmd)
	local ok, d = pcall(jsonc.parse, s)
	if ok and type(d) == "table" then
		return d
	end
	return nil
end

local function read_prefs()
	local b = bin()
	if not b then return nil end
	return read_json(b .. " debug prefs")
end

local function read_json_file(path)
	if not fs.access(path) then return nil end
	local s = fs.readfile(path) or ""
	local ok, d = pcall(jsonc.parse, s)
	if ok and type(d) == "table" then return d end
	return nil
end

-- --------------------------------------------------------------------------
-- menu
-- --------------------------------------------------------------------------

function index()
	entry({"admin", "vpn"}, firstchild(), "VPN", 45).dependent = false

	local e = entry({"admin", "vpn", "tailscale"}, firstchild(), "Tailscale", 60)
	e.dependent = false

	entry({"admin", "vpn", "tailscale", "status"},
		template("tailscale/status"), _("Status"), 10).dependent = false
	entry({"admin", "vpn", "tailscale", "settings"},
		cbi("tailscale/settings"), _("Basic Settings"), 20).dependent = false
	entry({"admin", "vpn", "tailscale", "prefs"},
		template("tailscale/prefs"), _("Node Preferences"), 25).dependent = false
	entry({"admin", "vpn", "tailscale", "firewall"},
		template("tailscale/firewall"), _("Firewall"), 30).dependent = false
	entry({"admin", "vpn", "tailscale", "logs"},
		template("tailscale/logs"), _("Logs"), 40).dependent = false

	entry({"admin", "vpn", "tailscale", "api"}, call("api")).leaf = true
end

-- --------------------------------------------------------------------------
-- data collection
-- --------------------------------------------------------------------------

local function get_status()
	local st = {
		installed = (bin() ~= nil),
		running   = running(),
		enabled   = enabled(),
		version   = "",
		backend   = "",
		state     = "not_installed",
		hostname  = "",
		domain    = "",
		ipv4      = "",
		ipv6      = "",
		health    = {},
		auth_url  = "",
		login_log = "",
		peers     = {},
		exit_nodes = {}
	}

	if fs.access(TS_LOGIN_LOG) then
		local txt = fs.readfile(TS_LOGIN_LOG) or ""
		local lines = {}
		for line in txt:gmatch("[^\r\n]+") do
			lines[#lines + 1] = line
		end
		if #lines > 8 then
			lines = { unpack(lines, #lines - 7) }
		end
		st.login_log = table.concat(lines, "\n")
	end

	if not st.installed then
		return st
	end

	st.version = ts_version()

	if not st.running then
		st.state = "stopped"
		return st
	end

	local data = read_json(bin() .. " status --json")
	if not data then
		st.state = "error"
		return st
	end

	st.backend = tostring(data.BackendState or "")
	if st.backend == "Running" then
		st.state = "running"
	elseif st.backend == "NeedsLogin" or st.backend == "NoState" then
		st.state = "needs_login"
	elseif st.backend == "Stopped" then
		st.state = "stopped"
	else
		st.state = (st.backend ~= "") and st.backend:lower() or "unknown"
	end

	if type(data.AuthURL) == "string" then
		st.auth_url = data.AuthURL
	end

	if type(data.Version) == "string" and data.Version ~= "" then
		st.version = data.Version
	end

	if type(data.Health) == "table" then
		for _, h in ipairs(data.Health) do
			st.health[#st.health + 1] = tostring(h)
		end
	end

	local self = type(data.Self) == "table" and data.Self or {}
	st.hostname = tostring(self.HostName or "")
	if type(data.CurrentTailnet) == "table" then
		st.domain = tostring(data.CurrentTailnet.Name or "")
	end

	local ips = type(self.TailscaleIPs) == "table" and self.TailscaleIPs or {}
	for _, ip in ipairs(ips) do
		ip = tostring(ip)
		if ip:find(":", 1, true) then
			if st.ipv6 == "" then st.ipv6 = ip end
		else
			if st.ipv4 == "" then st.ipv4 = ip end
		end
	end

	local peers = {}
	if type(data.Peer) == "table" then
		for _, p in pairs(data.Peer) do
			if type(p) == "table" and not p.ShareeNode then
				local pips = type(p.TailscaleIPs) == "table" and p.TailscaleIPs or {}
				local dns  = tostring(p.DNSName or "")
				local name = dns:match("^([^%.]+)") or tostring(p.HostName or "")
				local conn = p.CurAddr
				if type(conn) ~= "string" or conn == "" then
					conn = p.Relay or ""
				end
				local peer = {
					hostname = name,
					dns = dns,
					ip = tostring(pips[1] or ""),
					os = tostring(p.OS or ""),
					online = (p.Online == true),
					conn = tostring(conn),
					direct = (type(p.CurAddr) == "string" and p.CurAddr ~= ""),
					last_seen = tostring(p.LastSeen or ""),
					exit_node = (p.ExitNode == true),
					exit_node_option = (p.ExitNodeOption == true),
					tx = tonumber(p.TxBytes) or 0,
					rx = tonumber(p.RxBytes) or 0
				}
				peers[#peers + 1] = peer
				if peer.exit_node_option then
					st.exit_nodes[#st.exit_nodes + 1] = {
						name = name,
						ip = peer.ip,
						online = peer.online
					}
				end
			end
		end
	end

	table.sort(peers, function(a, b)
		if a.online ~= b.online then return a.online end
		return a.hostname < b.hostname
	end)
	st.peers = peers

	return st
end

local function exit_node_value(p)
	local ip = tostring(p.ExitNodeIP or "")
	if ip ~= "" then
		return ip
	end
	local id = tostring(p.ExitNodeID or "")
	if id == "" then
		return ""
	end
	-- --exit-node= accepts an IP or base name, not the stable node ID, so
	-- resolve the ID through the current status when possible.
	local data = read_json(bin() .. " status --json")
	if data and type(data.Peer) == "table" then
		for _, peer in pairs(data.Peer) do
			if type(peer) == "table" and peer.ID == id then
				local pips = peer.TailscaleIPs
				if type(pips) == "table" and pips[1] then
					return tostring(pips[1])
				end
			end
		end
	end
	return id
end

local function get_settings()
	local r = {
		available                = (bin() ~= nil),
		accept_routes            = false,
		accept_dns               = true,
		advertise_exit_node      = false,
		advertise_routes         = {},
		exit_node                = "",
		exit_node_allow_lan      = false,
		shields_up               = false,
		ssh                      = false,
		no_snat                  = false,
		hostname                 = "",
		subroutes                = {}
	}

	local p = read_prefs()
	if p then
		r.accept_routes       = (p.RouteAll == true)
		r.accept_dns          = (p.CorpDNS ~= false)
		r.exit_node           = exit_node_value(p)
		r.exit_node_allow_lan = (p.ExitNodeAllowLANAccess == true)
		r.shields_up          = (p.ShieldsUp == true)
		r.ssh                 = (p.RunSSH == true)
		r.no_snat             = (p.NoSNAT == true)
		r.hostname            = tostring(p.Hostname or "")

		if type(p.AdvertiseRoutes) == "table" then
			for _, cidr in ipairs(p.AdvertiseRoutes) do
				cidr = tostring(cidr)
				if cidr == "0.0.0.0/0" or cidr == "::/0" then
					r.advertise_exit_node = true
				else
					r.advertise_routes[#r.advertise_routes + 1] = cidr
				end
			end
		end
	end

	-- subnets we can advertise: connected IPv4 link routes (plain `ip route`
	-- works with BusyBox ip, ip-tiny and ip-full; `-j` requires ip-full)
	local seen = {}
	for line in out("ip route"):gmatch("[^\r\n]+") do
		local dst = line:match("^([%d%.]+/%d+)%s+")
		if dst and line:find("scope link", 1, true) and not dst:match("/32$") then
			if not seen[dst] then
				seen[dst] = true
				r.subroutes[#r.subroutes + 1] = dst
			end
		end
	end

	return r
end

-- --------------------------------------------------------------------------
-- actions: node preferences
-- --------------------------------------------------------------------------

local function tf(v)
	return (v == "1") and "true" or "false"
end

local function do_save()
	local b = bin()
	if not b then
		return { ok = false, error = "tailscale binary not found" }
	end

	local routes = trim(http.formvalue("advertise_routes"))
	routes = routes:gsub("%s+", ""):gsub("^,+", ""):gsub(",+$", "")

	local exitnode = trim(http.formvalue("exit_node"))
	local hostname = trim(http.formvalue("hostname"))

	if hostname ~= "" and not hostname:match("^[%w%-%._]+$") then
		return { ok = false, error = "invalid hostname" }
	end

	-- tailscale set rejects --exit-node-allow-lan-access=true when --exit-node is empty
	local allow_lan = (exitnode ~= "") and tf(http.formvalue("exit_node_allow_lan")) or "false"

	local args = {
		"--accept-routes=" .. tf(http.formvalue("accept_routes")),
		"--accept-dns=" .. tf(http.formvalue("accept_dns")),
		"--advertise-exit-node=" .. tf(http.formvalue("advertise_exit_node")),
		"--advertise-routes=" .. q(routes),
		"--exit-node=" .. q(exitnode),
		"--exit-node-allow-lan-access=" .. allow_lan,
		"--shields-up=" .. tf(http.formvalue("shields_up")),
		"--ssh=" .. tf(http.formvalue("ssh")),
		"--snat-subnet-routes=" .. ((http.formvalue("no_snat") == "1") and "false" or "true"),
		"--hostname=" .. q(hostname)
	}

	local o, rc = ts("set " .. table.concat(args, " "))
	if rc ~= 0 then
		return { ok = false, error = (o ~= "") and o or ("tailscale set failed (" .. tostring(rc) .. ")") }
	end

	return { ok = true, output = o }
end

-- --------------------------------------------------------------------------
-- actions: login / logout / service state
-- --------------------------------------------------------------------------

local function do_login()
	local b = bin()
	if not b then
		return { ok = false, error = "tailscale binary not found" }
	end

	local st = get_status()
	if st.state == "running" then
		return { ok = false, error = "already logged in" }
	end

	local server = trim(http.formvalue("login_server"))
	local key    = trim(http.formvalue("auth_key"))

	if server ~= "" and not server:match("^https?://") then
		return { ok = false, error = "login server must be an http(s) URL" }
	end

	if not running() then
		run(TS_INIT .. " start")
		for i = 1, 8 do
			if running() or fs.access(TS_SOCK) then break end
			sys.call("sleep 0.5")
		end
	end

	local extra = ""
	if server ~= "" then
		extra = extra .. " --login-server=" .. q(server)
	end
	if key ~= "" then
		extra = extra .. " --auth-key=" .. q(key)
	end

	local cmd = b .. " login" .. extra
	if fs.access(TS_LOGIN_LOG) then fs.unlink(TS_LOGIN_LOG) end
	run("sh -c " .. q(cmd .. " >" .. TS_LOGIN_LOG .. " 2>&1 &"))

	return { ok = true, started = true }
end

local function do_logout()
	local o, rc = ts("logout")
	return { ok = (rc == 0), output = o }
end

local function do_service()
	local op = http.formvalue("op") or ""
	local allowed = { start = true, stop = true, restart = true, enable = true, disable = true }
	if not allowed[op] then
		return { ok = false, error = "invalid operation" }
	end
	if not fs.access(TS_INIT) then
		return { ok = false, error = "init script not found" }
	end

	if op == "enable" or op == "disable" then
		local ok, o = ts_set_enabled(op == "enable")
		return { ok = ok, output = o }
	end

	local o, rc = run(TS_INIT .. " " .. op)
	return { ok = (rc == 0), output = o }
end

-- tailscale down / up: connect or disconnect without logging out
local function do_conn()
	local op = http.formvalue("op") or ""
	if op ~= "up" and op ~= "down" then
		return { ok = false, error = "invalid operation" }
	end
	local o, rc = ts(op)
	return { ok = (rc == 0), output = o }
end

-- --------------------------------------------------------------------------
-- firewalls: attach tailscale0 to the firmware's "vpn" zone (fw3)
-- --------------------------------------------------------------------------

local function fw_state()
	local st = read_json_file(TS_FW_STATE)
	if type(st) ~= "table" then
		st = {}
	end
	if type(st.forwardings) ~= "table" then
		st.forwardings = {}
	end
	return st
end

local function fw_state_save(st)
	fs.writefile(TS_FW_STATE, jsonc.stringify(st) or "{}")
end

local function fw_find_zone(c)
	local zone
	c:foreach("firewall", "zone", function(s)
		if s.name == FW_ZONE_NAME then
			zone = s[".name"]
		end
	end)
	return zone
end

local function do_firewall()
	local c = uci.cursor()
	c:load("firewall")

	local state = fw_state()
	local changed = false

	local zone = fw_find_zone(c)

	if not zone then
		zone = c:section("firewall", "zone", FW_ZONE_NAME)
		c:set("firewall", zone, "name", FW_ZONE_NAME)
		c:set("firewall", zone, "input", "ACCEPT")
		c:set("firewall", zone, "output", "ACCEPT")
		c:set("firewall", zone, "forward", "ACCEPT")
		c:set("firewall", zone, "masq", "1")
		c:set("firewall", zone, "mtu_fix", "1")
		c:set("firewall", zone, "device", "tailscale0")
		state.zone = zone
		state.created_zone = true
		changed = true
	else
		local devs = c:get("firewall", zone, "device")
		local list = {}
		local has = false
		if type(devs) == "table" then
			for _, d in ipairs(devs) do
				if d == "tailscale0" then has = true end
				list[#list + 1] = d
			end
		elseif type(devs) == "string" and devs ~= "" then
			if devs == "tailscale0" then has = true end
			list[1] = devs
		end
		if not has then
			list[#list + 1] = "tailscale0"
			c:set_list("firewall", zone, "device", list)
			state.zone = zone
			state.device_added = true
			changed = true
		end
		if not state.zone then
			state.zone = zone
		end
	end

	-- forwardings: lan -> tailscale, tailscale -> lan, tailscale -> wan
	local wanted = {
		{ "lan", FW_ZONE_NAME },
		{ FW_ZONE_NAME, "lan" },
		{ FW_ZONE_NAME, "wan" }
	}

	local present = {}
	c:foreach("firewall", "forwarding", function(s)
		if s.src and s.dest then
			present[s.src .. ">" .. s.dest] = true
		end
	end)

	-- forget recorded forwardings that disappeared from the config
	for key in pairs(state.forwardings) do
		if not present[key] then
			state.forwardings[key] = nil
		end
	end

	for _, w in ipairs(wanted) do
		local key = w[1] .. ">" .. w[2]
		if not present[key] then
			local id = c:add("firewall", "forwarding")
			c:set("firewall", id, "src", w[1])
			c:set("firewall", id, "dest", w[2])
			state.forwardings[key] = true
			changed = true
		end
	end

	if changed then
		c:commit("firewall")
		local o, rc = run("/etc/init.d/firewall reload")
		fw_state_save(state)
		if rc ~= 0 then
			return { ok = false, error = (o ~= "") and o or "firewall reload failed", changed = true }
		end
		return { ok = true, changed = true }
	end

	fw_state_save(state)
	return { ok = true, changed = false }
end

local function do_firewall_reset()
	local state = read_json_file(TS_FW_STATE)
	if not state then
		return { ok = true, changed = false }
	end

	local c = uci.cursor()
	c:load("firewall")
	local changed = false

	-- Match sections by attribute rather than stored anonymous cfgXXXXXX IDs,
	-- which shift whenever other firewall sections are added or removed.
	if type(state.forwardings) == "table" then
		local to_del = {}
		c:foreach("firewall", "forwarding", function(s)
			if s.src and s.dest and state.forwardings[s.src .. ">" .. s.dest] then
				to_del[#to_del + 1] = s[".name"]
			end
		end)
		for _, id in ipairs(to_del) do
			c:delete("firewall", id)
			changed = true
		end
	end

	local zone = fw_find_zone(c)
	if zone then
		if state.created_zone then
			c:delete("firewall", zone)
			changed = true
		elseif state.device_added then
			local devs = c:get("firewall", zone, "device")
			local list = {}
			local found = false
			if type(devs) == "table" then
				for _, d in ipairs(devs) do
					if d == "tailscale0" then found = true
					else list[#list + 1] = d end
				end
			elseif type(devs) == "string" and devs ~= "" then
				if devs == "tailscale0" then found = true
				else list[1] = devs end
			end
			if found then
				if #list > 0 then
					c:set_list("firewall", zone, "device", list)
				else
					c:delete("firewall", zone, "device")
				end
				changed = true
			end
		end
	end

	if changed then
		c:commit("firewall")
		run("/etc/init.d/firewall reload")
	end

	if fs.access(TS_FW_STATE) then
		fs.unlink(TS_FW_STATE)
	end

	return { ok = true, changed = changed }
end

local function fw_status()
	local c = uci.cursor()
	c:load("firewall")

	local zone, has_dev = nil, false
	local f = { lan_vpn = false, vpn_lan = false, vpn_wan = false }

	c:foreach("firewall", "zone", function(s)
		if s.name == FW_ZONE_NAME then
			zone = s[".name"]
			local devs = s.device
			if type(devs) == "table" then
				for _, d in ipairs(devs) do
					if d == "tailscale0" then has_dev = true end
				end
			elseif type(devs) == "string" and devs == "tailscale0" then
				has_dev = true
			end
		end
	end)

	c:foreach("firewall", "forwarding", function(s)
		if s.src == "lan" and s.dest == FW_ZONE_NAME then f.lan_vpn = true end
		if s.src == FW_ZONE_NAME and s.dest == "lan" then f.vpn_lan = true end
		if s.src == FW_ZONE_NAME and s.dest == "wan" then f.vpn_wan = true end
	end)

	return {
		ok = true,
		zone_exists = (zone ~= nil),
		section = zone,
		device = has_dev,
		lan_vpn = f.lan_vpn,
		vpn_lan = f.vpn_lan,
		vpn_wan = f.vpn_wan,
		state = fs.access(TS_FW_STATE) and true or false
	}
end

-- --------------------------------------------------------------------------
-- install / update / uninstall (background shell helper)
-- --------------------------------------------------------------------------

local function maintenance_status()
	local rc = nil
	if fs.access(TS_INSTALL_RC) then
		local s = fs.readfile(TS_INSTALL_RC) or ""
		rc = tonumber(s:match("(%d+)"))
	end

	local log = ""
	if fs.access(TS_INSTALL_LOG) then
		log = fs.readfile(TS_INSTALL_LOG) or ""
		if #log > 12000 then
			log = log:sub(-12000)
		end
	end

	-- still running if a log exists without an rc file, but do not let a dead
	-- background job (ls 15 minutes) look alive forever
	local running = false
	if fs.access(TS_INSTALL_LOG) and rc == nil then
		local mt = fs.stat(TS_INSTALL_LOG, "mtime")
		if mt and (os.time() - mt) < 900 then
			running = true
		end
	end

	return {
		ok = true,
		running = running,
		rc = rc,
		log = log
	}
end

local function do_maintenance(op)
	if not fs.access(TS_INSTALL_SCRIPT) then
		return { ok = false, error = "installer script not found" }
	end
	if maintenance_status().running then
		return { ok = false, error = "another package operation is already running" }
	end

	local feed = trim(http.formvalue("feed"))
	if feed ~= "" then
		feed = feed:gsub("/+$", "")
		if not feed:match("^https?://[%w%.%-_/:]+$") then
			return { ok = false, error = "invalid feed URL" }
		end
	end

	local args = op
	local pre = ""

	if op == "uninstall" then
		if http.formvalue("fwreset") == "1" then
			do_firewall_reset()
		end
		if http.formvalue("purge") == "1" then
			args = args .. " purge"
		end
	elseif feed ~= "" then
		pre = "TAILSCALE_FEED=" .. q(feed) .. " "
	end

	if fs.access(TS_INSTALL_RC) then
		fs.unlink(TS_INSTALL_RC)
	end
	fs.writefile(TS_INSTALL_LOG, "")

	local cmd = pre .. q(TS_INSTALL_SCRIPT) .. " " .. args ..
		" >" .. TS_INSTALL_LOG .. " 2>&1; echo $? > " .. TS_INSTALL_RC

	-- Group in a subshell so `;` runs in the background too, and redirect the
	-- subshell's fds away from io.popen so this HTTP request returns right away.
	run("sh -c " .. q("(" .. cmd .. ") >/dev/null 2>&1 &"))

	return { ok = true, started = true }
end

-- --------------------------------------------------------------------------
-- logs
-- --------------------------------------------------------------------------

local function do_logs()
	local o = out("logread 2>/dev/null | grep -i tailscale | tail -n 200")
	local lines = {}
	for line in o:gmatch("[^\r\n]+") do
		lines[#lines + 1] = line
	end
	return { ok = true, logs = lines }
end

-- --------------------------------------------------------------------------
-- json API
-- --------------------------------------------------------------------------

local WRITE_ACTIONS = {
	save        = true,
	login       = true,
	logout      = true,
	service     = true,
	conn        = true,
	firewall    = true,
	firewall_reset = true,
	install     = true,
	update      = true,
	uninstall   = true
}

function api()
	http.header("Cache-Control", "no-cache, no-store, must-revalidate")
	http.prepare_content("application/json")

	local action = http.formvalue("action") or "status"
	if type(action) == "table" then
		-- luci.http collects duplicate query+body params into an array
		action = tostring(action[#action] or action[1] or "status")
	end

	if WRITE_ACTIONS[action] then
		if http.getenv("REQUEST_METHOD") ~= "POST" then
			http.status(405, "Method Not Allowed")
			http.write_json({ ok = false, error = "POST required" })
			return
		end

		local token = http.formvalue("token")
		if not token or token ~= disp.context.authtoken then
			http.status(403, "Forbidden")
			http.write_json({ ok = false, error = "invalid token" })
			return
		end
	end

	local res

	if action == "status" then
		res = get_status()
	elseif action == "settings" then
		res = get_settings()
	elseif action == "save" then
		res = do_save()
	elseif action == "login" then
		res = do_login()
	elseif action == "logout" then
		res = do_logout()
	elseif action == "service" then
		res = do_service()
	elseif action == "conn" then
		res = do_conn()
	elseif action == "firewall" then
		res = do_firewall()
	elseif action == "firewall_reset" then
		res = do_firewall_reset()
	elseif action == "fwstatus" then
		res = fw_status()
	elseif action == "install" or action == "update" or action == "uninstall" then
		res = do_maintenance(action)
	elseif action == "install_status" then
		res = maintenance_status()
	elseif action == "logs" then
		res = do_logs()
	else
		res = { ok = false, error = "unknown action" }
	end

	http.write_json(res)
end
