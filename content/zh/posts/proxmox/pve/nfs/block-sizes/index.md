+++
series = ["NFS"]
series_order = 3
summary = "采集 I/O 统计，为 Proxmox 虚拟机上的 NFS 服务器选定最合适的块大小"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve", "Nfs", "Zfs", "Vm"]
weight = 7
featureImage = "https://calabruix.es/posts/proxmox/pve/nfs/block-sizes/featured.webp"
title = "对齐 Proxmox 上虚拟机磁盘的块大小"
date = 2025-07-19
lastmod = 2025-08-03
description = "采集 I/O 统计，为 Proxmox 虚拟机上的 NFS 服务器选定最合适的块大小"
+++

在本系列前面的文章里，我们看过了[如何在 Proxmox 的 <abbr title="虚拟机">VM</abbr> 上搭建 NFS 服务器](/posts/proxmox/pve/nfs/server/)，以及[如何扩容](/posts/proxmox/pve/nfs/extending-disks/)该 VM 使用的磁盘。当时，I/O 操作所涉及的各个层都用了默认的块大小：

-   由两块 HDD 以 mirror 模式组成的 ZFS 存储池，`ashift=12`（4096 字节）。
-   数据盘所用的 ZFS 卷（ZVOL），`volblocksize=8K`。
-   VM 数据盘上的 XFS 文件系统，`data.bsize=4096`。

本文将聚焦 NFS 服务器 I/O 操作中各层的块大小。

总的来说，要提升性能、减少碎片、并充分利用磁盘的物理布局，最简单的方法是：

1.  让磁盘的物理扇区大小与 ZFS 存储池的块大小对齐。
2.  让 ZVOL 的块大小与 VM 内文件系统的块大小对齐。

为此，我们需要采集相关统计，以便做出有依据的决策。

> ZFS 的 ARC 缓存会影响观察到的 I/O 模式，尤其是读负载。

## 现状

如果你按照本系列 [Proxmox VE 上的 NFS 服务器](/posts/proxmox/pve/nfs/server/)一文、使用 Debian 12 Bookworm 走过一遍，此刻你的扇区与块大小应该是这样：

| 层 | 选项名 | 值 | 命令 |
| --- | --- | --- | --- |
| 物理扇区大小 | `PHY-SEC` | 4096 | `lsblk -o NAME,SIZE,PHY-SEC,LOG-SEC` |
| ZFS 存储池 | `ashift` | 12[1](#fn:1) | `zdb -C zfspool | grep ashift` |
| ZVOL | `volblocksize` | 8K | `zfs get volblocksize zfspool/vm-104-disk-0` |
| XFS | `data.bsize` | 4096 | `xfs_info /dev/sdc` |

`ashift` 与 `volblocksize` 的默认值可能因硬件、Proxmox 版本及其自带 ZFS 版本而异。例如 ZFS 2.2 版引入了 16K 的新默认块大小。

> 大多数现代 SSD、尤其是企业级 SSD，使用 8KB 逻辑扇区。

虽然上表显示我们 ZVOL 的块大小存在落差，但对大多数场景来说这没问题。而且，还要把各文件系统的具体情况纳入考量。就 ZVOL 而言，把 `volblocksize` 降到 4K 很可能并不会更快，因为 ZFS 要处理大量元数据，数据与元数据的比例反而更差。

> ZFS 不会把元数据和文件数据混在同一个 `volblocksize` 块里，所以无论文件多小，元数据总有自己的开销。

举个例子：在 `ashift=12`（即 4K 扇区对齐）与默认的 `redundant_metadata=all` 下，ZFS 会为冗余写两份元数据。如果 ZVOL 的 `volblocksize=8K`，写 8K 用户数据会产生 1 个 8K 数据块和 2 个 4K 元数据块（各一份冗余），总共写入 16K。

但如果 `volblocksize=4K`，同样的 8K 用户数据被拆成两次 4K 写，就产生 2 个 4K 数据块和 4 个 4K 元数据块（每个数据块两份，因冗余），总共写入 24K。

## ZFS 存储池

这个术语描述的是用 ZFS 文件系统把多个存储设备（HDD、SSD 等）组合成一个逻辑单元的做法。

`ashift` 参数控制 ZFS 在磁盘上做物理 I/O 时的最小块大小。我们的 HDD 物理扇区是 4096 字节，因此 `ashift=12`（4096 字节）是合适的。

不过，面对 I/O 较大的负载（比如我们的 NFS 服务器），使用 `ashift=13`（8192 字节）仍然可能是个好主意——它能从更少的元数据开销和更低的 IOPS 需求中获益。

关于创建 ZFS 池时使用的 `ashift`，Proxmox 的 WebGUI 会根据磁盘逻辑扇区大小给出推荐值。一般准则是：

-   512 字节扇区的老式 HDD：`ashift=9`。
-   4KB 扇区的较新 HDD：`ashift=12`。
-   8KB 扇区的 SSD：`ashift=13`。

> ZFS vdev 一旦以某个 `ashift` 值创建，就无法更改。

## 写放大

ZFS 中的写放大，指的是文件系统最终写入存储设备的数据量，超过用户或应用原本打算写入的数据量的现象。

$$ \\text{Write amplification} = \\frac{\\text{Physical bytes written to storage}}{\\text{Logical bytes written by the application}} $$

之所以会这样，是因为 ZFS 是写时复制（COW）文件系统，并且使用的记录大小大于正在写入的数据，于是即使只有一小部分数据需要修改，也要重写更大的块。

那么写放大是怎么发生的？假设我们的 NFS 服务器一次做大量 8K 写入，而 ZFS 池是 `ashift=12`（4K）。于是 ZFS 会尝试写 2 个 4K 块（凑成 8K），但出于错位或 COW，它可能要多读-改-写一些 4K 块，从而造成写放大。

如果 `ashift=13`（8K），ZFS 就把每次 8K 写当作一个原子块处理。这更契合我们的 I/O 模式（一次写 8K），开销更少、碎片更少、元数据变动也更少。

因此，尽管我们的 HDD 扇区是 4K，把 ZFS 对齐到 8K 能在应用写入大小超过 4K 时避免额外的工作。

结论：如果我们观察到或预测 I/O 主要集中在 8K–16K 区间，那么用 `ashift=13` 而不是 WebGUI 默认的 12 来创建 ZFS 存储池会更划算。

## 测量

格式化文件系统时选择更大的块大小，对于那些常以大于标准 4K 的块读写数据的负载来说，可能处在性能甜点上。

不过，和任何优化一样，8K 以上块大小的效果最终取决于你环境里的典型请求大小与访问模式，以及文件系统的具体实现。那么，怎么弄清楚呢？

我们主要关心历史 I/O 统计，而不是实时值。而且因为涉及多个层，我们需要在每一层都测量。

![I/O 各层](https://calabruix.es/posts/proxmox/pve/nfs/block-sizes/proxmox-vm-io-layers.svg)

### 宿主机层面

在宿主机（Proxmox 节点）的终端上，我们可以观察 ZFS 存储池的逻辑与物理 I/O 统计，其中包含其下所有 ZVOL 与 dataset 的元数据和 ZFS 开销（校验和、压缩等）。

要查看逻辑 I/O 统计，可以用 `zfsutils-linux` 包里的 `zpool iostat` 命令。输出表显示的是自启动以来的平均请求大小，包含 ZFS 元数据开销（不只是应用原始的读写）。

```bash
zpool iostat -r zfspool
```

虽然在计算合适的 `volblocksize` 时并非必需，但理解输出表里的后缀和前缀会很有帮助。

关于 `ind` 与 `agg` 后缀：

| 后缀 | 全称 | 含义 | 示例 |
| --- | --- | --- | --- |
| `ind` | Individual | 每次 I/O 的平均大小 | `sync_read_ind` 表示每次同步读的平均大小 |
| `agg` | Aggregate | 每秒总字节数 | `sync_read_agg` 表示同步读的每秒总带宽 |

关于 `sync` 与 `async` 前缀：

| 类型 | 含义 | 使用场景或触发条件 |
| --- | --- | --- |
| 同步读 | 应用等待数据从磁盘取出 | `O_DIRECT`、显式 `fsync` 或未命中缓存的读 |
| 异步读 | 操作系统可以预取或直接从缓存返回 | 普通文件读，数据在内存中时 |
| 同步写 | 数据必须落到稳定存储才能返回 | 数据库提交、`fsync()`、`fdatasync()` |
| 异步写 | 操作系统在数据落盘前就确认写入 | 普通的缓冲写 |

下面是由两块 HDD 以 mirror 模式、用 `ashift=13` 创建的 ZFS 存储池的示例输出（为简洁起见，且未启用 trim，最后四列已裁掉）：

```console
# zpool iostat -r zfspool
zfspool       sync_read    sync_write    async_read    async_write
req_size      ind    agg    ind    agg    ind    agg    ind    agg
----------  -----  -----  -----  -----  -----  -----  -----  -----
512             0      0      0      0      0      0      0      0
1K              0      0      0      0      0      0      0      0
2K              0      0      0      0      0      0      0      0
4K          1.87M      0  3.91M      0   217K      0  23.7M      0
8K          54.1M  15.7K  8.99M      0  11.6M  19.8K  17.5M  9.74M
16K         30.5K   396K  2.71M      0  5.06K   602K   948K  8.85M
32K          329K   539K   616K      5   193K   913K  1.64M  5.59M
64K         2.45K   633K   669K      6  1.67K  1.05M   281K  3.57M
128K          221   173K  4.35M  46.2K    621   957K  5.71K  3.82M
256K            0   157K      0  74.8K      0   613K      0  4.16M
512K            0   281K      0   105K      0   648K      0  2.09M
1M              0   280K      0  1.28M      0   671K      0  2.05K
2M              0      0      0      0      0      0      0      0
4M              0      0      0      0      0      0      0      0
8M              0      0      0      0      0      0      0      0
16M             0      0      0      0      0      0      0      0
------------------------------------------------------------------
```

这些是按 I/O 大小与类型（同步/异步读写、scrub 与 trim）分类的 I/O 操作计数。后缀 `K` 和 `M` 表示千与兆，以 1024 为底。

除了 `zpool iostat`，由于 ZVOL 是以块设备暴露的，我们还可以用 `sysstat` 包里的 `iostat` 来实时观察物理 I/O 统计：

```bash
iostat -xd /dev/zvol/zfspool/vm-104-disk-0
```

这个工具展示内核对 ZVOL 设备的块级 I/O。由于我们的 ZVOL 被 VM 使用，这能看出宿主机如何处理来自 guest 的实际 I/O。相关列：

| 列 | 说明 | 单位 |
| --- | --- | --- |
| `rareq-sz` | 读平均请求大小 | kB |
| `wareq-sz` | 写平均请求大小 | kB |
| `dareq-sz` | discard 平均请求大小 | kB |
| `f_await` | flush 请求平均等待时间 | ms |

ZFS 对文件系统按 `recordsize`、对 ZVOL 按 `volblocksize` 分块存储数据。当 guest 的 I/O 大小与 `volblocksize` 不匹配时，ZFS 必须对整块做读-改-写，损害性能。

如果 `rareq-sz` 与 `wareq-sz` 远小于 ZVOL 的 `volblocksize`，说明 VM 在发很小的读写，这会增加池上的 IOPS 压力、造成写放大，并削弱压缩与合并的效果。

反之，如果 `rareq-sz` 与 `wareq-sz` 远大于 ZVOL 的 `volblocksize`，说明 VM 在发大读写，这会带来高效的 I/O 操作，是好事。更大的 I/O 更高效，也更容易与 ZFS 的 recordsize（默认 128K）对齐。同时它们让 ZFS 能更有效地压缩或去重，并减少底层磁盘上的写放大。

```console
# zfs get recordsize zfspool
NAME     PROPERTY    VALUE    SOURCE
zfspool  recordsize  128K     default
```

此外，`f_await` 偏高可能意味着 VM（我们的 NFS 服务器）频繁使用 `fsync()`，而我们的池没有针对同步写做优化，例如没有在快速 NVMe 或 SSD 上配独立日志（SLOG）设备。这可能指向同步瓶颈。

与前面同一个 ZFS 存储池的示例输出（为简洁起见，只保留上述四列）：

```console
# iostat -xd /dev/zvol/zfspool/vm-104-disk-0
Device           rareq-sz  wareq-sz    dareq-sz  f_await
zd16               126.40    277.94  1048576.00     0.00
```

> ZFS 把元数据与数据存在一起，当块大小较小或发生碎片时，这份开销会更明显。

### Guest 层面

接下来需要更接近真实工作负载及其 I/O 模式，所以要从 <abbr title="虚拟机">VM</abbr> 内部测量。为此，可以用 `iostat` 做实时测量、用 `sar` 看历史数据，两者都在 `sysstat` 包里。

先用 `iostat` 看带平均请求大小的实时统计：

```bash
iostat -xd /dev/sdc
```

相关列：

| 列 | 说明 | 单位 |
| --- | --- | --- |
| `rareq-sz` | 读平均请求大小 | kB |
| `wareq-sz` | 写平均请求大小 | kB |
| `dareq-sz` | discard 平均请求大小[2](#fn:2) | kB |
| `f_await` | flush 请求平均等待时间[3](#fn:3) | ms |

要看历史数据，需要启用 `sar`。先编辑 `/etc/default/sysstat` 配置文件：

```ini
ENABLED="true"
```

然后启用并启动 systemd 定时器：

```bash
systemctl enable sysstat
systemctl start sysstat
```

按天生成的文件（`saXX`）会开始写入（数字对应月份中的日）：

```bash
ls -lh /var/log/sysstat/
```

`sysstat-collect.timer` 定时器每 10 分钟运行一次，而 `sysstat-summary.timer` 每天运行一次。过一段时间后，用 `sar` 命令查看结果：

```bash
sar -d --dev=sdc
```

如果想看某一天的数据，用下面的命令：

```bash
sar -d --dev=sdc -f /var/log/sysstat/saXX
```

你会注意到默认行为是列出各个区间，最后一行给出平均值。如果只关心某个时刻，可以过滤区间：

```bash
sar -d --dev=sdc -s 00:00:00 -e 23:59:59
```

> 从长期看，我们主要关心平均值。

相关列：

| 列 | 说明 | 单位 |
| --- | --- | --- |
| `tps` | 每秒传输次数[4](#fn:4) |  |
| `rkB/s` | 读吞吐 | kB/s |
| `wkB/s` | 写吞吐 | kB/s |
| `dkB/s` | 被丢弃的千字节数[5](#fn:5) | kB/s |
| `areq-sz` | 平均请求大小 | kB |
| `await` | 平均等待时间[6](#fn:6) | ms |
| `%util` | 设备利用率[7](#fn:7) | % |

> 吞吐量结合请求大小，有助于理解工作负载的体量。

如果大多数请求都是 8 KB 或更大，把 `volblocksize` 与文件系统块大小对齐到 8K 或更大就有意义，这会减少写放大和碎片。反之，块太小会增加元数据与 IOPS 压力。

高负载下的示例输出：

```console
# sar -d --dev=sdc -s 07:30:00 -e 08:50:00 -f /var/log/sysstat/sa24
07:30:13 AM  DEV     tps     rkB/s  wkB/s  dkB/s  areq-sz  await  %util
07:40:13 AM  sdc  424.57  52524.58   0.00   0.00   123.71   1.82  75.24
07:50:13 AM  sdc  509.13  85059.57   0.00   0.00   167.07   2.15  94.17
08:00:13 AM  sdc  758.21  76511.56   0.00   0.00   100.91   1.39  90.90
08:10:13 AM  sdc  508.45  63185.16   0.00   0.00   124.27   1.61  80.03
08:20:13 AM  sdc  290.09  63357.08   0.00   0.00   218.40   1.69  43.41
08:30:07 AM  sdc  622.21  61181.33   0.00   0.00    98.33   0.85  47.76
08:40:13 AM  sdc  161.86  31132.86   0.00   0.00   192.35   1.81  25.46
Average:     sdc  467.13  61807.10   0.00   0.00   132.31   1.54  65.25
```

## 指标映射

调优块大小时可以考虑多种指标，但下面这些最相关：

| 指标 | 为什么重要 | HDD | SSD | 备注 |
| --- | --- | --- | --- | --- |
| 平均请求大小 | 帮助在文件系统与 ZVOL 层选择最优块大小 | 是 | 是 | 对两者都关键，大小不匹配会降低吞吐或增加延迟 |
| IOPS 与带宽 | 小随机 I/O 适合更小的块；顺序负载受益于大块 | 是 | 是 | SSD 能承受远高于 HDD 的 IOPS，但访问模式依然重要 |
| CPU 使用 | 更大的块可能降低每字节传输的 CPU 负载 | 是 | 是 | 更大的 I/O 减少系统调用与上下文切换，对两者都有利 |
| 写放大 | 块大小错位时会升高 | 否 | 是 | 对 SSD 至关重要（因擦写周期） |
| 碎片 | 更小的块减少内部碎片，但增加元数据开销 | 是 | 否 | HDD 更受碎片之苦；SSD 影响小些但元数据负载增加 |

我们试着把这些指标对应到 `sar` 与 `zpool iostat` 的输出上。

### 平均请求大小

平均请求大小是每次 I/O 操作读写的平均数据量，通常按传输总字节数除以 IOPS 计算。

| 工具 | 列 | 单位 | 备注 |
| --- | --- | --- | --- |
| `sar` | `areq-sz` | kB | 综合平均请求大小 |

**经验法则**：要估算合适的 ZVOL `volblocksize`，从这些数据里找出典型平均请求大小并对齐它，例如稳定在 ~16K 就把 `volblocksize` 设成相应值。

### IOPS 与带宽

每秒输入输出操作数（IOPS）衡量每秒发生多少次读写动作，而带宽指每秒传输的数据总量（MB/s）。

| 工具 | 列 | 单位 | 备注 |
| --- | --- | --- | --- |
| `sar` | `tps` | 次/秒 | I/O 操作总数 |
| `sar` | `rkB/s`、`wkB/s` | kB/s | 总带宽 |
| `zpool iostat` | `r/s`、`w/s` | 次/秒 | ZFS 层的 I/O 操作总数 |
| `zpool iostat` | `rbytes/s`、`wbytes/s` | kB/s | ZFS 层的总带宽 |

用这些来推断负载类型：

| 观察 | 解读 | 含义 |
| --- | --- | --- |
| IOPS 高、带宽低 | 大量小操作（例如 4K、8K），可能是随机 I/O | 优化低延迟比吞吐更重要；小块大小可能合适 |
| IOPS 低、带宽高 | 较少的大操作（例如 128K、256K） | 适合顺序 I/O，或许可以增大块大小以提效 |

### 每字节传输的 CPU 使用

每字节传输的 CPU 使用，是指每移动一个字节的磁盘数据所消耗的 CPU 时间或百分比，反映 I/O 处理的效率。

我们无法在 `sar` 里直接测每字节的 CPU，但可以推断：

$$ \\text{CPU usage per MB} = \\frac{\\text{\\%CPU used}}{\\text{MB transferred}} $$

一方面，`sar -u` 提供 CPU 利用率信息。

| 列 | 含义 |
| --- | --- |
| `%user` | 在用户空间（非内核代码）运行进程的时间 |
| `%nice` | 运行 nice 值为正的用户级进程的时间 |
| `%system` | 运行内核进程的时间 |
| `%iowait` | CPU 空闲等待 I/O（磁盘/网络）的时间 |
| `%steal` | 被虚拟化宿主为其他 VM 抢占的时间（仅虚拟化环境） |
| `%idle` | CPU 完全空闲的时间 |

> `%user` + `%system` 反映 NFS 服务器的需求，而 `%iowait` 反映磁盘延迟。

我们计算 `%CPU used`：

$$ \\text{\\%CPU used} = 100 - \\text{\\%idle} $$

假设 `sar -u` 命令给出以下数据：

```console
# sar -u --dev=sdd -s 07:30:00 -e 08:50:00 -f /var/log/sysstat/sa24
07:30:13 AM  CPU  %user  %nice  %system  %iowait  %steal  %idle
07:40:13 AM  all   1.07   0.00     1.05    18.59    0.00  79.28
07:50:13 AM  all   1.25   0.00     0.88    22.95    0.00  74.92
08:00:13 AM  all   1.17   0.00     0.96    22.13    0.00  75.74
08:10:13 AM  all   2.13   0.00     1.34    19.26    0.01  77.26
08:20:13 AM  all   4.44   0.00     2.72     7.91    0.01  84.92
08:30:07 AM  all   4.22   0.00     2.65     9.44    0.01  83.68
08:40:13 AM  all   2.17   0.00     1.34     4.77    0.01  91.71
Average:     all   2.34   0.00     1.56    15.02    0.01  81.07
```

那么：

$$ \\text{\\%CPU used} = 100 - 81.07 = \\text{18.93\\%} $$

如果你更关心应用本身的 CPU 使用，可以把 `%user` 与 `%system` 相加：

$$ \\text{\\%CPU (user + system)} = 2.34 + 1.56 = \\text{3.90\\%} $$

这排除了 I/O 等待时间，也就是 CPU 空闲等待 I/O 的时间。所以 `%iowait` 高并不是 NFS 服务器的*使用*，而是存储瓶颈的信号。

另一方面，前面用 `sar -d` 已经给出了计算 `MB transferred` 所需的磁盘 I/O 统计：

$$ \\text{CPU\\ usage\\ per\\ MB} = \\frac{100 - \\text{\\%idle}}{(\\text{rkB/s} + \\text{wkB/s} + \\text{dkB/s}) / 1024} $$

那么：

$$ \\text{MB transferred} = \\frac{61807.10 + 0.00 + 0.00}{1024} ≈ \\text{60.36 MB/s} $$

于是每 MB 的 CPU 使用为：

$$ \\text{CPU usage per MB} = \\frac{18.93}{60.36} = \\text{0.31 CPU cores per MB/s} $$

这表示该设备平均用了 0.31 个 CPU 核来传输 1 MB/s。换句话说，每 1 MB/s 吞吐要占用 31% 的一个 CPU 核。如果用上面提到的应用 CPU 使用来算，则每 1 MB/s 吞吐只消耗 7% 的一个 CPU 核。

这个差异说明 NFS 服务器并不是因为 CPU 吃得多，而是因为被慢速磁盘 I/O 阻塞了，并不是协议栈效率低。

**经验法则**：试着把 ZVOL 的 `volblocksize` 调大、ZFS 存储池的 `ashift` 调大，看是否能降低每 MB/s 的 CPU 使用。

### 解读

一方面，`sar` 的 `areq-sz` 列告诉我们，guest 在块大小为 8K 的 ZVOL 上发出的 I/O 请求平均 132.31 kB。这意味着每次 guest I/O 都被拆分到多个 8K 的 ZVOL 块上。

另一方面，`zpool iostat` 显示的块分布告诉我们，大部分 I/O 请求发生在 8K 与 16K（这包括我们的 ZVOL 以及同一节点上的其他 ZVOL），还有相当一部分发生在 128K 到 1M 之间，可能来自 ZFS ARC 与事务组聚合。

> 元数据开销随块的数量增长，而不随块的大小。

那么，该不该把 ZVOL 的 `volblocksize` 提到 16K，以获得更少的 IOPS、减少元数据开销与写放大、并更好地贴合 guest 实际负载大小？鉴于这些 I/O 模式，看起来很可能有益，但和往常一样，这是个取舍问题。

**经验法则**：

-   如果平均请求大小 > 2 倍 `volblocksize`，就增大 `volblocksize`。
-   如果 80% 以上的写都大于 `volblocksize`，也增大它。
-   让 `volblocksize` 与 XFS 块大小一致。
-   大型顺序负载、NFS/VM 镜像存储、以及想减少元数据开销时，优先用 8K 以上的块。
-   除非负载有明确收益，否则让 `volblocksize` ≤ 16K（数值越大，快照成本越高）。

> 数据库负载常受益于更小的块大小（4K–8K）以获得更好的随机 I/O 性能，而大型顺序负载（例如媒体文件）受益于更大的块（16K–128K）。

## I/O 大小不匹配

当 guest 的典型 I/O 大小（`areq-sz`）与 ZVOL 的 `volblocksize` 对不齐时，会出现两个关键问题：内部碎片与写放大。

**内部碎片**是块内部的浪费空间。例如，如果 `volblocksize` 是 64K，而大多数写（`areq-sz`）是 8K，那么每次写可能浪费多达 56K，具体取决于文件系统布局与块如何复用。所以我们希望尽可能让请求大小与块大小匹配，避免无用的填充。

guest 操作系统永远看不到这些浪费，但 ZFS 会按整个块跟踪和分配，于是池空间比预期更快填满。

**写放大**发生在一次 guest 写导致底层存储层多次写入时。出现条件：

-   guest 的写小于 `volblocksize`。
-   写时复制强制读-改-写循环。
-   元数据、填充与块指针开销带来额外写入。

传统意义上的写放大指应用每写一个逻辑字节、磁盘上实际写多少字节。我们不精确计算它，而是用分配大小与逻辑已用空间算一个简化版本，称为*存储放大*。

在 ZFS 中，即便有压缩，小块写也会因块大小对齐与 <abbr title="写时复制">COW</abbr> 产生开销。使用同步写时，如果没有快速的 <abbr title="独立日志">SLOG</abbr>，放大会更严重。

> 让 `areq-sz` 与 `volblocksize` 匹配，并搭配恰当的压缩与同步设置，有助于同时减轻碎片与放大。

### 负载块大小

要确定负载的块大小，可以用 `zpool iostat` 命令看 ZFS 如何处理写。

| 工具 | 列 | 单位 | 备注 |
| --- | --- | --- | --- |
| `zpool iostat` | `writes` | 次 | 发给 ZFS 的逻辑写操作数 |
| `zpool iostat` | `nwritten` | 字节 | ZFS 实际写入的数据量（字节） |

可以从中得出：

-   `writes` 显示负载发出了多少次写操作。
-   `nwritten` 是 ZFS 真正推到磁盘的量。
-   `nwritten/writes` 给出每次操作的平均写大小（即负载块大小）。

**经验法则**：什么情况说明需要更大的块大小？把 `nwritten/writes`（负载块大小）与你的 `volblocksize` 比较：

-   如果负载每次写 128K，而 `volblocksize` 是 4K，ZFS 会把它切成很多块，带来开销、更多元数据和更多 IOPS。
-   如果 ZFS 的写入（`nwritten`）显著小于或大于负载大小，说明存在不匹配，分别导致写放大或利用率不足。

### 分配大小

分配大小（`asize`）表示一个块在压缩、填充与元数据之后、按 `ashift`（最小扇区大小）对齐后实际占用的磁盘字节数。

$$ \\text{Allocated size} = \\left\\lceil \\frac {\\text{logical size}} {\\text{compression ratio}} \\right\\rceil + \\text{padding} + \\text{metadata} $$

因此 `asize` 代表物理磁盘上的真实成本，且总是大于或等于压缩后的大小。它之所以叫*分配大小*，是因为 ZFS 以 `ashift` 为单位分配（例如 `ashift=13` 时是 8K），即使实际数据更小。

这让我们可以计算放大倍数，也就是判断当前块大小是否太小所关心的数值。

$$ \\text{Storage amplification} = \\frac{\\text{actual allocated size}}{\\text{logical used}} $$

我们会通过 `zfs get` 命令采集计算 `asize` 所需的部分数据：

```bash
zfs get used,logicalused,compressratio zfspool/vm-104-disk-0
```

示例输出：

```bash
# zfs get used,logicalused,compressratio zfspool/vm-104-disk-0
NAME                   PROPERTY       VALUE  SOURCE
zfspool/vm-104-disk-0  used           670G   -
zfspool/vm-104-disk-0  logicalused    499G   -
zfspool/vm-104-disk-0  compressratio  1.01x  -
```

| 属性 | 含义 |
| --- | --- |
| `used` | ZVOL 的置备空间总量（整块虚拟磁盘大小） |
| `logicalused` | VM 实际写入 ZVOL 设备的字节数 |
| `compressratio` | 逻辑数据大小与压缩后实际占用物理空间之比 |

> `compressratio` 为 2.0x 意味着每 2 字节逻辑数据，ZFS 只占用 1 字节物理存储。

### 估算

ZFS 不直接显示每个 ZVOL 的实际分配大小，但我们可以用 `zdb` 试着估算：

```bash
zdb -dddd zfspool/vm-104-disk-0
```

该命令的输出会显示三个对象：

| 对象 ID | 类型 | 用途 |
| --- | --- | --- |
| `0` | DMU dnode | 根目录对象 |
| `1` | zvol object | 实际数据块 |
| `2` | zvol prop | 数据集属性 |

我们关注对象 1，也就是虚拟磁盘的内容。对象 1 的示例输出：

```console
Object  lvl   iblk   dblk  dsize  dnsize  lsize   %full  type
     1    4   128K     8K   495G     512   600G   82.78  zvol object
```

相关字段：

| 字段 | 含义 |
| --- | --- |
| `lsize` | 逻辑大小，即 guest 写入了多少 |
| `dsize` | 实际占用的物理空间，包含全部开销[8](#fn:8) |
| `%full` | 该数据集中已写入的比例 |

我们这块 `volblocksize` 为 8K 的 ZVOL 对象的示例输出：

```console
# zdb -dddd zfspool/vm-104-disk-0 | awk '/zvol object/ {print "dsize=" $5, "lsize=" $7}'
dsize=495G lsize=600G
```

现在可以计算存储放大（或者说分配效率）：

$ \\text{Storage amplification} = \\frac{\\text{dsize}}{\\text{lsize}} = \\frac{495}{600} \\approx 0.825 $$

这说明得益于压缩与高效的块利用，ZFS 在磁盘上只占逻辑大小的 82.5%。关于存储放大的阈值，有几点值得一提：

-   低于 0.7 说明压缩非常好，但也可能意味着负载写得不够多、块没有被高效填满。
-   0.7–0.9 说明压缩良好、块利用高效。
-   1.1–1.5 提示块大小不匹配。
-   更高的值意味着严重的低效。

在我们的例子里，这点轻微的空间节省与 `zfs get compressratio` 显示的 1.01x 低压缩比是一致的。

> VM 内 `df` 报告的空间大于 `logicalused` 属正常现象，因为 `df` 包含文件系统元数据，而 `logicalused` 只统计对块设备的原始写入。

**经验法则**：如果存储放大大于 1.0，说明 ZFS 占用的空间比从 guest 收到的更多。这通常意味着：

-   `volblocksize` 对负载的典型请求大小而言太小。
-   由于错位或同步写密集，ZFS 在做读-改-写。
-   元数据或 <abbr title="写时复制">COW</abbr> 开销显著。

这种情况下，考虑增大 ZVOL 的 `volblocksize`、确保与 guest 文件系统对齐，并评估该负载是否需要压缩。

---

1.  2¹² = 4096 字节。[↩︎](#fnref:1)
    
2.  较大的 discard 大小可能暗示从更大块大小中获益，但它们通常不主导性能。[↩︎](#fnref:2)
    
3.  告诉你刷新缓冲区需要多久，但不说明数据块有多大。[↩︎](#fnref:3)
    
4.  对物理设备的一次 I/O 请求。多个逻辑请求可以合并成一次 I/O 请求。[↩︎](#fnref:4)
    
5.  源于 TRIM/UNMAP 操作。通常为 0，除非是启用了 discard 的 SSD。[↩︎](#fnref:5)
    
6.  高延迟可能暗示 I/O 大小与块大小不匹配。[↩︎](#fnref:6)
    
7.  接近 100% 可能意味着饱和，优化块大小或许有帮助。[↩︎](#fnref:7)
    
8.  开销包括元数据、校验和与填充。[↩︎](#fnref:8)
