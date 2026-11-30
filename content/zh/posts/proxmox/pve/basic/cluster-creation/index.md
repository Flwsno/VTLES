+++
series = ["PVE7"]
series_order = 4
summary = "把单台 PVE 服务器变成单节点集群，并配置防火墙"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve"]
weight = 12
featureImage = "https://calabruix.es/posts/proxmox/pve/basic/cluster-creation/featured.webp"
title = "创建 Proxmox 集群"
date = 2023-08-01
lastmod = 2024-09-21
description = "把单台 PVE 服务器变成单节点集群，并配置防火墙"
+++

本文带你走完创建集群并完成初始配置的必要步骤。Hetzner 防火墙和 Proxmox 防火墙都会被配置好，以允许集群节点之间、以及节点与 guest 之间所需的流量。

在前面的文章里，我们通过以下步骤为节点搭建了 `10.0.0.0/24` 本地网络：

1.  在每个节点上配置了 `eno1.4003` 接口。
2.  在每个节点上配置了 `/etc/hosts` 文件。
3.  创建了 id 为 `4003` 的 vSwitch，并把节点加入其中。

因此，节点之间应当能在这个网络上互相 ping 通。

## 证书

默认情况下，Proxmox [会安装一张自签名证书](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#sysadmin_certificate_management)。我们则通过 [ACME 协议](https://datatracker.ietf.org/doc/html/rfc8555)（Automatic Certificate Management Environment，自动证书管理环境）使用 [Let's Encrypt](http://letsencrypt.org/) 为节点申请一张有效证书，此后由 Proxmox 自动续期。

> 本节只适用于首次配置新集群的情形。往已有集群添加新节点时请跳过。

### 账户

在台服务器上（尚未创建集群，所以它还不是节点）先配置账户，再配置 challenge 插件。用 WebGUI 进入 `Datacenter > ACME` 菜单，用顶部的按钮添加账户：

-   账户名：`<somename>`，例如 `calabruix`。
-   邮箱：`<youremail>`，例如 `[[email protected]](https://calabruix.es/cdn-cgi/l/email-protection)`。
-   ACME 目录：`Let's Encrypt V2`（生产环境）。

接受服务条款并点击 `Register`。

### Challenge 插件

默认的 challenge 插件是已装好的 `HTTP`。要让它生效，必须满足以下条件：

-   节点的 80 端口需要能从互联网访问（也就是说要加一条防火墙规则）。
-   80 端口上不能有其他监听者。
-   所请求的子域名（例如 `proxmox1.publicdomain.com`）需要解析到节点的公网 IP。

可选：如果你用 Cloudflare，可以在 `Challenge Plugins` 区域正下方的 `Add` 按钮添加一个基于 DNS 的额外 challenge：

-   插件 id：`cloudflare`
-   验证延迟：30
-   DNS API：`Cloudflare Managed DNS`
-   账户 id：`[..]`
-   Token：`[..]`
-   Zone id：`[..]`（可选）

账户 id 与 zone id 可以在 [Cloudflare 控制台](https://dash.cloudflare.com/)里 `publicdomain.com` 域名概览页的右下角复制。API token 可以在用户资料的 [API Tokens 菜单](https://dash.cloudflare.com/profile/api-tokens)里（以细粒度权限）获取。

### 签发证书 {#issuing-the-certificate}

在主菜单里选择服务器 `proxmox1`，进入 `System > Certificates` 菜单，在 `ACME` 区域用 `Add` 按钮添加证书申请数据：

-   Challenge 类型：`DNS` 或 `HTTP`
-   插件：`cloudflare`（如果选择了 DNS challenge）
-   域名：`proxmox1.publicdomain.com`

仍然在该界面的 `ACME` 区域，点击 `Using account` 旁的 `Edit` 按钮选择账户，选中此前创建的账户（例如 `Calabruix`），点 `Apply`。最后点 `Order Certificates Now`。

流程会依次完成：

1.  校验域名所有权。
2.  发送 CSR（证书请求）。
3.  等待证书签发。
4.  安装证书并重启 PVE Proxy。

流程结束后，需要关闭浏览器标签、重新打开一个，才能用新证书访问 WebGUI。

> Proxmox 会自动负责证书续期。

遗憾的是，通配证书无法通过界面签发，所以等每个节点加入集群之后，都要各自重复一遍这个过程。

# 创建集群

集群将在第一个节点上创建，然后第二、第三个节点加入。下面的命令会在第一个节点上创建集群并生成必要的配置文件。

通过 `https://proxmox1.<publicdomain.com>:8006/` 访问第一个节点的 WebGUI，用 root 用户登录：

-   用户名：`root`
-   密码：`<yourpassword>`
-   Realm：`Linux PAM standard authentication`
-   语言：`English - English`（默认）

创建集群：进入 `Datacenter > Cluster`，点击 `Create cluster`，填入：

-   集群名：`<clustername>`
-   集群网络：从列表中选择节点私有地址 `10.0.0.1`。

点 `Create` 并等待完成。此刻这台服务器已经是一个单节点集群的节点了。

也可以从终端执行下面的命令创建集群：

```bash
pvecm create <clustername>
```

其中 `<clustername>` 是你的集群名，例如 `calabruix` 或 `staging`。

# 双因素认证

为进一步提升安全性，建议为 root 用户启用双因素认证（2FA）。可以通过 WebGUI 进入 `Datacenter > Users > Two Factor` 菜单，点击 `Add: TOTP` 按钮，按常规步骤完成。

> 要让 2FA 生效，所有节点上的软件版本必须完全一致。

## Hetzner 防火墙

[Hetzner 防火墙](https://docs.hetzner.com/robot/dedicated-server/firewall/)只处理入站流量，其规则在处理到达我们 Proxmox 安装的报文之前就已生效，包括经过 vSwitch（VLAN）的报文，也包括公网 IP 子网。

它是第二层防护，但不能抵御 DDoS 攻击。对此 Hetzner 提供了[自动化系统](https://www.hetzner.com/unternehmen/ddos-schutz)，始终启用并包含在服务器费用里。

规则数量上限是 10 条，第 11 条规则用于丢弃所有此前未被允许的入站流量。在控制面板的[防火墙模板](https://robot.hetzner.com/firewall/templateIndex)页面用 `New template` 按钮创建模板，把下面的建议按需调整：

-   名称：`Proxmox VE`
-   默认使用：`Yes`
-   过滤 IPv6 报文：`No`
-   Hetzner 服务（入站）：`Yes`

| # | 名称 | 源 IP | 目标 IP | 源端口 | 目标端口 | 协议 | TCP flags | 动作 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Ping |  |  |  |  | icmp |  | accept |
| 2 | Proxmox WebGUI |  |  |  | 8006 | tcp |  | accept |
| 3 | OpenSSH |  |  |  | 2001-2010 | tcp |  | accept |
| 4 | HTTP |  |  |  | 80,443 | \* |  | accept |
| 5 | Proxmox 宿主机 | `10.0.0.0/24` | `10.0.0.0/24` |  |  | \* |  | accept |
| 6 | Proxmox guest | `192.168.0.0/16` | `192.168.0.0/16` |  |  | \* |  | accept |
| 7 | 公网子网 |  | `v4.public.ip.subnet/28` |  |  | \* |  | accept |
| 8 | 临时端口范围 [1](#fn:1) |  |  |  | 32768-65535 | tcp | ack | accept |

在控制面板的[服务器列表](https://robot.hetzner.com/server)里，通过每台服务器的 `Firewall` 标签页选中并应用该模板。

> 上面的规则集允许所有发往浮动公网 IP 地址的流量，也就是说它只由 [PVE 防火墙](https://pve.proxmox.com/wiki/Firewall)过滤。等集群里所有服务都搭好之后，最好重新审视一下第 7 条规则。

## Proxmox 防火墙

[Proxmox VE 防火墙](https://pve.proxmox.com/pve-docs-7/chapter-pve-firewall.html)允许为集群内所有宿主机，以及虚拟机和容器配置防火墙规则。宏、安全组、IP 集和别名等特性让这件事更容易。

所有防火墙相关配置都存放在 Proxmox 集群文件系统 `/etc/pve/` 中，因此这些文件会自动分发到所有集群节点，`pve-firewall` 服务会在配置变更时自动更新底层 *iptables* 规则。由于基于 *iptables* 的防火墙服务在每个集群节点上运行，它让虚拟机之间具备完整的隔离。

PVE 防火墙把网络划分为两个逻辑区域：

-   **Hosts**：进出集群节点的流量。
-   **Guests**：进出虚拟机或容器的流量。

默认情况下，防火墙在数据中心与 guest 层面是禁用的，在节点层面是启用的。可以进入 `Datacenter > Firewall > Options` 菜单确认。

```ini
# /etc/pve/firewall/cluster.fw
[OPTIONS]

enable: 1
```

当防火墙在数据中心层面被禁用时，即使在节点层面启用也依然保持禁用。要为某个节点启用防火墙，必须先在数据中心层面启用。要为某个 guest 启用防火墙，必须先在数据中心和节点两个层面都启用。

```ini
# /etc/pve/nodes/<node>/firewall/host.fw
[OPTIONS]

enable: 1
```

> 注意：节点层面的防火墙默认就是启用的，所以除非你先禁用，否则文件里不会出现 `enable` 选项。

默认策略是接受所有出站流量、丢弃所有入站流量。

### IP 别名

IP 别名让我们把一个 IP 地址或子网关联到一个名字上。之后就能在 IP 集定义以及防火墙规则的源/目标属性里引用这些名字。例如，我们可以为一些已经规划好的 guest 创建几个别名。

```ini
# /etc/pve/firewall/cluster.fw

[ALIASES]

ipv4_private_ansible1 192.168.0.1 # Ansible Controller
ipv4_private_nginx1 192.168.0.2 # NGINX 1
ipv4_private_nginx2 192.168.0.3 # NGINX 2
ipv4_public_nginx1 v4.floating.ip.1 # NGINX 1
ipv4_public_nginx2 v4.floating.ip.2 # NGINX 2
ipv4_public_office v4.office.ip.addr # Work office
```

> Proxmox 会自动定义一个名为 `localnet` 的别名来表示本地网络。用 `pve-firewall localnet` 命令可以看到它被赋的值。

IPv4 与 IPv6 别名要在 `Datacenter > Firewall > Alias` 菜单分别添加，因此上面的命名带前缀。

### IP 集

IP 集让我们把若干别名或子网关联到一个名字上。之后就能在防火墙规则的源/目标属性里引用这些名字。例如，我们可以创建两个分别命名为 `private_webservers` 和 `public_webservers` 的 IP 集，各自包含对应的别名。

```ini
# /etc/pve/firewall/cluster.fw

[IPSET private_webservers] # NGINX guests

ipv4_private_nginx1
ipv4_private_nginx2

[IPSET public_webservers] # NGINX guests

ipv4_public_nginx1
ipv4_public_nginx2
```

由管理员**手工**创建时，以下三个 IP 集具有特殊含义：

| 名称 | 说明 | 区域 |
| --- | --- | --- |
| `management` | 允许其中的 IP 执行管理操作（WebGUI、SSH） | Hosts |
| `blacklist` | 屏蔽特定 IP 地址 | Hosts、guests |
| `ipfilter-netX` | 用于每个 guest 的防火墙，防止 IP 欺骗 | Guests |

添加之后，它们会出现在 `/etc/pve/firewall/cluster.fw` 文件中：

```ini
# /etc/pve/firewall/cluster.fw

[IPSET management]
ipv4_public_office

[IPSET blacklist]
some.funny.ip.address
another.funny.ip.address

[IPSET ipfilter-net0] # Only allow IPs from the private network on net0
192.168.0.0/16
```

对于配置了 IP 地址的容器，`ipfilter-netX` 集（如果存在，或通过 guest 的 `Firewall > Options` 标签里的通用 `IP Filter` 选项被激活）会隐式包含其关联的 IP 地址。如果某个接口存在这样的集合，那么任何源 IP 与该接口对应 ipfilter 集不匹配的出站流量都会被丢弃。

### 安全组

安全组是在集群层面定义的一组规则集合，可以用于所有 guest 的规则中。例如，我们可以创建一个名为 `webserver` 的安全组，其中包含开放 HTTP 与 HTTPS 端口的规则。

```ini
# /etc/pve/firewall/cluster.fw

[group webserver] # Default rules for web servers

IN HTTP(ACCEPT) -log nolog # Allow HTTP traffic
IN HTTPS(ACCEPT) -log nolog # Allow HTTPS traffic
IN ACCEPT -p udp -dport 443 -log nolog # Allow HTTP/3 traffic
```

然后就可以把这个组加到某个 guest 的防火墙里：

```ini
# /etc/pve/firewall/<VMID>.fw

[RULES]
GROUP webserver -i net0 # Allow access to NGINX from guests
GROUP webserver -i net1 # Allow access to NGINX from the Internet
```

### 配置

目前，安装完成后有以下地址与端口上有服务在监听：

| 服务 | 说明 | 地址 | 端口 | 协议 |
| --- | --- | --- | --- | --- |
| `pvedaemon` | Proxmox VE API 守护进程 | `127.0.0.1` | 85 | TCP |
| `master` | Postfix | `127.0.0.1` | 25 | TCP |
| `init` | RPC bind | `0.0.0.0` | 111 | TCP、UDP |
| `sshd` | Secure SHell | `v4.static.ip.1` | 2001 | TCP |
| `sshd` | Secure SHell | `v4.static.ip.1` | 22 | TCP |
| `pveproxy` | Web 界面 | `0.0.0.0` | 8006 | TCP |
| `spiceproxy` | <abbr title="独立计算环境简单协议">SPICE</abbr> [2](#fn:2) | `0.0.0.0` | 3128 | TCP |
| `corosync` | 集群引擎 [3](#fn:3) | `10.0.0.1` | 5405 | UDP |

不过，这份端口清单还需要补充：

| 服务 | 说明 | 地址 | 端口 | 协议 |
| --- | --- | --- | --- | --- |
| `QEMU` | VNC Web 控制台 | `v4.static.ip.1` | 5900-5999 | TCP、Websocket |
| `corosync` | 集群引擎 | `10.0.0.1` | 60000-60050 | UDP |
| `QEMU` | 在线迁移 | `10.0.0.1` | 5900-5999 | TCP |

在往集群添加新节点之前，我们先在唯一的节点 `proxmox1` 上通过 Web 界面做一次基础的防火墙配置。

用 `Datacenter > Firewall > Alias` 菜单创建别名：

-   为每个节点。
-   为我们工作场所的 IP 地址。
-   按私有网段，供将来使用（可选）。

| 名称 | IP/CIDR | 备注 |
| --- | --- | --- |
| `ipv4_public_proxmox1` | `v4.static.ip.1` | Proxmox 1 |
| `ipv4_public_proxmox2` | `v4.static.ip.2` | Proxmox 2 |
| `ipv4_public_proxmox3` | `v4.static.ip.3` | Proxmox 3 |
| `ipv4_public_office` | `v4.office.ip.addr` | 工作场所 |
| `ipv4_link_local_169` | `169.254.0.0/16` | RFC3927 |
| `ipv4_private_10` | `10.0.0.0/8` | RFC1918 |
| `ipv4_private_172` | `172.16.0.0/12` | RFC1918 |
| `ipv4_private_192` | `192.168.0.0/16` | RFC1918 |
| `ipv4_shared_100` | `100.64.0.0/10` | RFC6598 |

> 稍后我们会为 guest 添加别名。

用 `Datacenter > Firewall > IPSet` 菜单创建 IP 集：

-   为私有网络。
-   为 Hetzner 的系统监控。
-   为集群节点的公网地址，使用此前创建的别名。
-   为管理用 IP 地址。

| 名称 | 备注 | 别名 |
| --- | --- | --- |
| `management` | 管理 IP | `ipv4_public_office` |
| `private_hosts` | 宿主机 | `ipv4_private_10` |
| `private_guests` | Guest | `ipv4_private_192` |
| `public_hetzner_sysmon` | Hetzner SysMon | `188.40.24.211`、`213.133.113.82`、`213.133.113.83`、`213.133.113.84`、`213.133.113.86` |
| `public_hosts` | 宿主机 | `ipv4_public_proxmox1`、`ipv4_public_proxmox2`、`ipv4_public_proxmox3` |

如果我们启用防火墙，发往所有宿主机的流量默认被阻断，唯一的例外是 8006 端口的 Web 界面和 22 端口的 OpenSSH——而且仅限来自本地网络以及 `management` IP 集中的 IP 地址。

最后，用 `Datacenter > Firewall` 菜单创建规则：

-   允许节点之间互相 ping。
-   允许 guest 之间互相 ping。
-   允许从任意位置 ping（可选）。
-   允许不仅从管理 IP 访问 WebGUI（可选）。
-   允许 [Hetzner 服务器监控](https://docs.hetzner.com/robot/dedicated-server/security/system-monitor/)发起 ping（可选）。
-   允许通过 SSH 连接集群节点的公网静态 IP。

| 类型 | 动作 | 宏 | 接口 | 协议 | 源 | 源端口 | 目标 | 目标端口 | 备注 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| in | ACCEPT | Ping |  |  | `+public_hetzner_sysmon` |  | `+public_hosts` |  | 允许来自 Hetzner SysMon 的 ping |
| in | ACCEPT | Ping |  |  | `+private_hosts` |  | `+private_hosts` |  | 允许节点之间 ping |
| in | ACCEPT | Ping |  |  | `+private_guests` |  | `+private_guests` |  | 允许 guest 之间 ping |
| in | ACCEPT |  |  | tcp |  |  | `+public_hosts` | 8006 | 允许从任意位置访问 WebGUI |
| in | ACCEPT |  |  | tcp |  |  | `+public_hosts` | 2001:2010 | 允许外部 SSH 访问节点 |

这些规则你需要按自己的需求调整。比如，你可能想加一条规则，允许某个外部在线状态监控方案访问 WebGUI 以便做 HTTP 检查。

> 我们不需要添加允许节点之间（`10.0.0.0/24` 子网）SSH 流量的规则，因为 PVE 防火墙会自动设置。

如果你想让通过 SSH 访问节点的规则更明确，可以在每个节点上通过 `Datacenter > Node > Firewall` 添加下面这条规则，端口按节点调整：

| 类型 | 动作 | 宏 | 接口 | 协议 | 源 | 源端口 | 目标 | 目标端口 | 备注 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| in | ACCEPT |  |  | tcp |  |  |  | 2001 | 允许外部 SSH 访问节点 |

> 此前我们已经把 SSH 守护进程配置为在其公网 IP 上监听 2001 及之后的端口。

在启用防火墙之前，先与其中一台 Proxmox VE 宿主机建立 SSH 连接，这样万一出问题你仍然能访问主机；然后用 `Datacenter > Firewall > Options > Firewall` 菜单在数据中心层面启用防火墙。

后续还会在 guest 层面添加更多防火墙规则，以允许从特定位置访问特定服务。

### 默认规则

有些流量会被默认防火墙配置自动过滤。这起到保护作用，防止把自己锁在外面。

在数据中心层面，如果输入或输出策略设为 `DROP` 或 `REJECT`，以下流量对集群中所有宿主机仍然放行：

| 协议 | 说明 |
| --- | --- |
| Any | 经过回环接口的流量 |
| Any | 已建立的连接 |
| <abbr title="互联网组管理协议">IGMP</abbr> | 管理多播组成员关系 |
| TCP | 从 `management` IPSet 到 8006 端口（WebGUI） |
| TCP | 从 `management` IPSet 到 5900-5999 端口段（VNC Web 控制台） |
| TCP | 从 `management` IPSet 到 3128 端口（SPICE 代理） |
| TCP | 从 `management` IPSet 到 22 端口（SSH） |
| UDP | 从集群网络到 5405-5412 端口段（Corosync） |
| UDP | 集群网络内的多播流量 |
| ICMP | 类型 3（目标不可达）、4（拥塞控制）或 11（超时） |

不过，以下流量会被丢弃，而且即使启用了日志也不会记录：

| 协议/模式 | 说明 |
| --- | --- |
| TCP | 连接状态非法的连接 |
| 广播 [4](#fn:4) | 与 corosync 无关的，即不经过 5405-5412 端口 |
| 多播 [5](#fn:5) | 与 corosync 无关的，即不经过 5405-5412 端口 |
| 任播 [6](#fn:6) | 与 corosync 无关的，即不经过 5405-5412 端口 |
| TCP | 发往 43 端口（WHOIS）的流量 |
| UDP | 发往 135（<abbr title="远程过程调用">RPC</abbr> 端点映射器）和 445（<abbr title="服务器消息块">SMB</abbr>）端口的流量 |
| UDP | 发往 137-139 端口段（<abbr title="网络基本输入输出系统">NetBIOS</abbr>）的流量 |
| UDP | 从源端口 137（NetBIOS 名称服务）到 1024-65535 端口段的流量 |
| UDP | 发往 1900 端口（<abbr title="简单服务发现协议">SSDP</abbr>）的流量 |
| TCP | 发往 135、139 和 445 端口的流量（见上） |
| UDP | 源端口为 53（<abbr title="域名系统">DNS</abbr>）的流量 |

在 guest 层面，如果输入或输出策略设为 `DROP` 或 `REJECT`，则会丢弃或拒绝发往 guest 的全部流量，除 <abbr title="动态主机配置协议">DHCP</abbr>、<abbr>NDP</abbr>、路由器通告、<abbr title="介质访问控制">MAC</abbr> 与 IP 过滤（取决于集合配置）之外。丢弃/拒绝报文的规则从数据中心继承，而宿主机可接受的入站/出站流量例外并不适用。

### 日志

默认情况下，防火墙规则过滤流量的日志全部关闭。要启用日志，需要在 `Firewall > Options` 菜单里设置入站或出站流量的 loglevel。这可以按宿主机、也可以按 guest 分别设置。

启用后，Proxmox VE 标准防火墙规则的日志输出可以在 `Firewall > Log` 菜单查看。不过，标准规则只会记录一部分被丢弃或拒绝的报文。

## ZFS 池

<abbr title="Zettabyte 文件系统">ZFS</abbr> 是一个现代的开源文件系统与逻辑卷管理器，面向可扩展性、数据完整性和简化的存储管理。与传统文件系统不同，ZFS 把以下能力整合进一个统一的系统：

-   卷管理。
-   高级 RAID（软件定义冗余）。
-   快照。
-   压缩。
-   内置校验和。

集群的每个节点应当有一对 <abbr title="固态硬盘">SSD</abbr>，安装时做 <abbr title="独立磁盘冗余阵列">RAID</abbr> 1，用来承载操作系统，同时也为容器和虚拟机提供空间。如果还有额外的 <abbr title="硬盘">HDD</abbr> 或 SSD，我们可以在上面建立 ZFS 池，为 Proxmox 集群享受这个文件系统带来的额外能力，其中最重要的几项是：

1.  给 <abbr title="虚拟机">VM</abbr> 分配虚拟磁盘、给 <abbr title="Linux 容器">LXC</abbr> 分配子卷时的精简置备（thin provisioning）。
2.  无需管理分区，因为 ZFS 把卷管理、文件系统和 RAID 功能整合进单一栈。
3.  近乎零存储开销的即时快照与克隆。
4.  内置压缩（LZ4），在极小的 CPU 影响下将存储占用降低约 2-3 倍，提升有效 I/O 吞吐。
5.  自适应读缓存（ARC）优化内存使用。可选地，基于 SSD 的 <abbr title="二级自适应替换缓存">L2ARC</abbr> 能为 HDD 池提升读性能 [6](#fn:6)。

置备（provisioning）一般指把资源或服务提供给用户、系统或应用的过程。在我们当前的语境里，置备说的是如何为虚拟磁盘分配存储空间。ZFS 默认使用精简置备，即它会预留所请求的空间，但不立即占用物理空间。这带来三个关键好处：

-   空间效率。当你创建一个 100GB 的虚拟磁盘（zvol）时，ZFS 会预留，但不会立刻消耗 100GB 的物理空间。
-   动态增长。只有在 guest 实际写入数据时，才会逐步分配物理存储。
-   超额分配。你可以安全地分配超过物理容量的虚拟存储（例如在 1TB 的池上给 guest 分配总计 2TB）。

我们在安装 Proxmox 时已经装了 `zfsutils-linux` 包，所以 `zfs` 内核模块应当已加载。因此，在 WebGUI 里，如果有空闲磁盘，可以直接进入该节点的 `Disks > ZFS` 菜单，点击 `Create ZFS` 按钮，填写必要信息：

-   名称：`zfspool` [7](#fn:7)
-   RAID 级别：Mirror
-   压缩：on
-   ashift：12

从下方列表中选择两块磁盘（例如 `/dev/sda` 和 `/dev/sdb`），点击 `Create`。如果你保留了 `Add storage` 复选框的勾选，它还会被加入 Proxmox VE 的存储，在 `Datacenter > Storage` 里可用。

最后关于 ZFS ARC：为了保证 ARC 的效率，理想情况下每 TB 存储分配约 1GB 的 <abbr title="随机存取存储器">RAM</abbr>。假设我们的节点有 2 块 8TB HDD 分给 ZFS 池，那么目标就是 8GB 内存，通过 `/etc/modprobe.d/zfs.conf` 配置文件设置：

```ini
options zfs zfs_arc_max=8589934592
options zfs zfs_arc_min=4294967296
```

改动需要重启服务器才能生效。

---

1.  可以在任意节点上执行 `sysctl net.ipv4.ip_local_port_range` 来查看 Proxmox 安装的临时端口范围。[↩︎](#fnref:1)
    
2.  Proxmox VE 用于提供虚拟机访问的一种远程显示系统。[↩︎](#fnref:2)
    
3.  Proxmox VE 用来协调多个节点的[集群管理](https://pve.proxmox.com/wiki/Cluster_Manager)工具。[↩︎](#fnref:3)
    
4.  在广播中，单个报文被发送到网段上的所有设备。这是一对多通信。[↩︎](#fnref:4)
    
5.  多播把报文发送给特定的一组设备，而不是网络上所有设备。这是一对组通信。[↩︎](#fnref:5)
    
6.  任播把报文投递给候选接收者组中*最近的*那个成员。这是一对最近通信，通常用于优化投递、降低延迟。[↩︎](#fnref:6) [↩︎](#fnref1:6)
    
7.  确保所有 ZFS 池在集群各节点上使用相同的名称。[↩︎](#fnref:7)
