# luci-app-tailscale-lua

在 **QWRT / OpenWrt 21.02（Lua LuCI）** 上管理 Tailscale 的纯 Lua LuCI 界面。

原版 [luci-app-tailscale-community](https://github.com/Tokisaki-Galaxy/luci-app-tailscale-community)
要求 OpenWrt 24.10+，使用 `menu.d/*.json` + JS view + rpcd `ucode` 后端；而 QWRT 21.02 的
Lua LuCI 只认 `controller` 里的 `entry()`，也没有安装 `ucode`，所以怎么装都不会出现在侧边栏。
本包用纯 Lua 重写同样的界面：只调用 `tailscale` 命令行和 `/etc/init.d/tailscale`，
不依赖 `ucode`、不依赖 rpcd 插件，菜单进 `网络 → VPN → Tailscale`。

本Lua LuCI配套tailscale：[GuNanOvO/openwrt-tailscale](https://github.com/GuNanOvO/openwrt-tailscale)
可在luci页面一键安装


> A pure-Lua LuCI app for Lua-based LuCI (OpenWrt 21.02 and similar). It drives the
> `tailscale` CLI and `/etc/init.d/tailscale`; it needs neither ucode nor an rpcd plugin.

## 适用范围

| 项目 | 值 |
|---|---|
| LuCI | Lua LuCI（OpenWrt 21.02 / immortalwrt 21.02） |
| 实测环境 | QWRT 21.02-SNAPSHOT，ipq60xx，JDCloud AX6600，内核 5.4，fw3/iptables |
| 包架构 | `all`（x86_64 / aarch64_cortex-a53 / mips 通用） |
| 菜单 | `网络 → VPN → Tailscale`（`admin/vpn/tailscale`） |
| 依赖 | 固件里已有的 `tailscale` CLI 与 `/etc/init.d/tailscale`（GuNanOvO `openwrt-tailscale` 包或上游 `tailscaled` 包均可） |
| 接口要求 | `tailscale set`、`tailscale login`（建议 Tailscale ≥ 1.48；GuNanOvO 现行 1.106 可用） |
| 版本 | 1.0.0-10 |

## 页面

菜单 `网络 → VPN → Tailscale` 下 5 个标签：

### 状态（Status）

- 服务状态、版本、主机名、tailnet 域、Tailscale IP、健康提示
- 节点表：名称、IP、系统、在线、直连/中继、最后在线、收发流量、出口节点
- 启动 / 停止 / 重启 / 启用或禁用开机自启 / 连接（`tailscale up`）/ 断开（`tailscale down`）/ 退出登录
- 登录：可填自定义登录服务器与 auth-key，后台执行 `tailscale login` 并轮询 `AuthURL`
- **Tailscale 软件包**：未安装时可一键安装 GuNanOvO 版（可改软件源地址）；已安装时可更新、可卸载
  （卸载选项：同时删除 `/etc/tailscale`、`/var/lib/tailscale`、`/etc/config/tailscale`；
  同时移除本插件添加的防火墙配置）
- 安装/更新/卸载在后台运行，页面轮询日志

### 基本设置（Basic Settings，CBI）

仿固件自带 zerotier 的 `Map` + `NamedSection` 写法，字段写入 `/etc/config/tailscale` 的
`settings` 段：

| 字段 | 说明 |
|---|---|
| `enabled` | 启用开关：`Save & Apply` 后执行 `enable` + `restart`，关掉则 `stop` + `disable` |
| `port` | UDP 端口（tailscaled 的 WireGuard 监听端口），默认 41641 |
| `fw_mode` | `iptables` / `nftables`，**默认 `iptables`**（21.02 是 fw3）；作为 `TS_DEBUG_FIREWALL_MODE` 传给 tailscaled |
| `state_file` | 默认 `/etc/tailscale/tailscaled.state` |
| `group` | 可选运行组；保存前校验必须存在于 `/etc/group`（GuNanOvO init 会拒绝不存在的组） |
| `log_stdout` / `log_stderr` | 日志开关 |

“保存”/“应用”按钮文字由固件已装的 `base.zh-cn.lmo` 翻译；`on_after_commit` 负责重启服务
（该 init 不在 `ucitrack` 里，光 `uci commit` 不会重启）。

### 节点设置（Node Preferences）

`tailscale set` 参数，改完立即生效。各项含义与开启/关闭时机见
[docs/node-preferences.md](docs/node-preferences.md)。


| 界面项 | CLI 参数 |
|---|---|
| 接受子网路由 | `--accept-routes` |
| 接受 DNS | `--accept-dns` |
| 通告为出口节点 | `--advertise-exit-node` |
| 通告子网路由 | `--advertise-routes=`（候选来自 `ip -j route` 的 link 路由，过滤 `/32` 主机路由） |
| 出口节点 | `--exit-node=`（候选来自 `status --json` 中 `ExitNodeOption` 的节点） |
| 使用出口节点时允许访问 LAN | `--exit-node-allow-lan-access` |
| 屏蔽入站连接 | `--shields-up` |
| Tailscale SSH | `--ssh` |
| 禁用 SNAT | `--snat-subnet-routes=false` |
| 主机名 | `--hostname` |

### 防火墙（Firewall）

为 `tailscale0` 建一个独立的 fw3 分区：

- zone `tailscale`：`device tailscale0`、input/output/forward ACCEPT、`masq 1`、`mtu_fix 1`
- 缺哪条补哪条 forwarding：`lan→tailscale`、`tailscale→lan`、`tailscale→wan`
- 其它 zone / 网络接口一概不动，也不创建 `network vpnX`（`proto none` + `ifname`）这类
  netifd 接口——netifd 接管 `tailscale0` 后重载可能清掉 tailscaled 自己的地址和路由
- 每次改动记在 `/etc/tailscale-luci.state`（新建的 zone section、追加的 device、新建的
  forwarding section）；页面上的“移除本插件添加的防火墙配置”按记录精确还原，只删它加的东西
- 页面会显示当前状态：zone 是否存在、`tailscale0` 是否已挂入、三条 forwarding 是否齐全

### 日志（Logs）

`logread | grep -i tailscale | tail -n 200`，10 秒自动刷新，带几个页面按钮：

- **刷新**：立即拉取当前日志
- **暂停刷新 / 继续刷新**：停掉 10 秒轮询（手动刷新仍然可用）
- **清屏**：记住点击那一刻，之后只显示更新的日志行（时间存在 localStorage，换浏览器会失效）；旧行仍在系统日志缓冲区里，会自然被挤掉
- **显示全部**：取消清屏
- **复制**：把当前显示的日志复制到剪贴板

清屏只作用于页面显示，不删系统日志（tailscale 的日志混在 logd 的环形缓冲区里，没有单独文件）。

## 主题适配

四个模板页的样式没有写死亮色背景：提示文字、成败颜色、`<pre>` 输出等用主题的 CSS 变量
（`--borderColor`、`--inputbgColor`、`--inputtextColor`）和本插件自己的 `--ts-ok` /
`--ts-err` / `--ts-dim`。QWRT 的 design 主题在暗色模式下给 `body` 设了
`data-theme="dark"`，对应颜色会自动改成亮色版本；亮色、暗色下都清楚可读。

## 一键安装（SSH）

把仓库推到 GitHub 并发布 Release（把 `dist/*.ipk` 和 `dist/SHA256SUMS` 作为附件）
后，在路由器上执行：

```sh
wget -O /tmp/install.sh https://raw.githubusercontent.com/crossgg/luci-app-tailscale/main/install.sh
sh /tmp/install.sh
```

`install.sh` 通过 GitHub API 取最新 Release 的资产列表，下载主包与中文包，按
`SHA256SUMS` 校验后 `opkg install`；主包 `postinst` 会自动清 LuCI 索引缓存。

| 参数 | 作用 |
|---|---|
| `--with-tailscale` | 顺带安装/更新 GuNanOvO 版 Tailscale（与状态页「一键安装」等价） |
| `--no-i18n` | 只装主包，不装中文翻译 |
| `--version 1.0.0-10` | 指定版本（默认 latest） |
| `--url <镜像目录>` | 换 Release 资产下载目录（GitHub 不通时用镜像） |
| `--local <目录>` | 离线安装：直接装本地目录里的 ipk 与 `SHA256SUMS` |
| `--uninstall` | 卸载本插件（默认**不**动 Tailscale） |
| `--uninstall --uninstall-tailscale` | 卸载插件**并**卸载 Tailscale（单独开关，避免误删） |

需要提前装 Tailscale 时可以一步到位：

```sh
sh /tmp/install.sh --with-tailscale
```

## 安装（手动）

从 GitHub Actions 的 artifact 或 Release 下载两个 `_all.ipk`（`ipk-python` 与
`ipk-sdk` 两套产物等价），或本地生成：

```sh
python tools/build_ipk.py
# -> dist/luci-app-tailscale-lua_1.0.0-10_all.ipk
# -> dist/luci-i18n-tailscale-lua-zh-cn_1.0.0-10_all.ipk

scp dist/luci-app-tailscale-lua_1.0.0-10_all.ipk \
    dist/luci-i18n-tailscale-lua-zh-cn_1.0.0-10_all.ipk root@<router>:/tmp/
ssh root@<router>
opkg install /tmp/luci-app-tailscale-lua_1.0.0-10_all.ipk \
             /tmp/luci-i18n-tailscale-lua-zh-cn_1.0.0-10_all.ipk
```

主包的 `postinst` 会在安装时清 `/tmp/luci-indexcache`、`/tmp/luci-modulecache/` 并发 HUP 给
rpcd（与 `luci.mk` 的默认 postinst 相同），一般不需要手动清缓存；手工
`rm -f /tmp/luci-indexcache` 也无害。i18n 包里的 `tailscale.zh-cn.lmo` 由
`tools/po2lmo.py`（按 luci 21.02 `po2lmo.c` 的格式与 `sfh_hash` 复刻）生成，
`po/zh_Hans/tailscale.po` 由 `tools/mkpo.py` 收集模板与 CBI 模型的 msgid 后写出。

## 一键安装 Tailscale（GuNanOvO 版）

状态页的「Tailscale 软件包」一块，未安装时显示源地址输入框 + 按钮；后端
`/usr/libexec/tailscale-install` 按 GuNanOvO 文档的步骤执行：

1. 下载 `https://gunanovo.github.io/openwrt-tailscale/key-build.pub`，`opkg-key add`
2. 架构取 `/etc/openwrt_release` 的 `DISTRIB_ARCH`（回退 `opkg print-architecture`），
   往 `/etc/opkg/customfeeds.conf` 追加 `src/gz openwrt-tailscale <base>/<arch>`
3. `opkg update`、`opkg install tailscale`
4. 新装时把 `fw_mode` 设为 `iptables`（21.02 fw3），再 `enable` + `start`
5. 更新：`opkg update` + `opkg upgrade tailscale`；卸载：`stop`、`disable`、`opkg remove tailscale`，
   可选 `purge` 删除配置与状态

固件需要的东西都在：`opkg-key`（usign）、`option check_signature`、`curl`/`wget-ssl`、
`ca-bundle`、`kmod-tun`。`key-build.pub` 每次安装都会重新下载，源地址可在界面里改。
装完会写入第三方 opkg 公钥和软件源，等价于信任该源；卸载 Tailscale 默认保留软件源。

## 构建与发布

`.github/workflows/build.yml` 只在**推送 `v*` tag** 或**手动触发（workflow_dispatch）**时运行，
推送普通分支不会构建。四个 job：

- **version**：只用 `tools/ci_version.py` 解析出版本字符串，不改任何仓库文件
- **python**：不下载 SDK，`python tools/mkpo.py` 检查 po 一致性 →
  `python tools/build_ipk.py`，秒级出两个 `_all.ipk` 与 `SHA256SUMS`，artifact
  `luci-app-tailscale-lua-ipk-python`
- **sdk**：在 `ubuntu:22.04` 容器里装齐 21.02 SDK 前置依赖，下载 SDK 与 base+luci feed，
  用 `make package/custom/luci-app-tailscale-lua/compile` 一次打出主包与 i18n 包，
  验证包 Makefile 与官方 `luci.mk` 兼容，artifact `luci-app-tailscale-lua-ipk-sdk`
- **release**：仅 `v*` tag 推送触发，校验 `SHA256SUMS` 后把两个 ipk 和校验和自动创建为
  GitHub Release 附件，供 `install.sh` 通过 GitHub API 下载

**版本号不需要每次改文件**：`version` job 按优先级 ①手动触发的 `version` 输入框 →
②tag 名（去掉 `v`）→③Makefile 兜底值 `1.0.0-10` 解析，然后通过环境变量
`LUCI_TAILSCALE_VERSION` 传给 python 与 sdk 两个 job：

- Makefile：`PKG_VERSION:=$(if $(LUCI_TAILSCALE_VERSION),$(LUCI_TAILSCALE_VERSION),1.0.0-10)`
  且 `PKG_PO_VERSION:=$(PKG_VERSION)`（让 i18n 包与主包同版本）
- `tools/build_ipk.py`：`VERSION, RELEASE = os.environ["LUCI_TAILSCALE_VERSION"].rsplit("-", 1)`

因此发版只需打 tag：

```sh
git tag v1.0.0-11 && git push origin v1.0.0-11
```

两个 job 自动产出 `1.0.0-11_all.ipk` 并创建 Release，无需编辑任何文件、无需手动上传附件。
手动点 Run workflow 可填 `version` 指定版本，留空则用当前默认版本。

本包全是 Lua/HTML/文本，没有需要交叉编译的东西，所以 Python 路径和 SDK 路径的产物等价；
都是 `Architecture: all`。只有出现 C 扩展/二进制时才必须走 SDK。

> 21.02 SDK 的前置检查要求 `python`、`python3`、Python3 `distutils`、ncurses、gawk、
> unzip、rsync；新版 Ubuntu runner（24.04/26.04）不满足，所以 sdk job 固定跑在
> `ubuntu:22.04` 容器里，并显式 `update-alternatives --set awk /usr/bin/gawk`。

## 目录结构

```
install.sh                                      # 一键安装/卸载脚本
SHA256SUMS (dist/)                              # 产物校验和
docs/node-preferences.md                        # 节点设置逐项说明

luci-app-tailscale-lua/
├── Makefile                                    # OpenWrt/luci.mk 的包定义
├── po/zh_Hans/tailscale.po                     # 中文翻译
└── root/
    ├── usr/libexec/tailscale-install           # 一键安装/更新/卸载脚本
    └── usr/lib/lua/luci/
        ├── controller/tailscale.lua            # 菜单 + JSON API
        ├── model/cbi/tailscale/settings.lua    # 基本设置（CBI）
        └── view/tailscale/
            ├── status.htm  prefs.htm firewall.htm logs.htm
tools/                                          # 构建与检查脚本（见下）
.github/workflows/build.yml
```

## 排错

**装完侧边栏没有 Tailscale / 旧标签报 `Failed to load template ... No such file or directory`**

21.02 的 LuCI 把 controller 索引缓存在 `/tmp/luci-indexcache`，只有 controller 文件的 mtime
比缓存新才会重建。ipk 里文件的 mtime 是打包时间，早于缓存创建时间时缓存不会刷新。
手动清一次即可（1.0.0-4 起主包的 postinst 已自动处理）：

```sh
rm -f /tmp/luci-indexcache
```

仍不出现时：

```sh
ls -l /usr/lib/lua/luci/controller/tailscale.lua
lua -e 'print(pcall(require, "luci.controller.tailscale"))'
lua /tmp/ts_diag.lua    # tools/router_diag.lua，打印 admin/vpn 下的节点
```

**状态页「健康提示」里的常见 tailscale 信息**

| 提示 | 含义 / 处理 |
|---|---|
| `Tailscale is stopped.` | BackendState 是 Stopped（刚 `tailscale down`，或还没 `up`/登录）。点“连接”或“登录” |
| `could not connect to the '...' relay server ...` | 最近的 DERP 中继不可达，需要中继的节点连不上；直连不受影响。`tailscale netcheck` 看 DERP/UDP，检查 DNS 与出口是否拦了 UDP |
| `create postrouting chain: add chain: conn.Receive: netlink receive: no such file or directory` | tailscaled 在 **nftables 模式**下建 NAT 链失败：固件内核只有 `kmod-nft-core` 等少量模块，缺 `nft_chain_nat`。到 **基本设置 → 防火墙模式** 改成 `iptables` 并保存应用（已有配置的 `fw_mode` 不会自动改） |
| `System DNS config not ideal. /etc/resolv.conf overwritten.` | `accept-dns=true` 时 tailscale 会改 `/etc/resolv.conf`，与 dnsmasq/odhcpd 冲突。到 **节点设置** 关掉“接受 DNS”即可；要保留 MagicDNS 可接受此提示 |

## 开发工具

| 脚本 | 用途 |
|---|---|
| `tools/extract_msgids.py` | 提取模板/控制器/CBI 里的 msgid |
| `tools/mkpo.py` | 生成 `po/zh_Hans/tailscale.po`（缺翻译会报错退出） |
| `tools/po2lmo.py` | Python 版 po→lmo 编译器（含 `sfh_hash`，格式对照 luci 21.02 源码） |
| `tools/syntaxcheck.py` | 用 lupa 检查控制器/CBI 模型 Lua 与模板 Lua 块语法，同时拒绝 CRLF 行尾（LuCI 模板解析器不接受 CRLF） |
| `tools/jscheck.py` | 抽出模板里的 `<script>` 交给 `node --check` |
| `tools/build_ipk.py` | 本地生成主包 + i18n 包（含 postinst） |
| `tools/unpack_ipk.py` | 解开 opkg 21.02 的 ipk（外层 gzip+tar） |
| `tools/test_index.py` | 桩测试：检查 `index()` 注册的菜单 |
| `tools/router_diag.lua` | 路由器上运行的菜单树诊断脚本 |

`syntaxcheck.py` 需要 `pip install lupa`，`jscheck.py` 需要 Node.js；`build_ipk.py` 与
`mkpo.py` 只用 Python 标准库。

## 安全说明

- 所有写操作（保存、登录、登出、服务、连接、防火墙、安装/更新/卸载）均为 POST，并在控制器
  里校验 LuCI 会话的 `token`；重复出现在 query 与 body 的同名参数会被 `luci.http` 收成表，
  `api()` 会取最后一个值再分派。
- 命令参数统一用单引号转义；主机名/端口/状态文件路径/用户组（还要在 `/etc/group` 里存在）
  都做了校验；软件源地址只允许 `http(s)://`。
- 防火墙改动按 `/etc/tailscale-luci.state` 可精确撤销，不碰固件原有的 zone/network。

## 相关文档

- [节点设置说明](docs/node-preferences.md)：每个选项的含义、典型场景与确认方法

## 许可

[Apache-2.0](LICENSE)

## 致谢

- [Tokisaki-Galaxy/luci-app-tailscale-community](https://github.com/Tokisaki-Galaxy/luci-app-tailscale-community)：
  界面功能与交互的参考
- [GuNanOvO/openwrt-tailscale](https://github.com/GuNanOvO/openwrt-tailscale)：Tailscale
  精简构建与 opkg 软件源，一键安装步骤来自其文档
- OpenWrt LuCI：`po2lmo.c` / `template_lmo.c` 的 lmo 格式与 `sfh_hash` 是
  `tools/po2lmo.py` 的对照实现
