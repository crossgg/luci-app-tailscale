"""Generate po/zh_Hans/tailscale.po from the msgids found in the LuCI templates."""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PKG = ROOT / "luci-app-tailscale-lua"
OUT = PKG / "po" / "zh_Hans" / "tailscale.po"

ZH = {
    "Tailscale": "Tailscale",
    "Firewall": "防火墙",
    "Create the firewall zone and forwardings that Tailscale needs.": "创建 Tailscale 所需的防火墙区域和转发规则。",
    "What will be configured": "将要配置的内容",
    "LAN clients to the tailnet": "LAN 设备访问 tailnet",
    "tailnet clients to the LAN": "tailnet 设备访问 LAN",
    "needed when this device is an exit node": "本机作为出口节点时需要",
    "Existing entries are detected and not duplicated. Only the firewall is reloaded, netifd is not touched.": "已存在的规则会被识别并跳过；这里只重载防火墙，不重启 netifd。",
    "Apply": "应用",
    "Configure firewall": "配置防火墙",
    "Firewall configured and reloaded.": "防火墙已配置并重载。",
    "Firewall is already configured.": "防火墙已配置，无需改动。",
    "Operation failed": "操作失败",
    "Logs": "日志",
    "Recent syslog lines containing “tailscale” (last 200 lines).": "最近包含“tailscale”的系统日志（最多 200 行）。",
    "Log output": "日志输出",
    "Refresh": "刷新",
    "Loading…": "加载中…",
    "No tailscale-related log entries found.": "未找到 tailscale 相关日志。",
    "Error loading logs": "加载日志失败",
    "Settings": "设置",
    "Node preferences are applied with the tailscale CLI; daemon settings are written to /etc/config/tailscale and need a restart.": "节点偏好通过 tailscale 命令立即生效；守护进程设置写入 /etc/config/tailscale，需要重启服务。",
    "Node preferences": "节点偏好",
    "Accept routes": "接受子网路由",
    "Accept subnet routes advertised by other nodes.": "接受其他节点通告的子网路由。",
    "Accept DNS": "接受 DNS",
    "Use the DNS configuration sent by the tailnet (MagicDNS).": "使用 tailnet 下发的 DNS 配置（MagicDNS）。",
    "Advertise as exit node": "通告为出口节点",
    "Offer this device as an exit node; approve it in the Tailscale admin console.": "将本机作为出口节点；需在 Tailscale 管理后台批准。",
    "Advertise routes": "通告子网路由",
    "Comma separated CIDRs. Tick the detected subnets above or type your own.": "用逗号分隔的 CIDR。可勾选上方检测到的子网，也可自行填写。",
    "Exit node": "出口节点",
    "Route internet traffic through an exit node advertised by a peer.": "通过其他节点通告的出口节点访问互联网。",
    "Exit node: allow LAN": "使用出口节点时允许访问 LAN",
    "Allow access to the local LAN while an exit node is in use.": "使用出口节点时仍可访问本地 LAN。",
    "Shields up": "屏蔽入站连接（Shields Up）",
    "Drop all incoming connections from the tailnet.": "丢弃来自 tailnet 的所有入站连接。",
    "Tailscale SSH": "Tailscale SSH",
    "Run the Tailscale SSH server.": "运行 Tailscale SSH 服务器。",
    "Disable SNAT": "禁用 SNAT",
    "Do not masquerade traffic to advertised subnet routes (NoSNAT).": "不对发往通告子网路由的流量做源地址伪装（NoSNAT）。",
    "Hostname": "主机名",
    "Leave empty to use the system hostname.": "留空则使用系统主机名。",
    "Save preferences": "保存偏好",
    "Daemon settings": "守护进程设置",
    "UDP port": "UDP 端口",
    "Port tailscaled listens on (default 41641).": "tailscaled 监听端口（默认 41641）。",
    "Firewall mode": "防火墙模式",
    "Value passed as TS_DEBUG_FIREWALL_MODE to tailscaled.": "作为 TS_DEBUG_FIREWALL_MODE 传给 tailscaled。",
    "State file": "状态文件",
    "Run as group": "以用户组运行",
    "Optional group for the daemon; leave empty to run as root.": "守护进程的用户组（可选）；留空则以 root 运行。",
    "Log stdout": "记录标准输出",
    "Log stderr": "记录错误输出",
    "Restart after saving": "保存后重启服务",
    "Save daemon settings": "保存守护进程设置",
    "No connected IPv4 subnets detected.": "未检测到已连接的 IPv4 子网。",
    "None": "无",
    "offline": "离线",
    "Error loading settings": "加载设置失败",
    "Preferences saved.": "偏好已保存。",
    "Daemon settings saved.": "守护进程设置已保存。",
    "Status": "状态",
    "Status of the local Tailscale daemon and its peers.": "本机 Tailscale 守护进程及节点状态。",
    "Service": "服务",
    "Version": "版本",
    "Tailnet": "Tailnet 域名",
    "Tailscale IP": "Tailscale IP",
    "Health": "健康提示",
    "Start": "启动",
    "Stop": "停止",
    "Restart": "重启",
    "Enable auto-start": "启用开机自启",
    "Disable auto-start": "禁用开机自启",
    "Log out": "退出登录",
    "Log in": "登录",
    "Login server": "登录服务器",
    "Auth key": "认证密钥",
    "Generate login URL": "生成登录链接",
    "Login URL": "登录链接",
    "Peers": "节点列表",
    "Name": "名称",
    "IP address": "IP 地址",
    "OS": "系统",
    "State": "状态",
    "Connection": "连接方式",
    "Last seen": "最后在线",
    "Traffic": "流量",
    "Role": "角色",
    "Not installed": "未安装 Tailscale",
    "Stopped": "已停止",
    "Running": "运行中",
    "Needs login": "需要登录",
    "Unable to read status": "无法读取状态",
    "No peers.": "暂无节点。",
    "online": "在线",
    "direct": "直连",
    "relay": "中继",
    "Exit node (in use)": "出口节点（正在使用）",
    "Exit node (available)": "出口节点（可选用）",
    "Error reading status": "读取状态失败",
    "Service started": "服务已启动",
    "Service stopped": "服务已停止",
    "Service restarted": "服务已重启",
    "Auto-start enabled": "已启用开机自启",
    "Auto-start disabled": "已禁用开机自启",
    "Logged out": "已退出登录",
    "Waiting for the login URL…": "正在等待登录链接…",
    "Open the URL below to authenticate.": "打开下面的链接完成授权。",
    "Logged in.": "已登录。",
    "Timed out waiting for the login URL. Check the Logs page.": "等待登录链接超时，请查看日志页。",
    # v3 additions: CBI basic settings, vpn-zone firewall, package management
    "Basic Settings": "基本设置",
    "Node Preferences": "节点设置",
    "Attach tailscale0 to the firmware's vpn firewall zone (the same zone OpenVPN's vpn0 uses) and add the missing forwardings. No network interface is created and nothing else is changed.": "将 tailscale0 加入固件的 vpn 防火墙分区（OpenVPN 的 vpn0 使用的同一个分区），并补齐缺少的转发规则。不会创建网络接口，也不改动其它内容。",
    "Current state": "当前状态",
    "Attach to vpn zone": "加入 vpn 分区",
    "Remove my firewall changes": "移除本插件添加的防火墙配置",
    "zone vpn": "分区 vpn",
    "present": "存在",
    "not present": "不存在",
    "attached": "已加入",
    "not attached": "未加入",
    "forwarding": "转发规则",
    "none": "无",
    "Firewall updated.": "防火墙已更新。",
    "Firewall changes removed.": "已移除本插件添加的防火墙配置。",
    "Node preferences are applied immediately with the tailscale CLI. Daemon settings are on the Basic Settings page.": "节点偏好通过 tailscale 命令立即生效；守护进程设置请到「基本设置」页。",
    "Connect": "连接",
    "Disconnect": "断开连接",
    "Tailscale package": "Tailscale 软件包",
    "Tailscale (GuNanOvO build) is not installed.": "未安装 Tailscale（GuNanOvO 版）。",
    "Feed URL": "软件源地址",
    "opkg feed base URL of the GuNanOvO build.": "GuNanOvO 版 opkg 软件源的基础地址。",
    "Install Tailscale": "一键安装 Tailscale",
    "Update Tailscale": "更新 Tailscale",
    "Uninstall options": "卸载选项",
    "Also delete /etc/tailscale, /var/lib/tailscale and /etc/config/tailscale": "同时删除 /etc/tailscale、/var/lib/tailscale 和 /etc/config/tailscale",
    "Also remove the firewall changes made by this app": "同时移除本插件添加的防火墙配置",
    "Uninstall Tailscale": "卸载 Tailscale",
    "Disconnected": "已断开",
    "Connected": "已连接",
    "Finished.": "完成。",
    "Package operation failed": "软件包操作失败",
    "Uninstall Tailscale?": "确认卸载 Tailscale？",
    # CBI basic settings (model/cbi/tailscale/settings.lua)
    "Settings read by the tailscale init script. Node preferences live in tailscaled and are changed on the Node Preferences page.": "这些设置由 tailscale 的 init 脚本读取；节点偏好保存在 tailscaled 中，请在「节点设置」页修改。",
    "Enable": "启用",
    "Enable the Tailscale service at boot and start it now.": "开机自启 Tailscale 服务并立即启动。",
    "UDP port": "UDP 端口",
    "Firewall mode": "防火墙模式",
    "Passed to tailscaled as TS_DEBUG_FIREWALL_MODE. Use iptables with the 21.02 fw3 firewall.": "作为 TS_DEBUG_FIREWALL_MODE 传给 tailscaled。21.02 的 fw3 防火墙请使用 iptables。",
    "State file": "状态文件",
    "Run as group": "以用户组运行",
    "Optional group for tailscaled. It must exist in /etc/group, otherwise the init script refuses to start. Leave empty to run as root.": "可选的 tailscaled 用户组，必须存在于 /etc/group，否则 init 脚本会拒绝启动。留空则以 root 运行。",
    "Group not found in /etc/group": "在 /etc/group 中找不到该用户组",
    "Log stdout": "记录标准输出",
    "Log stderr": "记录错误输出",
    # v4: firewall back to a dedicated zone (plan A)
    "Create a dedicated firewall zone for tailscale0 (device tailscale0, input/output/forward ACCEPT, masq, mtu_fix) and the forwardings lan→tailscale, tailscale→lan, tailscale→wan. Other zones and interfaces are left untouched.": "为 tailscale0 创建独立的防火墙分区（device tailscale0，input/output/forward 全部 ACCEPT，开启 masq 与 mtu_fix），并补齐 lan→tailscale、tailscale→lan、tailscale→wan 三条转发。其它分区与网络接口不受影响。",
    "zone tailscale": "分区 tailscale",
    # v7: logs page clear / pause / copy
    "Pause refresh": "暂停刷新",
    "Resume refresh": "继续刷新",
    "Clear display": "清屏",
    "Show all": "显示全部",
    "Copy": "复制",
    "Auto refresh paused": "已暂停自动刷新",
    "No new log entries since the clear.": "清屏后没有新的日志。",
    "Display cleared. Old entries stay in the system log.": "已清屏；旧日志仍保留在系统日志中。",
    "Copied.": "已复制。",
    # v10: auto-start semantics
    "Start Tailscale automatically at boot. This does not stop the running service when disabled.": "开机时自动启动 Tailscale；关闭此项不会停止当前正在运行的服务。",
}

ids = []
seen = set()
for p in sorted(PKG.rglob("*")):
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

missing = [k for k in ids if k not in ZH]
if missing:
    for k in missing:
        print("MISSING:", repr(k), file=sys.stderr)
    if "--allow-missing" not in sys.argv:
        sys.exit(1)

lines = [
    'msgid ""',
    'msgstr ""',
    '"Project-Id-Version: luci-app-tailscale-lua\\n"',
    '"Language: zh_Hans\\n"',
    '"MIME-Version: 1.0\\n"',
    '"Content-Type: text/plain; charset=UTF-8\\n"',
    '"Content-Transfer-Encoding: 8bit\\n"',
    '"Plural-Forms: nplurals=2; plural=(n != 1);\\n"',
    "",
]


def esc(s):
    return s.replace("\\", "\\\\").replace('"', '\\"')


for k in ids:
    lines.append('msgid "%s"' % esc(k))
    lines.append('msgstr "%s"' % esc(ZH.get(k, k)))
    lines.append("")

OUT.parent.mkdir(parents=True, exist_ok=True)
OUT.write_text("\n".join(lines), encoding="utf-8", newline="\n")
print("wrote", OUT, "entries:", len(ids))
