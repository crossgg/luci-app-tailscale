# 节点设置（Node Preferences）说明

「节点设置」页里所有选项都通过 `tailscale set` 写入 **tailscaled 自己的状态文件**
（默认 `/etc/tailscale/tailscaled.state`），点保存后立即生效、重启后保留。

它和「基本设置」不是一回事：

| 页面 | 存哪里 | 生效方式 |
|---|---|---|
| 基本设置 | `/etc/config/tailscale`（UCI） | 由 `/etc/init.d/tailscale` 读取，保存后重启服务 |
| 节点设置 | tailscaled 状态文件（非 UCI） | `tailscale set` 即时生效，不重启服务 |

也就是说，节点设置改的是**这台机器在 Tailscale 网络里的行为**，和守护进程怎么启动无关。

## 逐项含义

| 选项 | 对应 CLI | 含义 | 何时开启 | 何时关闭 / 注意 |
|---|---|---|---|---|
| 接受子网路由 | `--accept-routes` | 本机接受其他节点通告的网段，路由表里会多出这些路由 | 要用**本机**访问别的节点分享出来的子网（例如另一处 LAN、公司网段） | 默认关。与本机 LAN 网段重叠时会引入冲突路由，需要留意 |
| 接受 DNS | `--accept-dns` | 使用 tailnet 下发的 DNS 配置（MagicDNS / split DNS），tailscaled 会去改 `/etc/resolv.conf` | 需要 MagicDNS 按机器名解析、或 tailnet 有 split DNS 规则 | 在 OpenWrt 上会与 dnsmasq/odhcpd 争抢 `/etc/resolv.conf`，出现「`System DNS config not ideal. /etc/resolv.conf overwritten.`」或解析异常时建议关掉，DNS 继续交给 dnsmasq |
| 通告为出口节点 | `--advertise-exit-node` | 把本机声明为可供其他节点使用的出口节点 | 想让别的设备经这台路由器上网（例如出差时把流量带回家） | 需在 Tailscale 管理后台批准才真正生效；本机承担全部转发流量和性能开销，别随手开 |
| 通告子网路由 | `--advertise-routes` | 告诉 tailnet「我能到达这些网段」，让其他节点可以访问本机后面的 LAN | 想从外面访问路由器下的设备（NAS、电脑、摄像头等） | 勾选列表里自动探测到的直连网段（例如 `10.0.0.0/24`），或手动填 CIDR；**不要**把 tailnet 自己的 `100.64.0.0/10` 或 `/32` 主机路由通告出去；需在后台批准，且建议先点「防火墙 → 配置防火墙」 |
| 出口节点 | `--exit-node` | 指定**本机**使用哪个节点作为出口，本机所有上网流量经它转发 | 想让路由器自身的流量走另一台设备出去 | 默认「无」。选了之后路由器所有出站流量都会改变路径，`--exit-node-allow-lan-access` 决定是否还能直连本地 LAN |
| 使用出口节点时允许访问 LAN | `--exit-node-allow-lan-access` | 使用出口节点时，仍允许直接访问本机所在局域网 | 选了出口节点，同时还要能连本地 LAN 设备 | 只在设置了出口节点时有意义；会多放通本地网络访问，按需开启 |
| 屏蔽入站连接 | `--shields-up` | Shields Up，拒绝 tailnet 内所有指向本机的入站连接 | 临时接入不可信网络、或明确不需要被别的节点访问 | 开启后别人连本机的 SSH、HTTP、Tailscale SSH 都会被挡，别和「远程管理」需求同时开 |
| Tailscale SSH | `--ssh` | 运行 tailscaled 自带的 SSH 服务器 | 想直接用 `ssh <机器名>` 经 tailnet 登录本机，免开 WAN 端口 | 与系统 dropbear 是两套服务；谁能登录由 tailnet 的 SSH ACL 策略控制 |
| 禁用 SNAT | `--snat-subnet-routes=false`（界面勾选＝禁用） | 通告子网路由时不做源地址伪装 | 需要 LAN 里的设备看到 tailnet 客户端的真实 IP（做审计、ACL、按源 IP 放行） | 默认**不勾**（启用 SNAT）。禁用后 LAN 设备必须配回程路由指向这台路由器，否则回包回不来；普通家用场景不用动 |
| 主机名 | `--hostname` | 覆盖在 tailnet 里显示的设备名（同时也是 MagicDNS 名的一部分） | 系统主机名不好认、或想给这台路由器起个固定名字 | 留空＝沿用系统主机名；改名字后管理后台与 MagicDNS 里同步变化 |

## 四个典型场景

### 场景 1：只是把路由器加入 tailnet

默认全部关掉即可，只需在状态页登录。此时能访问路由器本机，别的设备也访问不到路由器后面的 LAN。

### 场景 2：手机/笔记本在外面访问家里 LAN 设备

1. 「节点设置」→「通告子网路由」勾选 `10.0.0.0/24`（按实际网段），保存
2. 「防火墙」→「配置防火墙」，建好 `tailscale` zone 和三条 forwarding
3. Tailscale 管理后台 → Machines → 这台路由器 → Edit route settings → 批准 `10.0.0.0/24`
4. 手机/笔记本上打开「接受子网路由」（客户端的 “Use Tailscale subnets” / `--accept-routes`）
5. 验证：`tailscale ping 10.0.0.x` 或直接访问 `http://10.0.0.x`

这个场景**不需要**开「通告为出口节点」，也不需要客户端设置出口节点。

### 场景 3：出差时让笔记本的全部流量走家里

1. 「节点设置」→「通告为出口节点」开启，保存
2. 管理后台批准本机为出口节点
3. 笔记本上把出口节点选为这台路由器；若还要同时访问家里 LAN，勾上「使用出口节点时允许访问 LAN」

此时笔记本的全部上网流量都经家里路由器出去，带宽与延迟取决于家里上行。

### 场景 4：路由器本机要访问另一处 tailnet 子网

在「节点设置」里开启「接受子网路由」即可；对端需已「通告子网路由」并在后台批准。若两边网段冲突（都是 `192.168.1.0/24`），不要同时开。

## 常见误区

- **「接受」与「通告」是反方向**：接受＝我学别人的路由；通告＝我把自己的网段告诉别人。
- **「出口节点」与「通告为出口节点」是两件事**：前者是本机**用别人**，后者是本机**给别人用**。
- **后台不批准等于没开**：子网路由和出口节点都需要在 Tailscale 管理后台点批准，仅页面保存不会生效。
- **关掉 SNAT 要配回程路由**：LAN 设备本来把回包交给默认网关，不知道 tailnet 网段怎么走，除非手动加静态路由指向路由器。
- **accept-dns 与 OpenWrt 冲突**：这是 health 提示里最常见的一条，OpenWrt 一般关掉「接受 DNS」更省心。
- **shields-up 会挡住入站管理**：包括 Tailscale SSH。

## 怎么确认生效

在路由器上执行：

```sh
tailscale status
tailscale status --json | grep -E 'RouteAll|AdvertiseRoutes|ExitNode|ShieldsUp|RunSSH|CorpDNS'
```

| 现象 | 说明 |
|---|---|
| `tailscale status` 里本机行出现 `offers exit node` | 出口节点通告已生效（后台批准前不会向其他节点提供） |
| 管理后台 Machines 页显示 Subnet routes 列表 | 子网路由已通告；灰色未批准 = 还差后台批准 |
| 其他节点 `ip route` 中出现 `10.0.0.0/24 dev tailscale0` | 对端「接受子网路由」已生效 |
| `/etc/resolv.conf` 被写入 tailnet DNS | 「接受 DNS」生效；与 dnsmasq 冲突时关掉它 |
