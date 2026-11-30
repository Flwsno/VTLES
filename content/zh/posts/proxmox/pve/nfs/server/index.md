+++
series = ["NFS"]
series_order = 1
summary = "在 Proxmox 集群的虚拟机里，基于 ZFS 安装、配置并优化 NFS 服务器"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve", "Nfs", "Zfs", "Vm"]
weight = 1
featureImage = "https://calabruix.es/posts/proxmox/pve/nfs/server/featured.webp"
title = "在 Proxmox 虚拟机上运行 NFS 服务器"
date = 2025-07-17
lastmod = 2025-08-13
description = "在 Proxmox 集群的虚拟机里，基于 ZFS 安装、配置并优化 NFS 服务器"
+++

[NFS](https://linux-nfs.org/) 是一种分布式文件系统协议，让客户端可以像访问本地文件一样通过网络访问文件。它常用于在网络环境中于服务器和客户端之间共享文件。

本文将在一台运行 [Debian GNU/Linux](https://www.debian.org/) 的 <abbr title="虚拟机">VM</abbr> 里安装并配置 <abbr title="网络文件系统">NFS</abbr> 服务器，该 VM 位于 [Proxmox VE](https://proxmox.com/en/products/proxmox-virtual-environment/overview) 集群上，数据盘可选地使用 <abbr title="硬盘">HDD</abbr> 上的 <abbr title="Zettabyte 文件系统">ZFS</abbr> 池。这台 NFS 服务器将用于在多个客户端（例如 Web 或应用服务器）之间共享文件。

这是使用 <abbr title="简单存储服务">S3</abbr> 兼容对象存储（例如 [MinIO](https://min.io/)、[Garage](https://garagehq.deuxfleurs.fr/) 或 [SeaweedFS](https://seaweedfs.com/)）之外的另一条思路。两种方式各有优劣，如何在它们之间选择取决于具体的用例、需求和限制。

## 下载 ISO

访问 [下载 Debian](https://www.debian.org/download) 页面及其链接的 [SHA512SUMS](https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/SHA512SUMS) 页面。你要找的是最新的 Debian 12 Bookworm Netinst ISO 及其 SHA-512 校验和。

点击你要安装该 VM 的节点，进入 `local` 存储，打开 `ISO Images` 菜单，点击 `Download from URL` 按钮：

-   把[最新 Debian 12 Bookworm Netinst ISO](https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-12.11.0-amd64-netinst.iso) 的 URL 粘贴到 `URL` 字段，点 `Query URL`，`File size` 与 `MIME type` 会被自动填入。
-   选择哈希算法 `SHA-512`，粘贴镜像的校验和。

镜像会被下载并校验。下载完成后，你会在这个节点的 `local` 存储里看到该 ISO 镜像。

或者，如果你想用终端，那么要在准备安装 VM 的那个节点上执行这些命令：

```bash
wget https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/debian-12.11.0-amd64-netinst.iso \
     --output-document=/var/lib/vz/template/iso/debian-12.11.0-amd64-netinst.iso
```

出于安全考虑，计算它的 SHA 512 校验和，并与 SHA512SUMS 文件中的值比对：

```bash
sha512sum /var/lib/vz/template/iso/debian-12.11.0-amd64-netinst.iso
wget https://cdimage.debian.org/debian-cd/current/amd64/iso-cd/SHA512SUMS -O- | grep debian-12.11.0-amd64-netinst.iso
```

## 创建 VM

这台 VM 会使用三块独立的虚拟磁盘：

-   **系统盘**：本地池上的一块小盘，存放操作系统。
-   **Swap 盘**：本地池上的一块小盘，存放 swap 空间。
-   **数据盘**：ZFS 池上一块较大的盘，存放要通过 NFS 共享的数据。

这样能简化配置，避免在多个分区上遇到磁盘空间管理的问题。系统盘用 EXT4 格式化，数据盘用 XFS 格式化，这样日后需要时还能[扩容](/posts/proxmox/pve/nfs/extending-disks/)。

因此，在安装操作系统时我们会手动分区，在系统盘和 swap 盘上创建 DOS 分区表和主分区。

### 使用图形界面

选择你要安装 VM 的节点，点击 Proxmox VE WebGUI 右上角的 `Create VM` 按钮，按向导操作。

| 标签页 | 属性 | 值 | 说明 |
| --- | --- | --- | --- |
| General | 名称 | `nfs1` | 通常是（但不一定是）主机名 |
| General | 资源池 | `databases` | 你自选的 guest 逻辑分组 [1](#fn:1) |
| General | 随启动启动 | 否 | 配置完成后会改成 `是` |
| OS | 存储 | `local` |  |
| OS | ISO 镜像 | `debian-12.11.0-amd64-netinst` |  |
| System | 处理器类型 | `host` | 以享受 AES-NI、AVX、SSE4.2 等特性 |
| System | 显卡 | 默认 |  |
| System | 机型 | 默认（i440fx） |  |
| System | BIOS | 默认（SeaBIOS） |  |
| System | SCSI 控制器 | VirtIO SCSI single | 配合 `IO thread` 提升性能 [2](#fn:2) |
| System | Qemu agent | 是 |  |
| CPU | 核心数 | 4 | 中等并发 |
| Memory | 内存（MiB） | 8192 | 中等用量，与 ZFS ARC 配置匹配 |
| Memory | 最小内存（MiB） | 4096 | 中等用量，与 ZFS ARC 配置匹配 |
| Memory | Ballooning 设备 | 是 | 动态调整 VM 的内存用量 |
| Network | 网桥 | `vmbr4002` | Proxmox guest 私有网络 |
| Network | 型号 | VirtIO（半虚拟化） | 对 Linux 性能最好、开销最低 |
| Network | MTU | 1400 | 与 Proxmox 宿主机网络 MTU 一致 |

> 使用 `host` 处理器类型会暴露现代 CPU 特性，例如 <abbr title="高级向量扩展">AVX</abbr>、<abbr title="高级向量扩展 2">AVX2</abbr>、<abbr>SSE4.2</abbr>、<abbr title="位操作指令集 1">BMI1</abbr>/<abbr title="位操作指令集 2">BMI2</abbr> 和 <abbr title="融合乘加">FMA</abbr>。我们用更好的性能与现代软件兼容性，换取了较低的可移植性——在 CPU 架构差异很大的节点之间做在线迁移时可能会失败。

在 `Disks` 标签页，按上面的说明创建三块磁盘。用左下角的 `Add` 按钮添加磁盘。

| 选项 | 系统盘 | Swap 盘 | 数据盘 | 备注 |
| --- | --- | --- | --- | --- |
| `Bus/Device` | `SCSI 0` | `SCSI 1` | `SCSI 2` | VirtIO SCSI 驱动对 discard 支持良好 |
| `Storage` | `local` | `local` | `zfspool` |  |
| `Disk size (GiB)` | 3 | 1 | 100 |  |
| `Format` | `qcow2` | `raw` | `raw` | 启用快照 |
| `Cache` | No cache | No cache | No cache | 避免与 ZFS 双重缓存 |
| `IO thread` | Yes | No | Yes | NFS 并行访问 |
| `Backup` | Yes | No | Yes | 把磁盘纳入备份任务 |
| `Async IO` | `io_uring` | `io_uring` | `io_uring` | 兼容性与可靠性最好 |
| `Discard` | Yes | Yes | Yes | 启用 TRIM/UNMAP |

> 关于数据盘，把存储选为 `zfspool` 时，向导创建的是 ZFS 卷（ZVOL）而不是虚拟磁盘。

顺带一提，在置备这台 VM 的节点上，我们通过 `/etc/modprobe.d/zfs.conf` 为 ZFS ARC 分配了 4–8 GB：

```ini
options zfs zfs_arc_max=8589934592
options zfs zfs_arc_min=4294967296
```

这样 VM 最多可用 8 GB 内存做缓存，对中等负载的 NFS 服务器来说是个不错的量。`Min. memory` 设置保证 VM 至少有 4 GB 可用内存，足够操作系统和 NFS 服务器使用。

VM id 会由 Proxmox 自动分配，但你也可以指定成某个数字。本文使用 `104` 作为 VM id。

> 别忘了把相应的 DNS 记录加进内部区域 `localdomain.com` 和反向区域 `168.192.in-addr.arpa`。

### 使用命令行

或者，如果你更愿意用终端，按下面三步就能得到同样的结果。

以防此前没做过，先创建你喜欢的资源池：

```bash
pvesh create /pools --poolid databases --comment "Database and file storage servers"
```

> 如果池已存在，命令会失败，但不会造成损害。

先创建 VM：

```bash
qm create 104 --name nfs1 --cores 4 --cpu host \
   --balloon 4096 --memory 8192 \
   --net0 virtio,bridge=vmbr4002,firewall=1,mtu=1400 \
   --scsihw virtio-scsi-single \
   --ostype l26 --bios seabios \
   --agent enabled=1,fstrim_cloned_disks=1,type=virtio \
   --ide2 local:iso/debian-12.11.0-amd64-netinst.iso,media=cdrom \
   --pool databases --description "NFS server" --onboot 0
```

然后创建并挂载系统盘、swap 盘和数据盘：

```bash
qm set 104 --scsi0 local:3,format=qcow2,iothread=1,discard=on,serial=os
qm set 104 --scsi1 local:1,format=raw,discard=on,backup=0,serial=swap
qm set 104 --scsi2 zfspool:100,format=raw,iothread=1,discard=on,serial=data
```

> 我们用了特殊语法 `STORAGE_ID:SIZE_IN_GiB` 来分配新卷。

Proxmox 按 `vm-<vmid>-disk-<diskid>` 的模板给磁盘命名，其中 `<diskid>` 是按 VM 和存储各自从零开始的索引。因此磁盘名分别是 `local:104/vm-104-disk-0.qcow2`、`local:104/vm-104-disk-1.raw` 和 `zfspool:vm-104-disk-0`。我们用 `serial` 选项让日后识别磁盘更容易。

最后配置启动顺序：

```bash
qm set 104 --boot order=scsi0
```

可选：查看我们 ZVOL 的块大小 `volblocksize`：

```bash
zfs get volblocksize zfspool/vm-104-disk-0
```

可选：检查配置：

```bash
qm config 104
```

## ZFS 卷

在 Proxmox 中，ZFS 卷（ZVOL）是 VM 数据存储中传统虚拟磁盘的替代方案。Proxmox 的 VM 创建向导通常以 `qcow2`（QEMU Copy On Write）或 `raw` 之类的格式置备磁盘镜像，它们仍是坐落在文件系统之上的文件。相比之下，ZVOL 提供由 <abbr title="Zettabyte 文件系统">ZFS</abbr> 直接管理的原生块级存储，完全消除了文件层。这带来性能收益、块级快照以及更顺滑的扩容能力，在通过 NFS 导出数据时尤其相关。

澄清一下：ZVOL 并不提供 `/var/lib/vz/images/104/vm-104-disk-1.raw` 那种「raw 镜像格式」，磁盘本身就是一个由 ZFS 管理的块设备，例如 `/dev/zvol/zfspool/vm-104-disk-0`（实际是 `/dev/zd0`），即没有文件、没有虚拟层。因此使用 ZVOL 时，你避免了向位于 ZFS dataset[3](#fn:3) 里的文件写入、也避免了 QEMU 走文件 I/O 层，转而得到一个由 ZFS 直接支撑的原生块设备。这意味着更好的同步与性能，尤其是对频繁写入的负载。

需要强调的是，我们并没有在 VM 内把 ZFS 当文件系统用。我们用 ZFS 承载一个块设备，然后在 VM 内用 <abbr title="第四代扩展文件系统">EXT4</abbr> 或 <abbr title="X 文件系统">XFS</abbr> 去格式化它。

在我们的场景里，创建 VM 时把存储选为 `zfspool`，就等于为数据盘选了 ZVOL，从而能享受快照、压缩等特性。它的行为完全像一块物理磁盘：在我们创建之前没有文件系统也没有分区表。在 VM 内，ZVOL 会显示为一块新的物理磁盘（例如 `/dev/sdc`），在我们格式化之前完全是空的。

## 安装系统

VM 创建好后，点击它的 `Console` 菜单，点 `Start` 按钮。启动后会显示图形化安装程序。选择第二项 `Install`，切到文本模式。

继续配置语言与键盘布局。示例选项：

-   语言：English
-   地区：Europe, Spain
-   Locale：United States（`en_US.UTC-8`）
-   键盘映射：Spanish

接下来会尝试通过 DHCP 自动配置网络。如果你不用 DHCP，它会超时并显示错误信息。选择 `Continue`，在下一个界面选 `Configure network manually`。示例选项：

-   IP 地址：`192.168.0.4/24`
-   网关：（留空）
-   域名服务器地址：`192.168.0.239 192.168.0.241`
-   主机名：`nfs1`
-   域名：`localdomain.com`
-   root 密码：（自填）
-   新用户全名：Systems Administrator
-   账号用户名：`devops`
-   新用户密码：（自填）
-   时区：Madrid

> 集群里的 guest 通过 HTTP 代理访问 Debian 软件包仓库，因此网关留空。

接下来是分区。选择「Manual」选项，配置系统盘和 swap 盘。暂时忽略数据盘。

第一块盘（系统）：

-   选中 `SCSI (0,0,0)` 磁盘（例如 `sda`）。
-   接受在该设备上创建新的空分区表。
-   选中显示可用未分配空间的 `pri/log free space` 占位项。
-   选择 `Create a new partition`。使用全部可用空间（默认选项），分区类型选 `Primary`。
-   设置以下选项：
    -   用途：`Ext4 journaling file system`。
    -   挂载点：`/`
    -   挂载选项：`discard`、`noatime`、`nodiratime`
    -   卷标：`os`
    -   保留块：1%
    -   典型用法：`standard`
    -   可启动标志：`on`
-   选择 `Done setting up the partition`。

第二块盘（swap）：

-   选中 `SCSI (0,0,1)` 磁盘（例如 `sdb`）。
-   接受在该设备上创建新的空分区表。
-   选中显示可用未分配空间的 `pri/log free space` 占位项。
-   选择 `Create a new partition`。使用全部可用空间（默认选项），分区类型选 `Primary`。
-   设置以下选项：
    -   用途：`swap area`。
    -   可启动标志：`off`
-   选择 `Done setting up the partition`。

第三块盘（数据）：

-   安装过程中忽略第三块 `SCSI (0,0,2)` 磁盘（例如 `sdc`）。

选择 `Finish partitioning and write changes to disk`，确认把改动写入磁盘。安装程序会安装基础系统。

> 上面用到的 SCSI 磁盘与 `/dev/sdX` 设备名之间的对应关系并无保证。安装程序会显示磁盘大小，可以帮你辨认。

安装程序下一步是配置软件包管理器。当提示 `Scan extra installation media?` 时，选 `No`。然后设置：

-   Debian 归档镜像国家：Germany
-   Debian 归档镜像：`deb.debian.org`
-   HTTP 代理信息：`http://apt.localdomain.com:8080/`

代理探测之后会更新软件包索引。然后安装程序会用新软件包升级基础系统（如果有）。完成后，决定是否参与软件包使用调查，再在软件选择界面勾选 `SSH server` 与 `Standard system utilities`（默认值），继续。

最后一步是安装 GRUB 引导程序。选择把 GRUB 装到主盘 `/dev/sda (scsi-0QEMU_QEMU_HARDDISK_drive-scsi0)`。安装完成后选 `Continue` 重启。

重启后用 WebGUI 把 VM 停掉，再进入该 VM 的 `Options > Boot order` 菜单，确认 `scsi0` 磁盘排在第一位、并且（可选）只启用它。然后进入 `Hardware > CD/DVD Drive (ide2)` 条目，选择 `Do not use any media`。

现在可以启动 VM 了。

## 配置系统

对操作系统做一些基础配置。

把集群公钥加入 `root` 用户的 `~/.ssh/authorized_keys`，并确认能从你的 Ansible 控制机（经跳板机或等价手段）连接上来。

把 swappiness 降到最低以减少 NVMe 磁盘的写入量，在 VM 内设置 `vm.swappiness`（swappiness 是由 guest 操作系统控制的内核级参数）：

```bash
echo "vm.swappiness=1" | tee /etc/sysctl.d/99-swap.conf
sysctl --load=/etc/sysctl.d/99-swap.conf
```

确认 trim 支持正常工作：

```bash
fstrim --verbose /
```

我们集群里既没有 VM 也没有 LXC 有网关，因此它们用 APT 代理来更新软件包。安装系统时提供的信息被安装程序写进了 `/etc/apt/apt.conf`。要么编辑该文件，要么创建 `/etc/apt/apt.conf.d/00aptproxy` 并加上对 HTTPS 的支持：

```ini
Acquire::http { Proxy "http://apt.localdomain.com:8080/"; };
Acquire::https { Proxy "http://apt.localdomain.com:8080/"; };
```

一些值得安装的额外软件包：

```bash
apt-get update
apt-get install --yes ccze dnsutils jq net-tools nmap rsync tcpdump
```

配置系统主机名及相关设置：

```text
hostnamectl set-hostname nfs1
hostnamectl set-deployment staging
hostnamectl set-chassis "vm"
hostnamectl set-location "Data Center Park Helsinki, Finland"
```

> Hetzner 在官网上维护着[机房列表](https://www.hetzner.com/unternehmen/rechenzentrum/)。

服务器应始终存储 <abbr title="协调世界时">UTC</abbr>。本地时间只是展示层的事情，只有人需要看。可以用 `timedatectl status` 查看服务器时区，必要时把时区设为 `UTC`：

```bash
timedatectl set-timezone Etc/UTC
```

## 格式化数据盘

如前所述，我们并没有在 VM 内把 ZFS 当文件系统用。我们用 <abbr title="Zettabyte 文件系统">ZFS</abbr> 承载一个块设备（数据盘），然后在 VM 内用 <abbr title="X 文件系统">XFS</abbr> 去格式化它。

此外，如果你像大多数系统安装程序那样在 VM 内创建了分区，那么日后扩容仍然要做分区算术（例如用 `parted`、`fdisk` 或 `sfdisk` 调整大小）。相反，如果直接使用整块设备（即不带分区表、直接格式化 `/dev/sdc`），扩容就简单得多。

因此，在 VM 内只剩格式化数据盘这一步。以 `root` 用户安装所需软件包：

```bash
apt-get install --yes xfsprogs
```

然后用 `lsblk` 命令识别磁盘（例如 `sdc`），再格式化它：

```bash
mkfs.xfs -b size=4096 /dev/sdc
```

遗憾的是，使用 Debian 12 Bookworm 时，我们无法把 XFS 的块大小（4K）与 ZVOL 的 `volblocksize`（8K）对齐，因为内核页大小是 4K（大多数 x86\_64 Linux 系统的标准），而 XFS 要求块大小小于或等于页大小。

虽然我们可以从 [Debian Backports 安装 6.12 内核](https://packages.debian.org/bookworm-backports/linux-image-amd64)（它支持[大块大小](https://kernelnewbies.org/KernelProjects/large-block-size)（LBS）），但仍然缺少足够新、能理解 LBS 文件系统的 `xfsprogs`（至少 6.5），而这个包没有被回移。我们唯一的选择是升级到 Debian 13。

不过，即便我们的 XFS 块大小是 4K，ZVOL 仍会在磁盘上把写入聚合进 8K 块，这能提升机械盘上的性能并减少碎片。

> 无论你的 ZFS 存储池用的是什么 `ashift` 值，把 XFS 的块大小与 ZVOL 的块大小对齐总是有益的。

所以，最后收尾：创建挂载点，用 `blkid` 命令取得新磁盘的 UUID，并配置 `/etc/fstab` 使其开机自动挂载：

```bash
mkdir /srv/nfs
blkid /dev/sdc
echo 'UUID=333e6175[..] /srv/nfs xfs noatime 0 2' >> /etc/fstab
systemctl daemon-reload
mount /srv/nfs
```

如果你是用终端创建的虚拟磁盘，那么可以借助 `serial` 选项跳过 `blkid` 命令，简化 `/etc/fstab` 条目：

```console
# /etc/fstab
/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_data /srv/nfs xfs noatime 0 2
```

你可能会注意到 `blkid /dev/sdc` 的输出里有 `BLOCK_SIZE="512"`，或者与你格式化时使用的值不同的其他值。这是因为 ZVOL 抽象了物理块，向 guest 呈现虚拟的 512 字节扇区。这在 ZFS 里是写死的，无法通过 `volblocksize` 配置。而且 `ashift` 与 `volblocksize` 优化的是存储效率，并不影响呈现给 guest 的扇区大小。

> 日后可以用 `xfs_info /dev/sdc` 查看格式化时使用的参数。

为了更好的性能与控制力，我们不用 `discard` 挂载选项，而是定期运行 `fstrim`：

```text
systemctl enable fstrim.timer
```

## NFS 服务器

安装所需软件包：

```bash
apt-get install --yes nfs-kernel-server
```

NFS 挂载的目录并不属于挂载它的那个系统。因此默认情况下，NFS 服务器拒绝执行需要超级用户权限的操作（例如重新分配属主）。

NFS 可以配置成允许客户端系统上的可信用户执行超级用户任务，但这会引入风险，因为这样的用户可能取得整个宿主系统的 root 权限。

在我们的例子里，会创建一个通用的 NFS 挂载，使用 NFS 默认行为，存放通过内容管理系统上传的文件。由于 NFS 以 `nobody:nogroup` 凭据操作，我们把这个子目录的属主设为它们。

```bash
mkdir --parents /srv/nfs/myapp
chown nobody:nogroup /srv/nfs/myapp
```

作为安全措施，NFS 会把客户端上所有 `root` 操作转换成 `nobody:nogroup` 凭据。因此我们需要把目录属主改成与之匹配。

NFSv4 的支持在 2003 年标准化，所以我们假定所有客户端与服务器都使用这个协议版本。`nfs-kernel-server` 2.6.2（Debian 12 Bookworm）当然支持 NFSv4。

NFSv4 导出通常位于一个公共伪根之下，本例中是 `/srv/nfs`。宿主以 `fsid=0` 导出这个顶层目录，客户端挂载其子路径，例如 `/myapp`。

现在可以编辑 `/etc/exports` 文件来导出共享了：

```properties
/srv/nfs \
    myapp1.localdomain.com(rw,async,no_subtree_check,root_squash,fsid=0) \
    myapp1.localdomain.com(rw,async,no_subtree_check,root_squash,fsid=0)

/srv/nfs/myapp \
    myapp1.localdomain.com(rw,async,no_subtree_check,root_squash) \
    myapp2.localdomain.com(rw,async,no_subtree_check,root_squash)
```

逐个看这些选项：

-   `rw`：允许客户端读写该卷。
-   `async`：指示 NFS 在收到数据后立即回复客户端的写请求，而不等数据写入磁盘。这会带来更好的性能，但以数据完整性为代价。
-   `no_subtree_check`：避免每个请求都要检查某个文件是否仍在导出树中可用（例如客户端请求重命名一个仍被其他客户端打开的文件时）。
-   `root_squash`：出于安全考虑，把客户端的 `root` 用户映射为 `nobody`（默认行为）。
-   `fsid=0`：定义 NFSv4 的根导出。

如果你的负载对延迟不敏感，建议用默认的 `sync` 模式而不是 `async`，这样 NFS 会被强制在回复前把改动写入磁盘。这会降低操作速度，但带来更稳定一致的交互。

> `fsid=0` 选项并非 root 访问所需，而是用来定义 NFSv4 根导出的。

NFS 把宿主机的搜索域当作自己的主域。本例中这样是正确的，但如果你想把这件事写明确，编辑 `/etc/idmapd.conf` 文件：

```ini
[General]
Domain = localdomain.com
```

然后重启相应的守护进程：

```bash
systemctl restart nfs-idmapd
```

导出改动，可选地确认导出配置：

```bash
exportfs -ra
exportfs -v
```

最后，验证配置是否正常工作：

```bash
showmount -e nfs1.localdomain.com
```

视预期负载而定，你可能想增加内核启动的 NFS 线程数（`nfsd`）：

```bash
echo "RPCNFSDCOUNT=32" >> /etc/default/nfs-kernel-server
```

并重启相应的守护进程：

```bash
systemctl restart nfs-server
```

增加这个数值能提升性能，尤其在高负载下，因为它让服务器可以处理更多并发 NFS 请求。不过线程过多会引入开销，甚至可能导致性能下降。

### 防火墙

最后，我们还需要调整 VM 上的防火墙规则。此刻你应当已经为客户机与宿主机都创建了别名，通过 `Datacenter > Firewall > Alias` 菜单。

```ini
# /etc/pve/firewall/cluster.fw

[ALIASES]

ipv4_private_ansible1 192.168.0.1 # Ansible Controller
ipv4_private_nfs1 192.168.0.4 # NFS: Staging
ipv4_private_myapp1 192.168.0.5 # My app: Staging
ipv4_private_myapp2 1291.68.0.6 # My app: Staging
```

而且你大概已经为运行应用的这两个 LXC 建了 IP 集：

```ini
# /etc/pve/firewall/cluster.fw

[IPSET private_myapp_staging] # My App guests

ipv4_private_myapp1
ipv4_private_myapp2
```

那么，就可以为 NFS 服务器宿主机创建一个安全组：

```ini
# /etc/pve/firewall/cluster.fw

[group nfs_staging] # Default rules for NFS servers

IN ACCEPT -source +private_myapp_staging -p udp -dport 2049 -log nolog # Allow NFS traffic
IN ACCEPT -source +private_myapp_staging -p tcp -dport 2049 -log nolog # Allow NFS traffic
```

最后，把这个安全组加到 `nfs1` 这个 guest 上：

```ini
# /etc/pve/firewall/<VMID>.fw

[RULES]
GROUP nfs_staging -i net0 # Allow access to NFS from guests
```

## NFS 客户端

要从客户端访问 NFS 共享，首先需要备好使用标准 `mount` 命令挂载 NFS 共享所必需的用户态工具与内核支持模块。除安装之外，正确的用户与组 ID 对齐对保留文件属主与权限也很重要。

最后，我们需要用恰当的选项配置 `/etc/fstab`，以便重启后挂载依然存在。

### 在 VM 中

客户端侧对 NFS 的支持需要安装 `nfs-common` 包。先把它装上：

```bash
apt-get install --yes nfs-common
```

假设我们的应用 `myapp` 由用户 `myappuser` 运行，该用户属于组 `myappgroup`。因此这个用户需要访问共享卷里的文件。在作为 NFS 客户端的 guest 上创建挂载点：

```bash
mkdir /mnt/files
chown myappuser:myappgroup /mnt/files
```

然后可以手工测试能否访问 NFS 导出：

```bash
mount --types nfs4 nfs1.localdomain.com:/myapp /mnt/files
umount /mnt/files
```

要让它生效，`myappuser` 用户与 `myappgroup` 组必须同时存在于服务端和客户端，且 `UID` 与 `GID` 分别一致。

在我们的例子里，在客户端执行 `id myappuser` 显示用户与组的 id 都是 1001：

```bash
uid=1001(myappuser) gid=1001(myappgroup) groups=1001(myappgroup),117(ssl-cert)
```

所以需要在运行 NFS 服务器的 `nfs1` guest 上创建相同的用户和组：

```bash
groupadd --gid 1001 myappgroup
useradd --uid 1001 --gid 1001 --no-create-home --shell /bin/false myappuser
```

如果共享卷 `/srv/nfs/myapp` 里已经有文件，需要递归重新分配属主：

```bash
chown --recursive myappuser:myappgroup /srv/nfs/myapp
```

这样跨挂载点的文件属主就正确了。挂载时无需额外传任何选项。

要让远程卷在重启后自动挂载，需要在 `/etc/fstab` 里加入相应条目：

```properties
# /etc/fstab. Static file system information
#
nfs1.localdomain.com:/myapp /mnt/files nfs4 auto,rw,suid,nouser,async,_netdev,nofail,noatime,nodiratime,nolock,rsize=65536,wsize=65536 0 0
```

选项说明：

-   `nfs4`：使用 NFS 第 4 版。
-   `auto`：允许开机自动挂载。
-   `rw`：以读写方式挂载。
-   `nosuid`：禁用 SUID/SGID 位。
-   `nouser`：只有 root 能挂载。
-   `async`：使用异步 I/O。
-   `_netdev`：确保在网络就绪后才挂载。
-   `nofail`：即使 NFS 挂载失败，系统也能启动。
-   `noatime`：禁止更新文件的访问时间戳。
-   `nodiratime`：在读取或遍历目录时减少元数据写入。
-   `nolock`：禁用 NFS 文件锁（避免在客户端需要 `rpc.statd`），除非你的应用内部依赖文件锁——对图片这类基于文件的上传并不常见。
-   `rsize=65536`：读缓冲区大小，即客户端单次请求可以从服务器读取的最大字节数。
-   `wsize=65536`：写缓冲区大小，即客户端单次写请求可以发给服务器的最大字节数。

关于 `rsize` 与 `wsize`，数值越大，大顺序读写所需的 RPC 调用越少，吞吐越好。对小随机写则影响不大。65536 字节等于 64 kB，通常是大多数现代 NFS 服务端与客户端支持的最大值。

另外注意我们没有用 `defaults` 选项，因为它包含 `dev`、`suid` 和 `exec`，而这些并不适用于我们的场景：

-   `suid`：允许程序带 set-user-identifier（SUID/SGID）位运行。
-   `dev`：解释文件系统上的设备特殊文件。
-   `exec`：允许执行二进制文件。

我们不需要指定用户或组，因为属主会按 UID/GID 生效。

关于配置文件末尾的两个零：

-   `dump` 告诉 `dump` 备份工具是否要备份这个文件系统。
-   `fs_passno` 控制 `fsck` 是否在开机时检查该文件系统。

对网络文件系统，两者都保持禁用。

现在可以用刚配置的选项挂载该卷了：

```bash
mount /mnt/files
```

### 在 LXC 中

当 NFS 客户端是非特权 LXC 时，无法直接挂载 NFS，因为 [AppArmor](https://apparmor.net/) 不允许。这种场景下的替代做法是先在 Proxmox 宿主机上挂载共享，再把它 bind 到容器里。

除了在我们多租户环境中的安全风险之外，这种配置还会降低隔离性、需要宿主机级特权，并增加集群复杂度（所有节点都要挂载相同的 NFS 路径，guest 才能迁移）。

但如果把 LXC 配成特权容器，就可以照搬在客户端 VM 上做的步骤。以安全换便利：特权 LXC 的隔离性不如非特权容器，因此宿主内核的问题或崩溃会影响所有容器以及 LXC 内的 NFS 挂载。而且在线迁移或备份期间，NFS 挂载会中断，或导致这些任务无法成功完成。

总而言之，使用 LXC 时推荐用 S3 兼容的对象存储来存放文件。

## 多个共享

最终你可能会需要 NFS 服务器共享多个卷，可能是给一个平台里的不同应用用。你可能既有跨应用共享的卷，也有面向同一组应用的不同共享。

例如，可以在承载 NFS 服务器的 VM 里创建这样的目录结构：

```shell
# tree -L 1 /srv/nfs
/srv/nfs/
├── allapps
│   └── files
├── newapp
│   ├── media
│   ├── static
│   └── tmp
└── oldapp
    ├── docs
    └── tmp
```

遗憾的是，NFS 的 `exports` 文件（`/etc/exports`）不支持变量、宏、include 或类预处理器语法——比如在一处定义公共选项再复用。它是一个扁平文件，每一行都必须完全展开、被 `exportfs` 系统按字面解释。

因此在让 `/etc/exports` 更可读这件事上，我们最多只能做到：

-   清晰使用换行与缩进。
-   尽可能避免重复的选项。
-   当一组主机共享相同选项时把它们归在一起。

基于这些前提，为匹配上面的结构，我们会把 NFS 服务器的 `/etc/exports` 改成这样：

```properties
# Root of export tree
/srv/nfs \
    oldapp1.localdomain.com(rw,async,no_subtree_check,root_squash,fsid=0) \
    oldapp2.localdomain.com(rw,async,no_subtree_check,root_squash,fsid=0) \
    newapp1.localdomain.com(rw,async,no_subtree_check,root_squash,fsid=0) \
    newapp2.localdomain.com(rw,async,no_subtree_check,root_squash,fsid=0)

# All apps
/srv/nfs/allapps/files \
    oldapp1.localdomain.com(rw,async,no_subtree_check,root_squash) \
    oldapp2.localdomain.com(rw,async,no_subtree_check,root_squash) \
    newapp1.localdomain.com(rw,async,no_subtree_check,root_squash) \
    newapp2.localdomain.com(rw,async,no_subtree_check,root_squash)

# New app
/srv/nfs/newapp/media \
    newapp1.localdomain.com(rw,async,no_subtree_check,root_squash) \
    newapp2.localdomain.com(rw,async,no_subtree_check,root_squash)

/srv/nfs/newapp/static \
    newapp1.localdomain.com(rw,async,no_subtree_check,root_squash) \
    newapp2.localdomain.com(rw,async,no_subtree_check,root_squash)

/srv/nfs/newapp/tmp \
    newapp1.localdomain.com(rw,sync,no_subtree_check,root_squash) \
    newapp2.localdomain.com(rw,sync,no_subtree_check,root_squash)

# Old app
/srv/nfs/oldapp/docss \
    oldapp1.localdomain.com(rw,async,no_subtree_check,root_squash) \
    oldapp2.localdomain.com(rw,async,no_subtree_check,root_squash)

/srv/nfs/oldapp/tmp \
    oldapp1.localdomain.com(rw,sync,no_subtree_check,root_squash) \
    oldapp2.localdomain.com(rw,sync,no_subtree_check,root_squash)
```

在每台客户端 VM 上，我们会用 `mkdir` 创建必要的挂载点，并用 `chown` 设置正确权限。

```shell
# New app guest
# tree -L 1 /mnt
/mnt
├── files
├── media
├── static
└── tmp

# Old app guest
# tree -L 1 /mnt
/mnt
├── docs
├── files
└── tmp
```

最后，在调整客户端 VM 的 `/etc/fstab` 时，除了把路径写对，还要确保只挂载叶子节点：

```properties
# New app guest
# /etc/fstab
nfs1.andromedant.com:/allapps/files /mnt/files  nfs4 auto,rw,suid,nouser,async,[..] 0 0
nfs1.andromedant.com:/newapp/media  /mnt/media  nfs4 auto,rw,suid,nouser,async,[..] 0 0
nfs1.andromedant.com:/newapp/static /mnt/static nfs4 auto,rw,suid,nouser,async,[..] 0 0
nfs1.andromedant.com:/newapp/tmp    /mnt/tmp    nfs4 auto,rw,suid,nouser,sync,[..]  0 0
```

> 所有客户端 VM 都遵循类似模式。

举例来说，在这个场景里我们还顺带为 `tmp` 共享启用了同步写，因为我们不希望任何消费者从某个工作队列取到任务后，去读还没落盘的数据。

## 批量导入文件

NFS 服务器准备好了，NFS 客户端也准备好了。现在需要把现有文件从原来的位置复制到共享卷里的新位置。

用 Rsync 做这次初始批量传输看起来最合理：在维护窗口内，在运行旧应用的 VM 上执行 `rsync` 命令把文件送到挂载点，然后切换路径。不过，通过 NFS 使用 Rsync 很可能是效率最低的方式，原因如下：

1.  元数据开销。NFS 对每次文件操作（`stat`、`open`、`read`、`close`）都需要单独的网络往返。对小文件来说这造成巨大开销。例如同步 10,000 个小文件需要 40,000 次以上网络请求。
    
2.  缺乏真正的并行。NFS 操作默认是顺序的，而 Rsync 逐个处理文件，放大了延迟。
    
3.  协议限制。尽管 NFSv4 在复合操作（一次请求多个动作）上相对 NFSv3 是巨大进步，但仍不如 SSH 这类原生协议高效。
    
4.  写屏障。默认情况下 NFS 强制严格的写顺序（同步写），拖慢小文件操作。我们的共享设成了 `async`，所以这个问题对我们影响较小。
    

作为参考，以下是 1 GB 的 10 kB 文件的大致估算：

| 方式 | 耗时 | 网络请求数 |
| --- | --- | --- |
| Rsync | 8m 22s | 约 120,000 |
| Rsync（`--inplace`） | 4m 15s | 约 80,000 |
| SSH 上的 Tar | 0m 48s | 1 |
| 并行 Rsync（16 并发） | 1m 12s | 16,000 |

此外，取决于归档大小，你可能想把这次操作拆成多次执行，用任何可行的标准每次处理一块（例如按子目录）。

把正在构建的归档内容直接通过管道送进 SSH，是使用 Tar 的一个合理选择：

```bash
tar cf - /opt/oldapp/files | ssh nfs1.localdomain.com "tar xf - -C /srv/nfs/allapps/"
```

另一个合理选择是通过 SSH 直接使用 Rsync，从客户端 VM 直连服务器 VM，不走 NFS 挂载点。

```bash
rsync --archive --no-owner --no-group --progress --delay-updates \
      --timeout=5 --delete --delete-delay \
      --rsh='/usr/bin/ssh -p 22 -o StrictHostKeyChecking=no' \
      /opt/oldapp/files/ nfs1.localdomain.com:/srv/nfs/allapps/files/
```

就最高速度而言，对 `rsync` 负载，基于 SSH 的传输由于协议开销更低，总会胜过 NFS。不过，在初始同步之后的增量更新中，在 NFS 上使用调优过的 `rsync` 已经足够好用：

```bash
rsync --archive --no-owner --no-group --progress \
      --inplace --whole-file --recursive --links --delete \
      /opt/oldapp/files /mnt/files/
```

关键选项：

-   `--inplace`：直接写入目标文件（避免临时文件重命名，减少 rename 操作）。
-   `--whole-file`：发送整个文件（禁用增量传输，绕过缓慢的 rsync diff）。
-   `--no-owner --no-group`：不尝试修改属主（这会需要额外的网络请求）。

如有必要，你需要在运行 NFS 服务器的 guest 上事后手工重新分配文件属主。

---

1.  通过 `Datacenter > Permissions > Pools` 菜单管理。[↩︎](#fnref:1)
    
2.  自 Proxmox VE 7.3 起新建 Linux VM 的默认值。每块磁盘都有各自的 VirtIO SCSI 控制器，QEMU 会在专用线程中处理该磁盘的 IO。[↩︎](#fnref:2)
    
3.  ZFS 中有三类 dataset：遵循 POSIX 规则的文件系统、在 `/dev` 下作为真实块设备存在的卷（ZVOL），以及它们的快照。[↩︎](#fnref:3)
