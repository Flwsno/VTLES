+++
series = ["Grafana"]
series_order = 11
summary = "使用 Prometheus Node Exporter 采集系统与硬件指标"
categories = ["基础设施"]
tags = ["Monitoring", "Grafana", "Prometheus"]
weight = 39
featureImage = "https://calabruix.es/posts/grafana/node-exporter/featured.webp"
title = "用 Node Exporter 采集系统与硬件指标"
date = 2025-11-18
lastmod = 2025-11-19
description = "使用 Prometheus Node Exporter 采集系统与硬件指标"
+++

[Prometheus Node Exporter](https://github.com/prometheus/node_exporter/) 是任何 Prometheus 监控栈里的基础组件，专门用来采集并暴露 Linux 上的机器级与操作系统级指标，是整套基础设施监控与告警体系的骨架。

它以 agent 的形式运行在我们的 Proxmox 虚拟机和节点上（不包括容器），提供 CPU 使用率、内存占用、磁盘 I/O、网络流量、文件系统容量等指标。

## 安装

我们先从 Debian 仓库安装，再从 [GitHub 上 Node Exporter 的 releases 页面](https://github.com/prometheus/node_exporter/releases)手工更新二进制文件。

```bash
apt-get update
apt-get install prometheus-node-exporter ssl-cert
adduser prometheus ssl-cert
```

可选：用 Github 上更新的版本替换二进制文件：

```bash
export NODE_EXPORTER_VERSION="1.10.2"
wget https://github.com/prometheus/node_exporter/releases/download/v${NODE_EXPORTER_VERSION}/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz \
     --output-document=/tmp/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz
tar --directory=/tmp --extract --gzip --file=/tmp/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64.tar.gz
cp /tmp/node_exporter-${NODE_EXPORTER_VERSION}.linux-amd64/node_exporter /usr/bin/prometheus-node-exporter
```

> 每台虚拟机和每个节点都要重复这套安装，所以你可能想用 Ansible 把它自动化。

## 配置

Node Exporter 只需要两个配置文件。先编辑 `/etc/prometheus/node.yml`，它包含 exporter 的 Web 服务配置。

```yaml
# Prometheus Node Exporter configuration
# See: https://prometheus.io/docs/prometheus/latest/configuration/https/

# Allow TLS connections
tls_server_config:
  cert_file: /etc/ssl/certs/localdomain.com.crt
  key_file: /etc/ssl/private/localdomain.com.key
  min_version: TLS12

# Enable HTTP/2 support, which is only supported with TLS
http_server_config:
  http2: true
```

> `localdomain.com` 证书是集群本地域名的通配证书，通过 PowerDNS 在内部管理、由 Let's Encrypt 签发。请按你的场景调整。

最后是 `/etc/default/prometheus-node-exporter`，其中包含传给二进制的命令行参数：

```ini
# Set the command-line arguments to pass to the server.
ARGS="--web.config.file=/etc/prometheus/node.yml \
      --collector.systemd \
      --collector.processes"
```

此时服务文件应当已启用、守护进程也已启动，所以只需重启服务并检查状态：

```bash
systemctl restart prometheus-node-exporter
systemctl status prometheus-node-exporter
```

## Prometheus

现在切到承载 Prometheus 服务的 LXC。我们需要把所有运行 Node Exporter 的目标配置进去。

第一步，如果还没建，先创建基于文件的服务发现配置目录：

```bash
mkdir --parents --mode=0755 /etc/prometheus/file_sd_configs
```

基于文件的服务发现是一种机制，它让 Prometheus 通过读取磁盘上的文件自动发现并管理抓取目标。Prometheus 会定期检查这些文件，一旦检测到改动就更新目标列表，无需重启或重新加载。

这种方式特别适合接入自研或第三方的服务发现系统——它允许外部进程（例如配置管理工具、cron 任务或专门的 sidecar 程序）生成目标文件。

基于文件的服务发现默认刷新间隔是 5 分钟，可以通过 Prometheus 配置里的 `refresh_interval` 参数调整。

`/etc/prometheus/file_sd_configs/node_exporter.yml` 示例：

```yaml
- targets:
  - 'mongodb1.localdomain.com:9100'
  - 'mongodb2.localdomain.com:9100'
  - 'nfs1.localdomain.com:9100'
  - 'nfs2.localdomain.com:9100'
  - 'postgresql1.localdomain.com:9100'
  - 'postgresql2.localdomain.com:9100'
  labels:
    group: 'qemu'
```

接下来编辑 Prometheus 服务器的 `/etc/prometheus/prometheus.yml`，在 `scrape_configs` 下配置新的 job：

```yaml
scrape_configs:

  - job_name: 'node_exporter'
    scrape_interval: 15s
    scheme: https
    tls_config:
      ca_file: /etc/ssl/certs/ISRG_Root_X1.pem
      insecure_skip_verify: false
    file_sd_configs:
      - files:
        - file_sd_configs/node_exporter.yml
    relabel_configs:
      - source_labels: [__address__]
        regex: '(\w)\.localdomain\.com:.*'
        target_label: host
        replacement: '$1'
```

这份配置里有几个值得注意的地方：

-   `scrape_interval: 15s`，提高抓取频率（默认值是 `1m`）。
-   `scheme: https`，让 Prometheus 服务器与 Node Exporter 之间的通信加密。
-   `insecure_skip_verify: false`（默认值），强制 Prometheus 完整校验 TLS 证书。
-   `relabel_configs`，从实例地址中提取 `host` 标签。所有 job 都这么做，这样按主机筛选全部指标时，不管数据来自哪个 exporter 都能用。

## 可用的指标

这套配置会让 Prometheus 得到以下指标（以及更多）：

-   等待 I/O 操作消耗的 CPU 总时间：`node_cpu_seconds_total{mode="iowait"}`。
-   物理内存总量：`node_memory_MemTotal_bytes`。
-   可供新工作负载使用的内存估算：`node_memory_MemAvailable_bytes`。
-   用于 I/O 缓冲与缓存的内存：`node_memory_Buffers_bytes`、`node_memory_Cached_bytes`。
-   磁盘读写的字节数：`node_disk_read_bytes_total`、`node_disk_written_bytes_total`。
-   已完成的读写操作次数：`node_disk_reads_completed_total`、`node_disk_writes_completed_total`。
-   磁盘可用字节数：`node_filesystem_avail_bytes{fstype!~"tmpfs|overlay|squashfs"}`。
-   各网卡的收发字节数：`node_network_receive_bytes_total`、`node_network_transmit_bytes_total`。
-   系统负载均值：`node_load1`、`node_load5`、`node_load15`。
-   上次启动的时间戳：`node_boot_time_seconds`。

配置告警时，下面这个表达式可以告诉我们某台虚拟机在过去 10 分钟内重启过：

```promql
(
  (pve_uptime_seconds{job="pve-cluster", id=~"qemu/.+"} < 300)
  and
  (pve_uptime_seconds{job="pve-cluster", id=~"qemu/.+"} offset 10m > 600)
  and on(id)
  pve_guest_info{job="pve-cluster", template="0"}
) > 0
or
(
  pve_uptime_seconds{job="pve-cluster", id=~"qemu/.+"} * 0
  and on(id)
  pve_guest_info{job="pve-cluster", template="0"}
)
```

> 别忘了在防火墙上放行 guest 的 9100 端口。

可以用 `curl` 测试连通性并获取可用指标列表：

```bash
curl -k https://webapp1.localdomain.com:9100/metrics
```

## 采集器

按照 [Github 仓库](https://github.com/prometheus/node_exporter)里 README 的说法，Node Exporter 提供了数量庞大的采集器。以下是 Linux 平台上默认启用、开箱即用的采集器列表：

| 采集器 | 说明 |
| --- | --- |
| `arp` | 从 `/proc/net/arp` 暴露 ARP 统计 |
| `bcache` | 从 `/sys/fs/bcache/` 暴露 bcache 统计 |
| `bonding` | 从 `/sys/class/net/*/bonding/` 暴露网卡绑定统计 |
| `boottime` | 从 `/proc/stat` 推导系统启动时间 |
| `conntrack` | 暴露 conntrack 统计（连接数、内存占用） |
| `cpu` | 从 `/proc/stat` 暴露 CPU 使用指标 |
| `cpufreq` | 暴露 CPU 频率信息 |
| `diskstats` | 从 `/proc/diskstats` 暴露磁盘 I/O 统计 |
| `edac` | 暴露错误检测与纠正（EDAC）统计 |
| `entropy` | 从 `/proc/sys/kernel/random/entropy_avail` 暴露可用熵 |
| `exec` | 暴露进程执行统计 |
| `fibrechannel` | 暴露光纤通道设备统计 |
| `filesystem` | 从 `/proc/mounts` 与 `/proc/self/mountstats` 暴露文件系统使用情况（空间、inode） |
| `hwmon` | 从 `/sys/class/hwmon/` 暴露硬件监控指标 |
| `infiniband` | 从 `/sys/class/infiniband/` 暴露 InfiniBand 统计 |
| `ipvs` | 暴露 IPVS 连接统计 |
| `loadavg` | 从 `/proc/loadavg` 暴露负载均值 |
| `logind` | 从 logind 暴露用户会话数 |
| `mdadm` | 从 `/proc/mdstat` 暴露 RAID 状态 |
| `meminfo` | 从 `/proc/meminfo` 暴露内存使用情况 |
| `netclass` | 从 `/sys/class/net/` 暴露网卡信息 |
| `netdev` | 从 `/proc/net/dev` 暴露网络设备统计 |
| `netstat` | 从 `/proc/net/netstat`、`/proc/net/snmp` 等暴露网络统计 |
| `nfs` | 从 `/proc/net/rpc/nfs` 暴露 NFS 客户端统计 |
| `nfsd` | 从 `/proc/net/rpc/nfsd` 暴露 NFS 服务端统计 |
| `os` | 暴露操作系统层面的信息 |
| `powersupplyclass` | 从 `/sys/class/power_supply/` 暴露电源状态 |
| `schedstat` | 从 `/proc/schedstat` 暴露调度器统计 |
| `sockstat` | 从 `/proc/net/sockstat` 暴露套接字统计 |
| `stat` | 从 `/proc/stat` 暴露各类系统统计 |
| `textfile` | 暴露从文本文件读取的指标（目录由命令行参数指定） |
| `thermal_zone` | 从 `/sys/class/thermal/` 暴露热区信息 |
| `time` | 暴露当前系统时间 |
| `timex` | 从 `adjtimex()` 暴露时间同步状态 |
| `uname` | 从 `uname()` 暴露系统信息 |
| `vmstat` | 从 `/proc/vmstat` 暴露虚拟内存统计 |
| `xfs` | 从 `/proc/fs/xfs/stat` 暴露 XFS 文件系统统计 |
| `zfs` | 暴露 ZFS 的性能与状态指标 |
| `zswap` | 从 `/sys/module/zswap/parameters/` 暴露 zswap 统计 |

在上面的示例里，我们额外启用了两个采集器 `systemd` 和 `processes`；而默认关闭的采集器列表要长得多。以下是 Linux 平台可用的采集器：

| 采集器 | 说明 |
| --- | --- |
| `buddyinfo` | 从 `/proc/buddyinfo` 暴露内存碎片统计 |
| `cgroups` | 暴露 cgroup 概要（活跃/启用） |
| `cpu_vulnerabilities` | 从 `/sys/devices/system/cpu/vulnerabilities/` 暴露 CPU 漏洞信息（Spectre、Meltdown） |
| `drm` | 通过 DRM 暴露 GPU 指标（例如 amdgpu） |
| `drbd` | 暴露 DRBD（分布式复制块设备）统计 |
| `ethtool` | 通过 `ethtool -S` 暴露网卡驱动统计 |
| `interrupts` | 暴露详细的中断统计 |
| `kernel_hung` | 从 `/proc/sys/kernel/hung_task_detect_count` 暴露挂起任务数 |
| `ksmd` | 暴露内核同页合并（KSM）统计 |
| `lnstat` | 从 `/proc/net/stat/` 暴露 netlink 统计 |
| `meminfo_numa` | 从 `/sys/devices/system/node/` 暴露 NUMA 内存统计 |
| `mountstats` | 从 `/proc/self/mountstats` 暴露详细的 NFS 客户端统计 |
| `network_route` | 把路由表暴露为指标 |
| `pcidevice` | 暴露 PCI 设备信息与链路状态 |
| `perf` | 暴露性能计数器指标（依赖内核） |
| `processes` | 从 `/proc` 暴露进程汇总统计 |
| `qdisc` | 暴露排队规则（qdisc）统计 |
| `slabinfo` | 从 `/proc/slabinfo` 暴露内核 slab 分配器统计 |
| `softirqs` | 从 `/proc/softirqs` 暴露软中断统计 |
| `sysctl` | 暴露任意 sysctl 值 |
| `swap` | 从 `/proc/swaps` 暴露 swap 使用情况 |
| `systemd` | 暴露 systemd 服务与单元状态 |
| `tcpstat` | 从 `/proc/net/tcp` 暴露 TCP 连接状态 |
| `wifi` | 暴露 WiFi 设备与站点统计 |
| `xfrm` | 从 `/proc/net/xfrm_stat` 暴露 IPsec 统计 |
| `zoneinfo` | 暴露 NUMA 内存 zone 指标 |

这些采集器都可以通过 `/etc/default/prometheus-node-exporter` 里的命令行参数控制：

-   启用某个采集器，用 `--collector.<name>`。
-   禁用某个采集器，用 `--no-collector.<name>`。
-   禁用全部默认采集器，用 `--collector.disable-defaults`，然后逐个启用你需要的。

例如，只启用 CPU 和内存采集器，`/etc/default/prometheus-node-exporter` 可以这样写：

```ini
# Set the command-line arguments to pass to the server.
ARGS="--web.config.file=/etc/prometheus/node.yml \
      --collector.disable-defaults \
      ---collector.cpu \
      --collector.meminfo"
```

改动需要重启 exporter 才会生效：

```bash
systemctl restart prometheus-node-exporter.service
```
