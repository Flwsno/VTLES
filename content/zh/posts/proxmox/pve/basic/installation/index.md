+++
series = ["PVE7"]
series_order = 3
summary = "在 Debian 11 上安装 PVE，配置网络并部署 Fail2ban"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve"]
weight = 9
featureImage = "https://calabruix.es/posts/proxmox/pve/basic/installation/featured.webp"
title = "Proxmox 的安装与配置"
date = 2023-08-01
lastmod = 2024-09-21
description = "在 Debian 11 上安装 PVE，配置网络并部署 Fail2ban"
+++

Proxmox Virtual Environment 7 将安装在现有的 Debian 11 Bullseye 之上，该主机目前配有一块网卡，持有 1 个公网 IPv4 和 1 个 IPv6 地址。

## 准备工作

把 Proxmox 的 APT 仓库加入系统：

```bash
echo "deb http://download.proxmox.com/debian/pve bullseye pve-no-subscription" > /etc/apt/sources.list.d/pve-install-repo.list
wget http://download.proxmox.com/debian/proxmox-release-bullseye.gpg -O /etc/apt/trusted.gpg.d/proxmox-release-bullseye.gpg
```

更新软件包索引：

```bash
apt-get update
```

有备无患：在安装 Proxmox VE 之前手工装上 `ifupdown2`，因为它是 Proxmox APT 镜像里一个比较棘手的依赖。

```bash
apt-get install ifupdown2
dpkg --purge ifupdown
systemctl enable networking.service
```

## Proxmox 软件包

现在可以安装 Proxmox VE 的软件包了。

```bash
apt-get install proxmox-ve open-iscsi zfsutils-linux
```

新的 Proxmox VE 内核应当会被自动选进 GRUB 菜单：

```bash
awk -F\' '/menuentry / {print $2}' /boot/grub/grub.cfg
```

除非你购买了 [Proxmox 订阅](https://www.proxmox.com/en/proxmox-virtual-environment/pricing)，否则请删除安装过程中刚被加入的企业仓库：

```bash
rm /etc/apt/sources.list.d/pve-enterprise.list
```

企业仓库的更新通常滞后于社区仓库，所以再做一次软件包列表更新，并把它们升级到最新版本：

```bash
apt-get update
apt-get dist-upgrade
```

可选：清理已下载软件包的缓存：

```bash
apt-get clean
```

由于 Proxmox 自带固件，安装 `pve-firmware` 和 `pve-edk2-firmware`（它们是 `proxmox-ve` 的依赖）时，系统里原有那些包含固件的软件包应当已被自动移除。按理会被自动移除的例子包括 `firmware-bnx2x`、`firmware-realtek` 和 `firmware-linux-free`。可以用下面的命令确认：

```bash
dpkg --list | grep -e firmware-bnx2x -e firmware-realtek -e firmware-linux-free
```

另外，你可能还想确认 `os-prober`（用于探测磁盘上其他操作系统的工具）也没有被安装：

```bash
dpkg --list | grep os-prober
```

重启：

```bash
reboot
```

重新登录，可选地确认 `kvm` 内核模块已加载：

```bash
lsmod | grep kvm
```

如果没有加载，可以手工加载。Intel CPU 需要加载 `kvm_intel` 模块，AMD CPU 则需要 `kvm_amd`。下面的命令会为你的 CPU 加载对应的模块：

```bash
modprobe kvm
```

可选：移除 Debian 自带的内核，因为已经用不上了：

```bash
apt-get purge linux-image-amd64 'linux-image-5.10*'
```

## 域名服务器

Proxmox VE 要求自己管理 <abbr title="域名系统">DNS</abbr>，不会从 `/etc/network/interfaces` 读取 DNS 设置。任何会自动生成 `/etc/resolv.conf` 的软件包都会导致 DNS 失效，所以请确认 `resolvconf` 和 `rdnssd` 没有被安装：

```bash
dpkg --list | grep -e resolvconf -e rdnssd
```

[Hetzner 的 Installimage](https://docs.hetzner.com/robot/dedicated-server/operating-systems/installimage/) 默认安装的 Debian 会把 Hetzner 的域名服务器静态写进 `/etc/resolv.conf`，所以我们不需要改动。

```text
nameserver 185.12.64.1
nameserver 2a01:4ff:ff00::add:2
nameserver 185.12.64.2
nameserver 2a01:4ff:ff00::add:1 
```

## 网络配置

我们基于虚拟交换机的网络设计将采用桥接模式，优点如下：

-   宿主机对流量透明，不参与路由路径。
-   Guest 可以直接与所分配 IP 地址的网关通信。

按照 [Hetzner 在 Debian 系系统上的网络配置](https://docs.hetzner.com/robot/dedicated-server/network/net-config-debian-ubuntu/)文档，必须使用点对点（point-to-point）配置。原因是独立服务器的主 IP 通常位于 `/26` 或 `/27` 子网，而这一机制可以防止误用他人的 IP 地址（他们的基础设施会丢弃所有目标地址不是网关的以太网帧）。

在每台宿主机上建立所需网桥有两种方式：

-   支持 <abbr title="虚拟局域网">VLAN</abbr> 的网桥。
-   传统网桥。

使用支持 VLAN 的网桥时：

-   宿主机只有一个网桥（`vmbr0`），它通过 `vlan-aware` 和 `vlan-vids` 选项感知所有已配置的 VLAN。
-   每个 guest 的虚拟网卡都接到宿主机唯一的网桥（`vmbr0`）上。
-   每个 guest 的虚拟网卡会被分配一个 VLAN 标签，宿主机网桥透明地支持它。
-   宿主机网桥不检查流经它的数据包，因为添加正确 VLAN 标签是内核（在 guest 一侧）的职责。

使用传统网桥时：

-   宿主机为每个 VLAN 标签各有一个 <abbr title="虚拟局域网">VLAN</abbr> 接口和一个网桥。
-   每个 guest 的虚拟网卡接到宿主机指定的某个网桥上，但不关联 VLAN 标签。
-   VLAN 标签由宿主机一侧的网桥（通过子接口，例如 `eno1.4001`）添加，从而确保经过该网桥的所有流量都被正确打标。
-   可读、自解释的网桥名有助于避免误配置（例如用 `vmbr4002` 表示 guest 的本地网络）。
-   宿主机的管理 IP 仍留在物理接口（`eno1`）上。
-   日后迁移到其他虚拟化平台时更容易自动化。

| 组件 | 传统网桥 | 支持 VLAN 的网桥 |
| --- | --- | --- |
| 网桥数量 | 多个（每个 VLAN 一个） | 单个网桥 |
| VLAN 处理 | 宿主机打标签 | Guest 打标签 |
| Guest 配置 | 无需 VLAN 标签 | 每个 guest 都要设 VLAN 标签 |
| 宿主机接口 | 管理用物理接口 | 网桥上的 VLAN 子接口 |
| 拓扑 | 显式分离 | 通过软件集中管理 |
| 排障 | 更容易（网桥有名） | 更困难（共用一个网桥） |

鉴于 [Proxmox VE 管理指南](https://pve.proxmox.com/pve-docs/pve-admin-guide.html)中 [Host System Administration: Network Configuration](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#sysadmin_network_configuration) 一节描述的网卡命名约定，我们在单网卡服务器上采用如下配置：

| 类型 | 设备名 | 使用者 | 类型 | 说明 |
| --- | --- | --- | --- | --- |
| 以太网设备 | `eno1` | 宿主机 | 公网 IP | 下单时分配给服务器的公网 IP 地址 |
| 网桥 | `vmbr4001` | Guest | 公网子网 | 分配给 id 为 4001 的 vSwitch 的浮动公网子网 |
| 网桥 | `vmbr4002` | Guest | 私有子网 | guest 之间通过 id 为 4002 的 vSwitch 通信 |
| VLAN | `eno1.4003` | 宿主机 | 私有子网 | 节点之间通过 id 为 4003 的 vSwitch 通信 |

Guest 会有一到两块虚拟网卡：

-   `eno1` 是必需的，持有私有网络 `192.168.0.0/16` 中的 IP 地址。
-   `eno2` 是可选的，持有分配给 VLAN id 为 `4001` 的 vSwitch 的公网子网中的 IP 地址。

因此，采用传统网桥时，宿主机的 `/etc/network/interfaces` 文件配置如下：

```text
source /etc/network/interfaces.d/*

auto lo
iface lo inet loopback

# Physical interface (Hetzner requires point-to-point config)
auto eno1
iface eno1 inet static
    address v4.public.ip.addr
    netmask v4.public.ip.mask
    gateway v4.public.ip.gw
    pointopoint v4.public.ip.gw
    hwaddress aa:bb:cc:dd:ee:ff
# Proxmox host

iface eno1.4001 inet manual
    vlan-raw-device eno1
    mtu 1400

auto vmbr4001
iface vmbr4001 inet manual
    bridge-ports eno1.4001
    bridge-stp off
    bridge-fd 0
    mtu 1400
    bridge-disable-mac-learning 1
# Proxmox guests public network

iface eno1.4002 inet manual
    vlan-raw-device eno1
    mtu 1400

auto vmbr4002
iface vmbr4002 inet static
    bridge-ports eno1.4002
    bridge-stp off
    bridge-fd 0
    mtu 1400
# Proxmox guests private network 192.168.0.0/16

auto eno1.4003
iface eno1.4003 inet static
    address 10.0.0.1/24
    vlan-raw-device eno1
    mtu 1400
# Proxmox hosts private network 10.0.0.0/24
```

关于上面的配置，有几点值得说明：

-   `eno1` 接口配置为静态 IP，即宿主机的公网 IP 地址。
-   `eno1` 接口配置为点对点模式并指定了固定 MAC 地址，这是 Hetzner 网络基础设施的要求。
-   节点间的私有 <abbr title="局域网">LAN</abbr> 我们使用 VLAN 而非网桥，这样在配置 guest 时它不会出现在可选项里。
-   我们使用默认的网络接口 `eno1` 而不是 `vmbr0`，这样在配置 guest 时也无法误选它。

需要重启网络服务才能让新配置生效：

```bash
systemctl restart networking
```

## Fail2ban

[Fail2ban](https://github.com/fail2ban/fail2ban) 是一个用 Python 编写的安全工具，用于抵御所谓的暴力破解攻击。在连续多次密码错误之后，用户的 IP 地址会被封禁一段时间，以防攻击者在短时间内尝试大量密码。

我们将用 Fail2ban 保护 SSH 服务以及 Proxmox Web 界面的访问。

安装 `fail2ban` 软件包并启用服务：

```bash
apt-get install fail2ban
systemctl enable fail2ban
```

从给定的模板之一创建配置文件：

```bash
cp --archive /etc/fail2ban/jail.conf /etc/fail2ban/jail.local
```

编辑 `/etc/fail2ban/jail.local`，在 `[sshd]` 段做以下修改，并在文件末尾添加 `[proxmox]` 段：

```ini
[sshd]
enabled = true
port = 2001

[proxmox]
enabled = true
port = 8006
filter = proxmox
logpath = %(syslog_daemon)s
maxretry = 3
bantime = 3600
```

> 修改默认 SSH 端口的操作在本系列上一篇中已完成。

注意 `syslog_daemon` 在 `/etc/fail2ban/paths-debian.conf` 里被定义为指向 `/var/log/daemon.log` 的别名。

接着创建文件 `/etc/fail2ban/filter.d/proxmox.conf`，内容如下：

```ini
[Definition]
failregex = pvedaemon\[.*authentication failure; rhost=<HOST> user=.* msg=.*
ignoreregex =
```

Debian 11 Bullseye 默认使用 `nftables`，但 Proxmox 7 附带的内核仍使用 `iptables`。由于 Fail2ban 默认也用 `iptables`，我们无需再做其他改动。

重启服务使改动生效：

```bash
systemctl restart fail2ban
```

可以用 `fail2ban-client` 查看 jail 的状态：

```bash
fail2ban-client status proxmox
```

你应当看到类似下面的内容：

```console
Status for the jail: proxmox
|- Filter
|  |- Currently failed: 2
|  |- Total failed:     5
|  `- File list:        /var/log/daemon.log
`- Actions
   |- Currently banned: 0
   |- Total banned:     0
   `- Banned IP list:
```

可以用 `fail2ban-regex` 测试过滤器：

```bash
fail2ban-regex /var/log/daemon.log /etc/fail2ban/filter.d/proxmox.conf
```

你应当看到类似下面的内容：

```console
Running tests
=============

Use   failregex filter file : proxmox, basedir: /etc/fail2ban
Use         log file : /var/log/daemon.log
Use         encoding : UTF-8


Results
=======

Failregex: 0 total

Ignoreregex: 0 total

Date template hits:
|- [# of hits] date format
|  [206] {^LN-BEG}(?:DAY )?MON Day %k:Minute:Second(?:\.Microseconds)?(?: ExYear)?
`-

Lines: 206 lines, 0 ignored, 0 matched, 206 missed
[processed in 0.01 sec]

Missed line(s): too many to print.  Use --print-all-missed to print all 206 lines
```

## Root 密码

由于我们会用 `root` 用户凭据访问 Web 界面，首先要确保该用户有强密码——可以用 `passwd` 或 `pveum passwd root@pam` 命令。

Proxmox VE 采用多主（multi-master）设计，即每个节点独立运行，各自拥有用户账户与权限。`root` 用户是每个节点上的超级用户，并不跨节点共享。因此，你需要在每个节点上分别设置 `root` 密码。

`root@pam` 这种 realm 指的是该 Proxmox VE 主机上的本地系统用户认证。这是 Proxmox VE 的默认认证方式，允许你管理本地用户和用户组。
