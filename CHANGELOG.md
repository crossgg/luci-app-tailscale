# Changelog

## CI

- 修复 SDK job 在新版 runner 上的前置检查失败：改用 `ubuntu:22.04` 容器 + Python 3.10
  （含 distutils）+ `python-is-python3`
- `on` 只保留 `push.tags: ['v*']` 与 `workflow_dispatch`（版本可填），普通分支推送不构建；
  新增 `release` job 在打 tag 时自动建 GitHub Release 并上传 ipk 与 `SHA256SUMS`
- 新增 `tools/ci_version.py`：把 tag 或手动输入的版本号同步写入 Makefile 与 build_ipk.py
- `python` job 的 artifact 也包含 `SHA256SUMS`

## CI

- 版本改为环境变量注入 `LUCI_TAILSCALE_VERSION`：从 tag 或 workflow_dispatch 输入解析，
  构建不再修改仓库文件；`Makefile` 的 `PKG_PO_VERSION:=$(PKG_VERSION)` 让 i18n 包与主包同版本
- 修正 SDK job 只调用一次 `make package/custom/luci-app-tailscale-lua/compile`（luci.mk 会
  同时产出主包和 i18n 包），修复 `No rule to make target '.../luci-i18n-.../compile'`
- `tools/ci_version.py` 退化为纯解析脚本，不再改写 Makefile 与 build_ipk.py

## 1.0.0-10

- 修复状态页开机自启状态显示：`nixio.fs.glob` 返回迭代器而非表，`enabled()` 之前恒为 false
- 开机自启统一以 `/etc/rc.d/S*tailscale` 软链为唯一事实来源，UCI `settings.enabled` 仅作镜像：
  状态页与基本设置共用 `ts_set_enabled()`，两处显示与修改完全同步
- 修复 CBI `enabled` 缺省时点「保存并应用」会误停服务的 bug；「启用」只管开机自启，
  不再影响当前运行状态（服务启停请用状态页按钮）
- `tailscale-install` 安装/更新时同步写 UCI `enabled=1`

## 1.0.0-9

- 基本设置（CBI）在 `/etc/config/tailscale` 缺失或没有 `settings` 段时自动补建默认值，
  避免页面只剩一行说明、表单不显示
- `tailscale-install` 的 install/update 同样确保 `settings` 段存在，且把 `fw_mode`
  写成 `iptables`（解决 nftables 缺 `nft_chain_nat` 导致的 postrouting 链错误）
- 登录超时时把 `/tmp/tailscale-login.log` 末尾直接显示在状态页，便于定位
  controlplane 超时等错误

## 1.0.0-8

- 新增根目录 `install.sh` 一键安装/卸载脚本：通过 GitHub API 取最新 Release 资产，
  支持 `SHA256SUMS` 校验、`--with-tailscale`、`--no-i18n`、`--version`、`--url`、
  `--local`、`--uninstall` 与 `--uninstall-tailscale`（单独开关）
- `tools/build_ipk.py` 输出 `dist/SHA256SUMS`
- 新增 `docs/node-preferences.md`：节点设置逐项含义、开启/关闭时机、典型场景与验证方法
- `Makefile` 与 ipk control 的 Maintainer/URL 改为 crossgg

## 1.0.0-7

- 日志页增加按钮：暂停/继续自动刷新、清屏（只显示清屏之后的日志，时间存 localStorage）、
  显示全部、复制；清屏只影响页面显示，不动系统日志缓冲区

## 1.0.0-6

- 暗色模式适配：路由候选框、提示文字、成功/错误提示、`<pre>` 输出等改用主题 CSS 变量
  （`--borderColor`、`--inputbgColor`、`--inputtextColor`）与 `--ts-ok` / `--ts-err` /
  `--ts-dim`（`body[data-theme=dark]` 下自动换亮色）；路由候选框背景改为透明
- 子网路由候选过滤 `/32` 主机路由，只显示可通告的带掩码网段

## 1.0.0-5

- 修复 `prefs.htm` 被写成 CRLF 导致 LuCI 模板解析失败（unfinished string）
- `tools/syntaxcheck.py` 增加检查：发布文件中出现回车符直接报错
- `Makefile` 统一为 LF 行尾

## 1.0.0-4

- 防火墙改回方案 A：独立的 `tailscale` zone（`device tailscale0`、ACCEPT、masq、
  mtu_fix）+ `lan→tailscale`、`tailscale→lan`、`tailscale→wan`
- 主包加入与 `luci.mk` 默认相同的 `postinst`：安装时清 `/tmp/luci-indexcache`、
  `/tmp/luci-modulecache/` 并 HUP rpcd（修复升级后旧模板报错）
- GitHub Actions 增加 `python` 构建 job（不下载 SDK），保留 `sdk` job 做 `luci.mk` 验证

## 1.0.0-3

- 基本设置改为 zerotier 风格的 CBI `Map`（`enabled` / `port` / `fw_mode` / `state_file` /
  `group` / `log_stdout` / `log_stderr`），`fw_mode` 默认 `iptables`
- 节点设置拆成独立的 `prefs.htm`
- 防火墙改为挂固件 `vpn` zone（方案 B，1.0.0-4 已改回 A），新增 `fwstatus` 与还原功能
- 一键安装/更新/卸载 GuNanOvO 版 Tailscale（opkg 源 + 公钥，`/usr/libexec/tailscale-install`）
- 本地 `tools/po2lmo.py` 生成 `tailscale.zh-cn.lmo`，新增 i18n 包
- 状态页增加“连接/断开”（`tailscale up` / `tailscale down`）
- 修复防火墙按钮 `unknown action`：query 与 body 重复的 `action` 参数被解析成表

## 1.0.0-2

- `build_ipk.py` 改为使用构建当时的 mtime，避免索引缓存不失效

## 1.0.0-1

- 首个版本：Lua LuCI 界面（状态 / 设置 / 防火墙 / 日志）
