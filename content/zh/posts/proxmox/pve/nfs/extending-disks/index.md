+++
series = ["NFS"]
series_order = 2
summary = "在不丢数据的前提下，为运行 NFS 服务器的虚拟机扩容虚拟磁盘与 ZVOL"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve", "Nfs", "Zfs", "Vm"]
weight = 4
featureImage = "https://calabruix.es/posts/proxmox/pve/nfs/extending-disks/featured.webp"
title = "在 Proxmox 上扩容虚拟磁盘与 ZVOL"
date = 2025-07-19
lastmod = 2026-05-05
description = "在不丢数据的前提下，为运行 NFS 服务器的虚拟机扩容虚拟磁盘与 ZVOL"
+++

在我们的 Proxmox 集群上，NFS 服务器跑在一台 <abbr title="虚拟机">VM</abbr> 里，用了三块虚拟磁盘：

1.  一块 3 GB 的 QCOW2 格式虚拟磁盘，放在 `local` 存储上，用作系统盘，格式化为 EXT4。
2.  一块 1 GB 的 RAW 格式虚拟磁盘，放在 `local` 存储上，用作 swap。
3.  一块 100 GB 的块设备（ZVOL），放在 `zfspool` 存储上，用于存放数据，挂载在 `/srv/nfs`。

在虚拟机内部，它们分别对应 `/dev/sda`、`/dev/sdb` 和 `/dev/sdc`，并在 `/etc/fstab` 中通过 UUID 挂载。

迟早会遇到需要扩容磁盘的时候。扩容 ZFS 卷和扩容 `qcow2`/`raw` 格式的虚拟磁盘并不相同；而且一旦存在分区表，还要做分区的算术。

## ZFS 卷

扩容承载数据盘的 ZVOL，按以下步骤操作：

1.  调整磁盘镜像或块设备的大小。
2.  调整虚拟机内文件系统的大小。

第一步既可以用 WebGUI，也可以用终端。用 WebGUI 的话，进入该虚拟机的 `Hardware` 菜单，选中数据盘，点 `Disk action > Resize`，填入需要增加的 GB 数，再点 `Resize disk`。用终端的话，在宿主机上执行：

```bash
qm resize 104 scsi0 +1G
```

扩容之后，用 `lsblk` 确认操作系统是否已经识别到新容量。如果没有显示新容量，用下面的命令让操作系统重新扫描块设备：

```bash
echo 1 > /sys/class/block/sdc/device/rescan
```

第二步需要在虚拟机的控制台里执行：

```bash
xfs_growfs /dev/sdc
```

> 执行 `xfs_growfs` 前请确认磁盘已经挂载。

XFS 支持在线扩容，即使正在被使用也可以。不过在磁盘负载很高的情况下，最好暂时降低 I/O，避免出现难以预料的行为。

## 系统盘

扩容系统盘（一块 QCOW2 格式的虚拟磁盘），按以下步骤操作：

1.  用 Proxmox 命令行（或图形界面）扩容虚拟磁盘。
2.  扩大分区。
3.  调整虚拟机内文件系统的大小。

首先安装 `growpart`——在没有使用 LVM 的场景下，扩容已挂载磁盘的首选工具：

```bash
apt-get install --yes cloud-guest-utils
```

> 在 Debian 中，`growpart` 命令属于 `cloud-guest-utils` 包；云镜像默认已装，ISO Netinst 镜像则没有。

在宿主机终端执行下面的命令（数值按需调整）：

```bash
qm resize 104 scsi0 +1G
```

用 `dmesg` 查看内核日志，会看到类似下面的信息（具体数字取决于原有大小和本次增加的空间）：

```console
sd 0:0:0:0: Capacity data has changed
sd 0:0:0:0: [sda] 8388608 512-byte logical blocks: (4.29 GB/4.00 GiB)
sda: detected capacity change from 6291456 to 8388608
```

此时通过 SSH 登录虚拟机，用 `lsblk` 能看到内核已经识别到新容量，但 `/dev/sda1` 分区仍是旧大小：

```console
# lsblk /dev/sda
NAME   MAJ:MIN RM SIZE RO TYPE MOUNTPOINTS
sda       8:0    0    4G  0 disk 
├─sda1    8:1    0  2.9G  0 part /
├─sda14   8:14   0    3M  0 part 
└─sda15   8:15   0  124M  0 part /boot/efi
```

在虚拟机控制台里用 `growpart` 扩大分区：

```bash
growpart /dev/sda 1
```

再用 `lsblk` 就能看到分区变化：

```console
# lsblk /dev/sdb
sda       8:0    0    4G  0 disk 
├─sda1    8:1    0  3.9G  0 part /
├─sda14   8:14   0    3M  0 part 
└─sda15   8:15   0  124M  0 part /boot/efi
```

但文件系统显示的还是原来的值：

```console
# df -h /
Filesystem      Size  Used Avail Use% Mounted on
/dev/sda1       2.8G  2.0G  629M  77% /
```

所以剩下的就是用 EXT4 的扩容工具调整文件系统：

```bash
resize2fs /dev/sda1
```

然后确认结果：

```console
# df -h /
Filesystem      Size  Used Avail Use% Mounted on
/dev/sda1       3.8G  2.0G  1.6G  57% /
```

> 也可以用 `fdisk` 和 `sfdisk` 完成这套操作，但更容易出错，而且无法自动化。

## Swap 盘

扩容 swap 盘比扩容系统盘或数据分区更简单，因为 swap 没有传统意义上的文件系统，也不需要保留数据。

扩容 swap 盘（一块 RAW 格式的虚拟磁盘），按以下步骤操作：

1.  在 Proxmox 的图形界面或命令行里扩容虚拟磁盘。
2.  临时关闭 swap。
3.  重建 swap 区域。
4.  重新启用 swap。

用 WebGUI 或终端扩容磁盘。用 WebGUI 的话，在对应的磁盘（例如 SCSI-1）上点 `Hardware > Disk action > Resize`，填入要增加的 GB 数并确认。用终端的话，在宿主机执行（数值按需调整）：

```bash
qm resize 104 scsi1 +1G
```

在虚拟机内部，先临时关闭 swap：

```bash
swapoff -a
```

然后重建 swap 区域：

```bash
mkswap /dev/sdb
```

再重新启用 swap：

```bash
swapon /dev/sdb
```

最后可以确认 `/etc/fstab` 里仍指向正确的 UUID：

```bash
swapon --show
```
