+++
series = ["NFS"]
series_order = 4
summary = "在 Proxmox 虚拟机上使用 XFS，探索对齐各 I/O 层块大小时能获得的好处"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve", "Nfs", "Xfs", "Vm"]
weight = 10
featureImage = "https://calabruix.es/posts/proxmox/pve/nfs/xfs/featured.webp"
title = "在 Proxmox 虚拟机上使用 XFS 的大块大小"
date = 2025-08-12
lastmod = 2025-08-13
description = "在 Proxmox 虚拟机上使用 XFS，探索对齐各 I/O 层块大小时能获得的好处"
+++

在本系列的上一篇文章里，我们讨论了在存储栈的各个层之间[对齐块大小](/posts/proxmox/pve/nfs/block-sizes/)的好处，尤其在用到 ZFS 卷（ZVOL）时。

当我们的典型工作负载落在常见的 4K 块大小之上时，使用 <abbr title="X 文件系统">XFS</abbr> 就变得有优势，因为它支持更大的块大小，并且能高效处理大文件。

不过，内核的页大小（Debian 上默认 4K）仍然是限制因素，除非我们决定自己编译内核。幸运的是，可以借助内核的 [Large Block Sizes](https://kernelnewbies.org/KernelProjects/large-block-size)（LBS）特性绕过这个限制。

在 Debian 13 Trixie 自带的 6.12 LTS 内核里，这个特性仍标记为实验性；但我们可以在等待更新的内核被回移进来之前先试着用（LBS 在 6.13 内核中已标记为稳定）。此外，Debian 13 自带的 `xfsprogs` 版本足够新，支持 LBS。

## Large Block Size

Linux 内核对大块大小（LBS）的支持在 6.13 版本被标记为稳定。这项支持的重点是让 I/O 操作可以使用更大的块大小，突破传统的 4 KB 页大小默认值。

目标是通过以下方式提升性能与效率：

-   减少开销——单个 I/O 操作的数量变少。
-   提升硬件效率——现代存储设备（例如 NVMe 盘）默认扇区大小就是 8 KB。
-   满足应用需求——某些应用（例如数据库）的内部数据结构与更大的块大小更契合。

这涉及块层、文件系统的改动，还可能涉及用 folio 改造内存管理。

举例来说，[PostgreSQL](https://www.postgresql.org/) 内部使用 8 KB 页大小。有了 LBS，我们现在可以创建块大小为 8 KB 的 XFS 文件系统，与数据库内部的页大小对上，从而在写数据时提升性能、降低开销。

要用它，只需用 `mkfs.xfs` 命令配合相应选项，把 XFS 文件系统按所需的块大小格式化。

## 关于 XFS

XFS 是 64 位高性能日志文件系统，针对超大文件[1](#fn:1)、超大文件系统[2](#fn:2)和高吞吐负载做了优化。它完全多线程化，支持扩展属性与可变块大小，因此在虚拟机里是个很强的选择。

它从第一天起就是为拥有大型磁盘阵列和众多 CPU 的计算机系统设计的；在并发写密集型操作下的稳健性，以及对延迟分配、在线碎片整理和在线扩容等高级特性的支持，使它特别适合 NFS 共享、备份存储和数据库这类场景。

XFS 并非源自 Linux，而是 1994 年首发于 IRIX——一种用于 <abbr title="Silicon Graphics International">SGI</abbr> 工作站和服务器的 UNIX 变体。从 1999 年起，作为 SGI 推动 Linux 应用的一部分，XFS 被移植到 Linux。

作为日志文件系统，XFS 会在修改被写入内部结构之前先做记录，从而在崩溃或断电时保证整体一致性。

## Debian 内核

Debian 13 Trixie 自带 6.12 <abbr title="长期支持">LTS</abbr> 内核和较新的用户态工具（`xfsprogs` 包），后者支持 XFS 的大块大小（LBS）。可惜的是，在 6.12 LTS 内核里 LBS 仍标记为实验性。

本质上，6.12 内核引入了基础的[虚拟文件系统](https://www.kernel.org/doc/html/latest/filesystems/vfs.html)（VFS）设施以及 XFS 对 LBS 的初步支持，让这个概念变得可行。随后 6.13 内核补上了关键特性，例如为几个主要文件系统（<abbr title="第四代扩展文件系统">EXT4</abbr>、<abbr title="X 文件系统">XFS</abbr>）提供原子写支持、改进大文件的通用处理，并贡献了为实现「真正稳定、可用于生产」所必需的那一波缺陷修复与优化。

[Linux 内核组织](https://www.kernel.org/)对 6.12 版本的维护仅限于修复安全问题、缺陷或回归，以及提供稳定性改进。不过在等待更新的内核（希望是 6.15 以上）被回移到 Trixie 期间，我们可以先装来试一试。

关于用户态工具，Debian 13 自带的 `xfsprogs` 是 6.13 版，这意味着我们拥有：

-   对 LBS 文件系统的完整用户态支持。
-   所有能理解更大块大小的维护工具。
-   内核与用户态工具之间良好的兼容性。

## 对齐块大小

我们希望让 XFS 的块大小与 Proxmox 创建 ZVOL 时使用的块大小（`volblocksize`）一致。由于 `volblocksize` 会随 `zfsutils-linux` 版本变化，格式化虚拟机磁盘之前，先在宿主机终端里确认它的值。

用 `zfs list` 列出已有的 ZVOL，再用 `zfs get volblocksize` 查看特定 ZVOL 的块大小。

```bash
# zfs get volblocksize zfspool/vm-104-disk-0
NAME                   PROPERTY      VALUE     SOURCE
zfspool/vm-104-disk-0  volblocksize  8K        default
```

格式化磁盘时，把 `volblocksize` 的值换算成字节。上面这个例子中，在 <abbr title="虚拟机">VM</abbr> 里应使用 8192 字节。

```bash
mkfs.xfs -b size=8192 /dev/sdc
```

`mkfs.xfs` 命令会回显文件系统的几何信息，以便确认所有参数设置正确。

> ZFS 2.2 版引入了 16K 的新默认块大小。

如果内核不支持所要求的块大小，`mkfs.xfs` 会失败。

## 使用 XFS

`xfsprogs` 包提供了一组管理 XFS 文件系统的工具，包括创建（`mkfs.xfs`）、检查修复（`xfs_repair`）和扩容（`xfs_growfs`）。

### 格式化

假设我们的 VM 有一块数据盘，用来存放 <abbr title="网络文件系统">NFS</abbr> 服务器对外提供的文件，或 PostgreSQL 服务器里的数据库。格式化这块盘时，我们希望把 XFS 的块大小与底层 ZFS 存储对齐。

较新版本的 `xfsprogs` 允许在使用 `mkfs.xfs` 时同时指定块大小和扇区大小。两者都对齐能带来更好的性能。

以 Debian 13、内核 6.12 为例，可以用下面的命令把磁盘格式化为 8K 块大小、4K 扇区大小：

```bash
mkfs.xfs -b size=8192 -s size=4096 /dev/sdc
```

等用上 6.15+ 内核后，我们就能指定更大的扇区大小。假如 `volblocksize` 是 16k，下面的命令会让 I/O 请求性能更好：

```bash
mkfs.xfs -b size=16384 -s size=16384 /dev/sdc
```

### 扇区大小

默认情况下，`mkfs.xfs` 使用 512 字节的扇区大小，这与 ZVOL 对外呈现的值一致。ZVOL 默认采用这种扇区大小主要有两个原因：

-   **历史兼容性**。许多操作系统、引导加载程序甚至 BIOS/UEFI 实现历来都期望 512 字节逻辑扇区，如果磁盘报告了不寻常的值，它们可能干脆拒绝挂载或格式化。
-   **对齐问题**。通过宣称 512 字节逻辑扇区，ZFS 让 guest 文件系统更难出现（从 ZFS 角度看）**错位**的情况，因为任何对齐都是 512 的倍数。

尽管 ZFS 抽象掉了物理层，`volblocksize` 才是它真正的内部分配单元。但它不把这个信息告诉 guest，以便呈现一块在任何操作系统上都能用的**安全**虚拟磁盘，而不用管对方的扇区大小支持情况。

但如果 guest 文件系统知道真实存储偏好（比如 16 KB 写入），它就能：

-   批量攒 I/O，按 16 KB 的整数倍写出。
-   规避 <abbr title="读-改-写">RMW</abbr> 惩罚。

这样 ZFS 就能把文件系统块直接映射到 ZVOL 块，不会产生碎片或部分块写入。

批量攒 I/O 指的是文件系统在规划写操作时如何安排。如果 XFS 认为扇区大小是 16 KB，它自然会先把更小的逻辑改动合并成 16 KB 对齐的写，再发给块设备。

避免 RMW 周期指的是：当一次写最终落到 ZFS 时，如果它小于底层 `volblocksize` 会发生什么。如果 ZFS 收到一个不足 16 KB 的写：

1.  它从磁盘读出整个 16 KB 块。
2.  只修改变化的部分（例如那 512 字节的区域）。
3.  把整个 16 KB 块写回去。

这就是读-改-写惩罚，发生在存储层深处。

因此，当我们在 XFS 里设置例如 `-s size=16K` 时，同时得到两个好处：

1.  由于批量与对齐，产生的小块写更少。
2.  不会在 ZFS 里触发 RMW 周期，因为 ZFS 只会看到完整的 16 KB 写入。

> ZFS 默认选择「说谎」以换取最大兼容性，把是否覆盖这一行为交给 VM 管理员——前提是 guest 操作系统能处理更大的扇区。

### 挂载

磁盘格式化完成后，需要挂载它：

```bash
mount -t xfs -o noatime,logbufs=8 /dev/sdc /srv/nfs
```

就我们的负载特性而言，这两个选项都是不错且低风险的优化：

-   `noatime` 让 XFS 在每次读文件时不更新访问时间元数据。这样读操作就省掉了额外的写，减少元数据反复变动，略微提升性能并降低 <abbr title="固态硬盘">SSD</abbr> 的磨损。
-   `logbufs=8` 让 XFS 为日志（即预写日志）使用 8 个内存日志缓冲区。这提升了元数据记录的并行度，允许更多未完成的元数据事务在强制刷新之前排队，在元数据密集的负载（创建、删除、重命名文件）中能提升性能。这个选项在现代系统上通常已是默认值。

### 修复

一个在用的文件系统应当平淡无奇，对系统管理员和用户几乎不可见。然而崩溃总会发生，崩溃恢复必须考虑在内。XFS 提供 `xfs_repair`，既能检查也能修复损坏的 XFS 文件系统。

它通常针对未挂载的文件系统运行，以确保重放日志、修正因非正常卸载产生的错误期间不会发生冲突操作。`-n` 选项让我们只检查不一致，而不做任何实际修改。

```bash
systemctl stop nfs-server.service
umount /srv/nfs
xfs_repair /dev/sdc
```

可以通过以下方式发现文件系统损坏：

1.  开机挂载文件系统时，系统日志里会记录错误。用 `journalctl --boot` 查看。
2.  运行期间，由内核记录。用 `journalctl --dmesg` 查看。

### 扩容

XFS 支持在线扩容，即使已挂载、甚至正在被使用也可以。不过在磁盘高负载时，最好暂时降低 I/O，避免出现难以预料的行为。

> XFS 可以在线增长，但不能缩小。

扩容承载数据盘的 ZVOL，按以下步骤操作：

1.  调整磁盘镜像或块设备的大小。
2.  调整 VM 内文件系统的大小。

在 Proxmox 宿主机的终端里扩容 ZVOL：

```bash
zfs set volsize=+100G zfspool/vm-104-disk-0
```

扩容之后，用 `lsblk` 确认操作系统已识别新容量。使用 VirtIO/SCSI 时，操作系统会立刻看到大小变化。由于我们在格式化前没有给磁盘分区，也就不必处理分区。

最后在 VM 终端里执行第二步[3](#fn:3)：

```bash
xfs_growfs /srv/nfs
```

> 执行 `xfs_growfs` 前请确认磁盘已挂载。

### 碎片整理

值得一说的命令是 `xfs_fsr`。FSR 是文件系统重组器（file system reorganizer）的缩写，它能对一个文件系统里所有文件的 extent 列表做碎片整理，并且可以在后台运行。

```bash
xfs_fsr /srv/nfs
```

默认它会分配 7200 秒来执行这类操作，分 10 轮进行，分别可以用 `-t` 和 `-p` 选项调整。

它也可以只作用于单个（大）文件：

```bash
xfs_fsr /srv/nfs/myapp/pdf/file.pdf
```

### 备份

尽管所有常规备份软件都能用于 XFS 文件系统，`xfsdump` 包里的 `xfsdump` 和 `xfsrestore` 命令是专门为 XFS 备份设计的。

`xfsdump` 使用一套特殊的 API、基于文件句柄来做 I/O，因此不会在裸块设备上产生不一致的设备快照。该命令可以把备份写到本地或远程系统的普通文件里，并通过一套成熟的清单管理机制支持增量备份。

```bash
apt-get install --yes xfsdump
```

假设我们把一块备份盘挂载在 `/mnt/backups`。先做一次完整备份（level 0）：

```bash
xfsdump -l 0 -L "20250812-full-backup" -M "Full backup of NFS share" \
        -f /mnt/backups/nfs-full-backup-20250812.xfs /srv/nfs
```

如果备份被中断，可以用 `-R` 选项续做：

```bash
xfsdump -l 0 -L "20250812-full-backup" -M "Full backup of NFS share" \
        -f /mnt/backups/nfs-full-backup-20250812.xfs -R /srv/nfs
```

下一周，用 `-l 1` 做增量备份，它指定 level 1 备份，也就是包含自上次 level 0 备份以来的改动。

```bash
xfsdump -l 1 -L "20250819-incr-backup" -M "Incremental backup of NFS share week 1" \
        -f /mnt/backups/nfs-incr-backup-20250819.xfs /srv/nfs
```

这份备份只包含自 level 0 备份以来有改动的文件。

再下一周，再做一次增量备份：

```bash
xfsdump -l 2 -L "20250826-incr-backup" -M "Incremental backup of NFS share week 2" \
        -f /mnt/backups/nfs-incr-backup-20250826.xfs /srv/nfs
```

这份备份只包含自 level 1 备份以来有改动的文件。

### 恢复

XFS 提供了另一个用于恢复备份的命令 `xfsrestore`。先列出备份清单，从中可以得到可用的会话 ID 与会话标签：

```bash
xfsrestore -I
```

可选地，列出某个特定备份的内容：

```bash
xfsrestore -I -f /mnt/backups/nfs-full-backup-20250812.xfs
```

需要从零开始完整恢复时，按以下步骤操作：

1.  停止使用该 NFS 共享的服务。
2.  卸载该 NFS 共享。
3.  如有必要，重新格式化磁盘。
4.  恢复完整备份。
5.  按顺序应用增量备份。

```bash
systemctl stop nfs-server.service
umount /srv/nfs
mkfs.xfs -b size=8192 -s size=4096 /dev/sdc
xfsrestore -f /mnt/backups/nfs-full-backup-20250812.xfs /srv/nfs
xfsrestore -f /mnt/backups/nfs-incr-backup-20250819.xfs /srv/nfs
xfsrestore -f /mnt/backups/nfs-incr-backup-20250826.xfs /srv/nfs
```

如果只想恢复某个时间点的特定文件，按以下步骤操作：

1.  找出哪个备份包含该文件。
2.  若找到，用清单里的会话 ID 只恢复那个文件。

```bash
xfsrestore -t -f /mnt/backups/nfs-incr-backup-20250826.xfs | grep proposal.odt
xfsrestore -S "2d129e2a-7c33-47a9-ac33-5a4862b594b1" -s myapp/docs/proposal.odt \
           -f /mnt/backups/nfs-incr-backup-20250826.xfs /srv/nfs/
```

> 也可以指定目录路径而不是单个文件，从而恢复整个子目录。

何时用哪份备份，小结如下：

| 场景 | 使用哪份 |
| --- | --- |
| 完整恢复 | 从 level 0 开始，然后按顺序应用所有增量 |
| 时间点恢复 | 从 level 0 开始，应用增量到目标日期为止 |
| 单个文件恢复 | 使用包含该文件的最新备份 |
| 恢复近期文件 | 先查增量备份（更小更快） |

我们还会用 Proxmox Backup Server 备份整台 VM 及其磁盘（标记为备份的那些），包括 NFS 共享。不过 `xfsdump` 是一个可以在特定场景下使用的工具，为数据多留一份互补的备份。比如，生成的 dump 可以送到另一处存储，增加冗余。

### 信息

`xfs_info` 工具提供 XFS 文件系统结构与特性的详细信息，包括文件系统大小、块大小、扇区大小、inode 信息等参数。

```bash
xfs_info /srv/nfs
```

它输出的信息可能相当多，下面用表格解释各个字段。

**元数据部分**

| 字段 | 含义 |
| --- | --- |
| `meta-data=/dev/sdc` | 存放元数据（超级块、分配组、inode 结构）的设备。 |
| `isize=512` | 每个 inode 的大小（字节）。512 B 是典型值。 |
| `agcount=4` | 文件系统中的分配组（AG）数量；AG 让多线程负载可以并行分配。 |
| `agsize=9830400 blks` | 每个 AG 的块数（`bsize=8192` 时每个 AG 约 78.4 MiB）。 |
| `sectsz=512` | 设备报告的扇区大小（或由 ZVOL 模拟的）。 |
| `attr=2` | 扩展属性格式版本（当前为 v2）。 |
| `projid32bit=1` | 支持 32 位项目 ID 的项目配额。 |
| `crc=1` | 元数据校验和（XFS v5 格式）。 |
| `finobt=1` | 存在空闲 inode B+ 树，提升 inode 分配速度。 |
| `sparse=1` | 启用稀疏 inode 块分配。 |
| `rmapbt=1` | 反向映射 B+ 树（用于 reflink 与去重）。 |
| `reflink=1` | 启用 reflink（写时复制克隆）。 |
| `bigtime=1` | 扩展时间戳范围（支持 2038 年之后的日期）。 |
| `inobtcount=1` | 按 AG 跟踪 inode 数量。 |
| `nrext64=1` | 启用 64 位 extent 计数器。 |
| `exchange=0` | 未启用在线交换（exchange）特性。 |
| `metadir=0` | 没有独立的元数据目录。 |

**数据部分**

| 字段 | 含义 |
| --- | --- |
| `bsize=8192` | 数据块大小（8 KB） |
| `blocks=39321600` | 文件系统中的总块数（约 300 GB） |
| `imaxpct=25` | 为 inode 预留的最大空间百分比（默认 25%） |
| `sunit=0` | 条带单元大小（0 = 未定义） |
| `swidth=0` | 条带宽度（0 = 未定义） |

**命名部分**

| 字段 | 含义 |
| --- | --- |
| `version=2` | 目录结构格式（v2 = 高效的哈希目录） |
| `bsize=8192` | 目录块大小（与数据的 `bsize` 一致） |
| `ascii-ci=0` | 未启用大小写不敏感查找 |
| `ftype=1` | 目录项中保存文件类型字段（提升性能） |
| `parent=0` | 未启用父指针特性 |

**日志部分**

| 字段 | 含义 |
| --- | --- |
| `internal log` | 日志（事务日志）与数据存放在同一设备上 |
| `bsize=8192` | 日志块大小（8 KB） |
| `blocks=19200` | 日志大小（约 150 MiB） |
| `version=2` | 日志格式版本 2 |
| `sectsz=512` | 日志扇区大小 |
| `sunit=0` | 日志条带单元（0 = 无） |
| `lazy-count=1` | 延迟更新日志计数（一项性能优化） |

**实时（realtime）部分**

| 字段 | 含义 |
| --- | --- |
| `none` | 没有独立的实时卷 |
| `extsz=8192` | 默认 extent 大小（8 KB） |
| `blocks=0` | 没有实时数据块 |
| `rtextents=0` | 没有实时 extent |
| `rgcount=0` | 没有实时分配组 |

## 元数据也占空间

假设我们按如下方式格式化一块 300G 的磁盘：

```bash
mkfs.xfs -b size=8192 /dev/sdc
mount -t xfs /dev/sdc /srv/nfs
df -h /srv/nfs
```

会看到类似 `300G total, 4.3G used, 296G available` 的结果，也就是说全新的文件系统已经*损失*了 4.3G（约 1.4%，属于预期）。这是因为 XFS 更偏向性能而不是极简的元数据占用。具体来说：

-   XFS 会预分配元数据结构（如 inode 表、分配组头、B+ 树、日志），所以初始的*已用空间*反映了这项预留。
-   块大小越大，预留的空间越多。相比 4 KB，8 KB 的块大小会略微增加元数据占用。
-   内部日志（journal）要占空间，本例中约 150 MB（19200 × 8 KB）。

---

1.  单个文件最大可达 9 EB。[↩︎](#fnref:1)
    
2.  卷大小最大可达 18 EB。[↩︎](#fnref:2)
    
3.  既可以用设备路径 `/dev/sdc`，也可以用挂载点 `/srv/nfs`。[↩︎](#fnref:3)
