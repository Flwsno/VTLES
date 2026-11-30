+++
series = ["PVE7"]
series_order = 1
summary = "在 Hetzner 用独立服务器规划、安装并配置你的第一个 Proxmox 集群"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve"]
weight = 3
featureImage = "https://calabruix.es/posts/proxmox/pve/basic/introduction/featured.webp"
title = "在 Hetzner 搭建入门级 Proxmox 7 集群"
date = 2023-08-01
lastmod = 2024-09-21
description = "在 Hetzner 用独立服务器规划、安装并配置你的第一个 Proxmox 集群"
+++

## 引言

本系列文章将带你走完在 [Hetzner](https://www.hetzner.com/)（德国主机商与数据中心运营商）的独立服务器上安装和管理一个基础 [Proxmox Virtual Environment](https://www.proxmox.com/en/proxmox-ve) 集群的全部步骤。这是一套入门级方案，面向希望自建业务所需软件的公司或个人。

如果你此前从未了解过 Proxmox，建议先读一读官网那篇写得极好的 [Migrate to Proxmox VE](https://pve.proxmox.com/wiki/Migrate_to_Proxmox_VE)，它把核心概念讲得很清楚。

我们会从三个节点的简单部署开始，只用到 Proxmox 功能的一个子集。随着系列推进，再逐步引入更高级的特性，同时始终保持低成本和可负担。

## 硬件

Hetzner 提供种类繁多的服务器，也接受定制订单。节点的规格会决定某些配置方式，以及会用到 Proxmox 的哪些特性。价格会因配置差异很大，所以下单前必须先做规划。

总体来说：

-   <abbr title="中央处理器">CPU</abbr> 核心越多，内核能并行执行的任务就越多。
-   磁盘越大，单个节点以及整个集群的本地或共享存储容量就越大。
-   <abbr title="随机存取存储器">RAM</abbr> 的容量同时限制了每个节点的 guest 数量，以及能分配给它们的</abbr>内存总量。

每项要多少，很大程度上取决于你打算在集群里跑多大的负载。

## 设计考量

开工之前，先想想网络配置。我们会沿用 [Proxmox VE 管理指南](https://pve.proxmox.com/pve-docs/pve-admin-guide.html)中 [Host System Administration > Network Configuration](https://pve.proxmox.com/pve-docs/pve-admin-guide.html#sysadmin_network_configuration) 一节所描述的网卡命名约定。

虚拟交换机让 guest（容器与虚拟机）在集群内任何位置都能使用同一个 <abbr title="网际协议">IP</abbr> 地址，从而可以在节点之间迁移而无需改动配置。

通过虚拟交换机划分私有子网是默认包含、不额外收费的。但如果你想在（部分）guest 上使用可漂移的公网 <abbr title="网际协议">IP</abbr> 地址（比如跑 HTTP 反向代理的 LXC），就需要[购买一个公网 IP 子网](https://docs.hetzner.com/general/others/ipv4-pricing#vswitch-ipv4-products)。

集群中所有 guest 都会有一个 `net0` 虚拟网卡，通过 `vmbr4002` 网桥获得 `192.168.0.0/16` 私有网络中的 <abbr title="网际协议">IP</abbr> 地址。

部分 guest 还会有 `net1` 虚拟网卡，通过 `vmbr4001` 网桥获得分配给 vSwitch 的浮动公网子网中的 <abbr title="网际协议">IP</abbr> 地址。本系列后面会详细讲。

| Proxmox 中的名称 | LXC 中的系统名称 | VM 中的系统名称 |
| --- | --- | --- |
| `net0` | `eth0` | `ens18` |
| `net1` | `eth1` | `ens19` |

所有节点通过 `10.0.0.0/24` 子网通信。如果你不打算使用 Docker，也可以改用 `172.16.0.0/24` 子网。

![集群架构](https://calabruix.es/posts/proxmox/pve/basic/introduction/cluster-architecture.svg)

我们会用每台独立服务器分配到的静态公网 IP 做管理用途，例如 SSH 登录。

在 [WebGUI](https://pve.proxmox.com/wiki/Graphical_User_Interface) 里，操作 <abbr title="Linux 容器">LXC</abbr> 时可以修改网卡的 <abbr title="操作系统">OS</abbr> 名称。而操作 <abbr title="虚拟机">VM</abbr> 时，Proxmox 会把每块 <abbr title="虚拟输入输出">VirtIO</abbr> <abbr title="网络接口卡">NIC</abbr> 分配在不同的虚拟 PCI 槽位上（例如 `ens18` 对应 PCI 槽位 18 上的以太网卡[1](#fn:1)）。用 `ip link show` 命令[2](#fn:2)可以列出 <abbr title="虚拟机">VM</abbr> 中可用的网络设备。

我们会使用两个虚拟域名：`localdomain.com` 和 `publicdomain.com`。前者用于集群内部[3](#fn:3)，解析 guest 的主机名；后者用于外部，通过公网 DNS 解析。

## 基础部署

基础部署由三台或更多最低配置的独立服务器加三个虚拟交换机组成。这不需要定制订单。你可以按需从 [Hetzner 服务器拍卖](https://www.hetzner.com/auction)页或 [Hetzner 独立服务器](https://www.hetzner.com/dedicated-rootserver)页下单。

| 名称 | 说明 | 备注 |
| --- | --- | --- |
| CPU | Intel 或 AMD，8 核以上 |  |
| 磁盘 | 2 块 NVMe SSD，用于系统和本地存储 | RAID 1 |
| 磁盘 | 2 块 HDD，用 ZFS mirror 做本地存储 | 可选 |
| RAM | 64 GB 以上 |  |
| 网卡 | 1 Gbps，任何服务器默认都是 |  |

在这套基础硬件配置下，你唯一的那块 <abbr title="网络接口卡">NIC</abbr> 要同时承担访问互联网的流量，以及借助三个[虚拟交换机](https://docs.hetzner.com/robot/dedicated-server/network/vswitch/)在节点之间、guest 之间转发的流量。

这类部署管理起来相当简单，搭建与维护成本都很低。但你既没有共享存储，也没有高可用。基于 <abbr title="固态硬盘">SSD</abbr> 的本地存储做 <abbr title="独立磁盘冗余阵列">RAID</abbr> 1，可以提供容错能力和更好的读性能。

更重要的是，由于 Hetzner 对 vSwitch 的每个端口有 32 个 <abbr title="介质访问控制">MAC</abbr> 地址的**人为限制**，每个节点最多只能跑 30 个 guest。

| 类型 | 设备名 | 使用者 | 类型 | IP 范围 | 说明 |
| --- | --- | --- | --- | --- | --- |
| 以太网设备 | `eno1` | 宿主机 | 公网 IP |  | 下单时分配给服务器的公网 IP 地址 |
| 网桥 | `vmbr4001` | Guest | 公网子网 |  | 分配给 id 为 4001 的 vSwitch 的公网子网 |
| 网桥 | `vmbr4002` | Guest | 私有子网 | `192.168.0.0/16` | guest 之间通过 id 为 4002 的 vSwitch 通信 |
| VLAN | `eno1.4003` | 宿主机 | 私有子网 | `10.0.0.0/24` | 节点之间通过 id 为 4003 的 vSwitch 通信 |

## 节点类型

这套基础部署里所有节点都是混合型：既有供 guest 使用的本地存储（与 <abbr title="操作系统">OS</abbr> 同盘的 <abbr title="非易失性内存主机控制器接口规范">NVMe</abbr>，或另配的 ZFS <abbr title="硬盘">HDD</abbr>），也会直接运行应用，例如 Django Web 应用或 PostgreSQL 服务。

## 创建 vSwitch {#creating-the-vswitches}

[虚拟交换机](https://docs.hetzner.com/robot/dedicated-server/network/vswitch/)是 Hetzner Online 提供的一项功能，让你可以创建虚拟的二层网络，使分布在不同机房的独立服务器之间也能通信。这对于构建需要多节点互相通信、并与节点上的 guest 通信的 Proxmox 集群尤其有用。

登录 [Hetzner 账号页](https://accounts.hetzner.com/)，进入 [Hetzner Robot](https://robot.your-server.de/) > [Servers](https://robot.hetzner.com/server) > [vSwitches](https://robot.hetzner.com/vswitch/index)。用 `Create vSwitch` 按钮按你的部署需要创建最多三个虚拟交换机。

| 名称 | VLAN id | 备注 | 费用 |
| --- | --- | --- | --- |
| Proxmox guest 公网 | `4001` |  | 单独购买[1](#fn:1) |
| Proxmox guest 私有网 | `4002` | `192.168.0.0/16` | 免费 |
| Proxmox 宿主机私有网 | `4003` | `10.0.0.0/24` | 免费 |

然后在你刚创建的每个虚拟交换机里，用 `Virtual switch > Add servers to vSwitch` 把所有服务器加进去。

## 订购公网 IP 子网

对需要公网 IP 的 guest，我们要额外订购一个公网 IP 子网。选中 VLAN id 为 `4001` 的 vSwitch，点 `IPs` 标签页，再点 `Order additional IPs/Nets` 按钮。

-   选择合适的子网大小。
-   在 `Purpose of use` 字段里填类似「Floating IPs for Proxmox cluster」的说明。
-   同意条款与条件。
-   点 `Apply for subnet in obligation` 按钮。

订单处理完成后，就可以把这些额外 IP 分配给 guest 了。

| 掩码（位） | 十进制表示 | IP 总数 | 可用 IP 数 |
| --- | --- | --- | --- |
| `27` | `255.255.255.224` | 32 | 30 |
| `28` | `255.255.255.240` | 16 | 14 |
| `29` | `255.255.255.248` | 8 | 6 |

> 作为参考，本系列会使用一个虚构的 `v4.public.ip.subnet/28` 子网，以及 `v4.public.ip.1`、`v4.public.ip.2` 之类的虚构 IP。

## IPv6

为了尽量简单，本系列不使用 IPv6；不过你完全可以像订购 IPv4 那样订购一个 IPv6 子网。该子网会分配给 `vmbr4001` 网桥，也就是 guest 的公网。

你会看到 Hetzner 除了 IPv4，还会给服务器分配 IPv6 地址。请记住 `::` 在 IPv6 中相当于 IPv4 的 `0.0.0.0`，`::1` 相当于 IPv4 的 `127.0.0.1`（回环地址）。

## 计算 MAC 地址数量

使用 Hetzner 的 vSwitch 时有几个限制要牢记，最重要的是每个物理交换机端口最多 32 个 MAC 地址。这意味着，在每台 guest 只使用一个（私有）IP 的前提下，每台宿主机最多只能跑 30 个 guest。

用下面这个脚本计算每个节点已用掉的 MAC 地址数量：

```bash
#!/bin/bash
# Count the number of MAC addresses in the node

total=0

for bridge in $(ip link show | awk -F: '/vmbr/ && !/fw/{print $2}'); do
  count=$(ip link show | grep -A 1 "master $bridge" | grep 'link/ether' | awk '{print $2}' | sort -u | wc -l)
  total=$((total + count))
done

echo "$total"
```

这个脚本会统计与每个以 `vmbr` 开头的网桥关联的唯一 MAC 地址数，并排除名称中含 `fw` 的接口（在 Proxmox 中通常是防火墙相关接口）。

运行 `ifconfig -a` 或 `ip link show` 时可能看到更多 MAC 地址，几点说明：

-   **网桥接口**：网桥自身有一个 MAC 地址，会计入统计。
-   **虚拟接口**：每个连接到网桥的 VM 或 LXC 都有一个带 MAC 地址的虚拟接口（例如 `veth*` 或 `tap*`）。
-   **防火墙接口**：`fwpr*` 和 `fwln*` 接口不计入 MAC 地址数量，因为它们属于 Proxmox 内部使用。

---

1.  面对[可预测的网络接口名](https://www.thomas-krenn.com/en/wiki/Predictable_Network_Interface_Names)时，具体情况可能有所不同。[↩︎](#fnref:1) [↩︎](#fnref1:1)
    
2.  替代命令还有 `netstat -i` 和 `ifconfig -a`。[↩︎](#fnref:2)
    
3.  本系列后面会安装并配置 [PowerDNS](https://www.powerdns.com/)。[↩︎](#fnref:3)
