+++
summary = "在 Proxmox 上使用 cloud-init、云镜像与 Ansible 置备 Debian 虚拟机"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve", "Cloud-Init", "Vm", "Ansible"]
weight = 57
featureImage = "https://calabruix.es/posts/proxmox/pve/cloud-init/featured.webp"
title = "在 Proxmox 上用 Cloud-Init 与 Ansible 置备虚拟机"
date = 2025-08-03
lastmod = 2025-10-20
description = "在 Proxmox 上使用 cloud-init、云镜像与 Ansible 置备 Debian 虚拟机"
+++

本文介绍如何创建一个基于 Cloud-Init 的模板，供在 Proxmox 集群中新建 VM 时克隆使用。Proxmox 本身就提供从现有 VM 创建模板以便日后复用的机制，但让模板具备 Cloud-Init 能力，会极大推进自动化。此外，Ansible 还能帮我们把整个流程收尾得很漂亮。

## 云镜像

云镜像是为云基础设施（例如 <abbr title="虚拟专用服务器">VPS</abbr>、<abbr title="虚拟机">VM</abbr>）准备的、已配置好操作系统的轻量快照。它提供了一种跨平台、可重复地创建完全一致机器副本的方式。

Debian 提供了操作系统的[官方云镜像](https://cloud.debian.org/images/cloud/)，打包成适合云平台的格式（例如 `qcow2`、`raw`），其中包含 Cloud-Init 这类工具，便于在启动时自动完成配置与定制。

> 云镜像并不适合直接安装到物理硬件上。

## Cloud-Init

[Cloud-Init](https://cloud-init.io/) 是云实例初始化的行业标准做法。启动过程中，它会识别自己运行在什么云上，并据此初始化系统。配置指令可以复用，且总能得到一致、可靠的结果。

Cloud-Init 能处理新实例创建时通常要做的一系列任务：设置主机名与默认 locale、配置网络接口、创建用户账户、生成 SSH 密钥，甚至执行脚本。这简化了部署流程——所有云实例都会以相同方式自动配置，降低人为出错的概率。

整个过程分两个阶段。第一阶段是早期的（本地）启动阶段，在网络启用之前。第二阶段是较晚的启动阶段，此时 Cloud-Init 已经应用了网络配置。

早期启动时，Cloud-Init 发现数据源、从中获取全部配置数据，并配置网络。

晚期启动时，Cloud-Init 执行那些对置备并非关键的任务。你需要的实例定制就在这里完成。这一步可以通过与 Ansible 交互来完成。

## 下载 ISO

我们将使用 `qcow2`（QEMU Copy On Write）格式的 `genericcloud` 版本镜像。

由于节点 `ISO Images` 菜单里的 `Download from URL` 按钮只允许下载 ISO 格式的镜像，我们改用终端来完成这项操作。

我们会使用 Debian 13 Trixie 的[云镜像](https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-amd64.qcow2)和 [SHA 512 校验和](https://cloud.debian.org/images/cloud/trixie/latest/SHA512SUMS)。

在第一个节点（例如 `proxmox1`）上下载镜像：

```bash
mkdir --parents /var/lib/vz/template/cloud
wget https://cloud.debian.org/images/cloud/trixie/latest/debian-13-genericcloud-amd64.qcow2 \
     --output-document=/var/lib/vz/template/cloud/debian-13-genericcloud-amd64.qcow2
```

出于安全考虑，计算它的 SHA 512 校验和，并与 SHA512SUMS 文件中的值比对：

```bash
sha512sum /var/lib/vz/template/cloud/debian-13-genericcloud-amd64.qcow2
wget --quiet https://cloud.debian.org/images/cloud/trixie/latest/SHA512SUMS -O- \
  | grep debian-13-genericcloud-amd64.qcow2
```

可选：把 `qcow2` 镜像复制到其余节点（按你的集群调整）：

```bash
NUM_NODES=$(pvecm nodes | grep -cE '^\s+[0-9]+\s+[0-9]+\s+proxmox[0-9]+')
SRC_FILE="/var/lib/vz/template/cloud/debian-13-genericcloud-amd64.qcow2"
for i in `seq 2 ${NUM_NODES}`
do
  echo "Copying `basename ${SRC_FILE}` to proxmox${i}"
  rsync --rsh=ssh ${SRC_FILE} proxmox${i}:/var/lib/vz/template/cloud/
done
```

对 Debian 12 和 11，流程类似，只是要下载不同的镜像：

-   Debian 12 Bookworm 的[云镜像](https://cloud.debian.org/images/cloud/bookworm/latest/debian-12-genericcloud-amd64.qcow2)与 [SHA 512 校验和](https://cloud.debian.org/images/cloud/bookworm/latest/SHA512SUMS)。
-   Debian 11 Bullseye 的[云镜像](https://cloud.debian.org/images/cloud/bullseye/latest/debian-11-genericcloud-amd64.qcow2)与 [SHA 512 校验和](https://cloud.debian.org/images/cloud/bullseye/latest/SHA512SUMS)。

## 制作模板

我们需要先创建一台虚拟机，再把它变成模板。Proxmox 的向导不允许创建没有镜像的 VM，而它又只接受 ISO 镜像。所以我们只能借助终端。

作为示例，我们为 Debian 12 创建 id 为 9000 的 VM。对其他 Debian 版本，你可以使用递增的 id，并相应调整命令。

以防此前没做过，先创建你喜欢的资源池：

```bash
pvesh create /pools --poolid templates --comment "Templates for VMs"
```

首先，创建一台空虚拟机：

```bash
qm create 9000 --name "debian-12-tmpl" --cores 2 --cpu host \
   --balloon 1024 --memory 2048 --onboot 0 \
   --net0 virtio,bridge=vmbr4002,firewall=1,mtu=1400 \
   --scsihw virtio-scsi-single \
   --ostype l26 --bios seabios \
   --agent enabled=1,fstrim_cloned_disks=1,type=virtio \
   --pool templates --description "Debian 12 Bookworm cloud template"
```

使用 `host` 处理器类型会暴露现代 CPU 特性，例如 <abbr title="高级向量扩展">AVX</abbr>、<abbr title="高级向量扩展 2">AVX2</abbr>、<abbr>SSE4.2</abbr>、<abbr title="位操作指令集 1">BMI1</abbr>/<abbr title="位操作指令集 2">BMI2</abbr> 和 <abbr title="融合乘加">FMA</abbr>。我们用更好的性能与现代软件兼容性，换取了较低的可移植性——也就是说，在 CPU 架构差异很大的节点之间做在线迁移时可能会失败。

可选：给 VM 打上标签，便于日后识别：

```bash
qm set 9000 --tags debian12,local
```

> 使用很大的 VM ID 并不是必须的，只是在我们集群里快速识别 VM 模板的一种简便做法。

接下来，把云镜像导入为一块磁盘：

```bash
qm disk import 9000 --format qcow2 \
   /var/lib/vz/template/cloud/debian-12-genericcloud-amd64.qcow2 local
```

在 Proxmox 中，`raw` 和 `qcow2` 是常见的磁盘镜像格式，各有优缺点。前者因简单而性能可能更好，后者提供快照、压缩、动态扩容等能力，代价是轻微的性能开销。如何选择取决于具体需求和底层存储类型[1](#fn:1)。

接着，把磁盘挂到 VM 上：

```bash
qm set 9000 --scsi0 local:9000/vm-9000-disk-0.qcow2,format=qcow2,iothread=1,discard=on,serial=os
```

使用 `virtio-scsi-single` 类型的虚拟 SCSI 控制器并设置 `serial` 属性，有助于为磁盘保证一个一致且唯一的标识（例如 `/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_os`），从而可以安全地在 Ansible playbook 和配置文件中使用。

> 如果你始终使用 `virtio-scsi-single` 并且总是为每块磁盘设置唯一的 `serial`，那么 `/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_<serial>` 符号链接在重启和克隆之后都会保持稳定，与设备顺序无关。但若更换控制器类型、省略或修改 serial，或升级到改变了磁盘呈现方式的 Proxmox/QEMU 版本，就可能得到不同的符号链接。

下一步是配置一个 CD-ROM 驱动器，用来把 Cloud-Init 数据传给 VM：

```bash
qm set 9000 --ide2 local:cloudinit
```

> `--cdrom` 是 `--ide2` 的别名。使用 `--ide2` 会同时设置 `media=cdrom`。

为了能直接从 Cloud-Init 镜像启动，需要把启动参数设为 `order=scsi0`，把 <abbr title="基本输入输出系统">BIOS</abbr> 限制为只从这块磁盘启动。这会加快启动，因为它跳过了对可启动 CD-ROM 的探测。

```bash
qm set 9000 --boot order=scsi0
```

对很多 Cloud-Init 镜像来说，需要配置串口控制台并把它用作显示输出。但如果这个配置对某个镜像不生效，就切回默认显示。

```bash
qm set 9000 --serial0 socket --vga serial0
```

现在，打开刚创建、尚未启动的 9000 号 VM 的 `Cloud-Init` 菜单，用一些默认值配置以下选项（按需调整）：

-   用户：`ansible`
-   密码：`<password>`
-   DNS 域：`localdomain.com`
-   DNS 服务器：`192.168.0.2 192.168.0.3`
-   SSH 公钥：`ssh-ed25519 AAAAC3N [..] Ansible`
-   IP 配置（net0）：`DHCP`

为你的 `ansible` 用户生成一个随机密码，存进密码库（例如 [Proton Pass](https://proton.me/pass) 或 [Vaultwarden](https://github.com/dani-garcia/vaultwarden)），同时加进 Ansible vault，后面置备 VM 时要用。

配置完成后，别忘了点 `Regenerate image` 按钮，更新存放 Cloud-Init 配置的 CD-ROM。也可以用下面的终端命令：

```bash
qm cloudinit update 9000
```

为了让模板小而简单，我们只用一块磁盘。后面会再加一块作 swap。下表是本模板磁盘配置的汇总：

| 选项 | 系统盘 | 说明 |
| --- | --- | --- |
| `Bus/Device` | `SCSI 0` | VirtIO SCSI 驱动对 discard 支持良好 |
| `Storage` | `local` |  |
| `Disk size (GiB)` | 3 |  |
| `Format` | `qcow2` | QCOW 2 支持快照 |
| `Cache` | No cache |  |
| `IO thread` | Yes | 启用并行访问 |
| `Backup` | Yes | 把磁盘纳入备份任务 |
| `Async IO` | `io_uring` | 兼容性与可靠性最好 |
| `Discard` | Yes | 启用 TRIM/UNMAP |

现在可以把 VM 转换成模板了。有了这个模板，我们就能快速创建克隆。既可以右键点击 VM 选择 `Convert to template`，也可以用终端：

```bash
qm template 9000
```

> 把 VM 转成模板是单向操作。VM 是被转换，而不是复制成模板。

通过在转成模板之前不启动 VM，我们阻止了 Debian 的引导（bootstrap）流程执行。供参考，引导过程会设置：

-   **机器 id**，存放在 `/etc/machine-id`，D-Bus 和 systemd 会用它做多种用途，包括标识系统。
-   **磁盘 <abbr title="通用唯一标识符">UUID</abbr>**，用在 `/etc/fstab` 里，使得即使设备名变化也能可靠挂载。
-   **SSH 主机密钥**，存放在 `/etc/ssh/ssh_host_*`，用于对系统的安全远程访问。

## Ansible

上一节里，我们既没有配置 VM 的 Cloud-Init 选项，也没有安装基础 shell 工具。这是刻意为之：我们希望模板尽可能干净，以免将来需要撤销或修正什么；同时也因为我们会用 Ansible 来置备和配置它。

要从模板置备 VM（包括设置 Cloud-Init 配置），我们会使用 [Ansible Proxmox KVM](https://docs.ansible.com/ansible/devel/collections/community/proxmox/proxmox_kvm_module.html) 模块，需要手动安装：

```bash
ansible-galaxy collection install community.proxmox
```

### 置备

从模板置备虚拟机的流程如下：

1.  从模板克隆虚拟机。
2.  配置 Cloud-Init 选项。
3.  启动虚拟机。
4.  可选：定制虚拟机。

为保持简单，下面的示例里很多变量都写死了，但你可以轻松按需调整。作为背景，以下代码会存在于这样的 Ansible 结构中：

1.  inventory 文件位于 `inventory/myapp.yml`。
2.  所有组的变量位于 `inventory/group_vars/all/vars.yml`。
3.  Playbook 模板位于 `plays/templates/provision/`。
4.  Playbook 任务位于 `plays/tasks/provision/`。
5.  Playbook 位于 `plays/provision.yml`。

```yaml
# inventory/myapp.yml
myapp:
  hosts:
    myapp1.localdomain.com:
      ansible_host: 192.168.0.21
      proxmox_vmid: 121
      vm_template: "debian12-tmpl"
```

```yaml
# inventory/group_vars/all/vars.yml
proxmox_api_user: "{{ vault_proxmox_api_user | default('root@pam') }}"
proxmox_api_token_id: "{{ vault_proxmox_api_token_id }}"
proxmox_api_token_secret: "{{ vault_proxmox_api_token_secret }}"
proxmox_ci_password: "{{ vault_proxmox_ci_password }}"
```

```yaml
# plays/tasks/provision/clone.yml
- name: Check if the virtual machine already exists
  register: vm_status
  failed_when: false # Do not fail when the VM does not exist
  delegate_to: localhost
  community.general.proxmox_kvm:

    # API
    api_host: "proxmox1.localdomain.com"
    api_user: "{{ proxmox_api_user }}"
    api_token_id: "{{ proxmox_api_token_id }}"
    api_token_secret: "{{ proxmox_api_token_secret }}"
    
    # VM. Use `vmid` to checking status.
    vmid: "{{ proxmox_vmid }}"
    node: "proxmox1"
    state: current

- name: Clone the virtual machine from the template
  when: vm_status.status is not defined or vm_status.status == "absent"
  delegate_to: localhost
  community.general.proxmox_kvm:
    state: present

    # API
    api_host: "proxmox1.localdomain.com"
    api_user: "{{ proxmox_api_user }}"
    api_token_id: "{{ proxmox_api_token_id }}"
    api_token_secret: "{{ proxmox_api_token_secret }}"

    # VM. Use `newid` when cloning.
    newid: "{{ proxmox_vmid }}"
    node: "proxmox1"
    name: "{{ inventory_hostname_short }}"

    # Cloning
    storage: "local"
    format: "qcow2"
    clone: "{{ vm_template }}"
    full: true
    description: "Cloned from {{ vm_template }}"

- name: Update the virtual machine Cloud-Init configuration
  delegate_to: localhost
  community.general.proxmox_kvm:
    update: true

    # API
    api_host: "{{ proxmox_api_host }}"
    api_user: "{{ proxmox_api_user }}"
    api_token_id: "{{ proxmox_api_token_id }}"
    api_token_secret: "{{ proxmox_api_token_secret }}"

    # VM. Use `vmid` when updating.
    vmid: "{{ proxmox_vmid }}"
    node: "{{ proxmox_node }}"
    cores: "4"
    memory: "8192"
    balloon: "4096"

    # Cloud-Init credentials
    ciuser: "ansible"
    cipassword: "{{ proxmox_ci_password }}"
    sshkeys: "{{ lookup('ansible.builtin.file', '~/.ssh/ansible.pub') }}"

    # Cloud-Init network
    ipconfig:
      ipconfig0: "ip={{ ansible_host }}/16"
    nameservers:
      - "192.168.0.4"
      - "192.168.0.5"
    searchdomains: "localdomain.com"
```

```yaml
# plays/tasks/provision/start.yml
- name: Start virtual machine
  delegate_to: localhost
  community.general.proxmox_kvm:
    state: started
    timeout: 10

    # API
    api_host: "proxmox1.localdomain.com"
    api_user: "{{ proxmox_api_user }}"
    api_token_id: "{{ proxmox_api_token_id }}"
    api_token_secret: "{{ proxmox_api_token_secret }}"

    node: "proxmox1"
    vmid: "{{ proxmox_vmid }}"

- name: Wait for the virtual machine to be accessible
  ansible.builtin.wait_for:
    host: "{{ ansible_host }}"
    port: 22
    timeout: 300
```

### Debian 11

从 Debian 11 模板置备虚拟机时，你会发现引导过程耗时很长。这是因为 Debian 11 云镜像自带一份 `ifupdown` 配置，会在网卡（通常是 `ens18`）上发起 <abbr title="动态主机配置协议">DHCP</abbr> 请求——无论你在转换成模板之前于 Cloud-Init 菜单里设置了什么网络配置。

如果没有可用的 DHCP 服务器，该网卡会挂起一分钟直到超时，控制台上能看到「A start job is running for Raise network interfaces…」的提示。

唯一有效的修复方式，是修改镜像内的 `/etc/network/interfaces.d/ens18`，设置为：

```text
auto ens18
iface ens18 inet manual
```

遗憾的是，我们无法直接应用这个修复，因为模板还没有被引导过。任何试图通过 `proxmox_kvm` 模块的 `cicustom` 属性，指示 Cloud-Init 在配置网络之前执行自定义片段的尝试都不会成功，因为引导过程存在优先级顺序。

供参考：`proxmox_kvm` 模块包含 `cicustom` 属性，这是一种用存放在节点 `/var/lib/vz/snippets/` 下的文件覆盖 Cloud-Init 任一个*驱动*（`user`、`network` 或 `meta`）的机制。

在我们的场景里，唯一的解决办法是搭建一个 DHCP 服务器，并让它与 Ansible 的 inventory 对应上。不过这超出了本文与本系列的范围。

### Swap 盘

当在 inventory 里通过 `proxmox_swap` 属性声明时，我们可以为 VM 再置备一块磁盘用作 swap。同样，下面的示例里很多变量是写死的，但你可以轻松调整。

```yaml
# inventory/myapp.yml
myapp:
  hosts:
    myapp1.localdomain.com:
      ansible_host: 192.168.0.21
      proxmox_vmid: 121
      proxmox_swap: 1 # GB
```

```yaml
# plays/tasks/provision/swap.yml
- name: Create and attach swap disk to VM
  when: proxmox_swap | default(0)
  delegate_to: localhost
  community.proxmox.proxmox_kvm:
    update: true
    update_unsafe: true # Allow updating `scsi`

    # API
    api_host: "{{ proxmox_api_host }}"
    api_user: "{{ proxmox_api_user }}"
    api_token_id: "{{ proxmox_api_token_id }}"
    api_token_secret: "{{ proxmox_api_token_secret }}"

    # VM
    vmid: "{{ proxmox_vmid }}"
    node: "{{ proxmox_node }}"
    scsi:
      scsi1: "local:{{ proxmox_swap }},format=raw,discard=on,backup=0,serial=swap"
```

下表是我们给 VM 增加的磁盘的汇总：

| 选项 | Swap 盘 | 说明 |
| --- | --- | --- |
| `Bus/Device` | `SCSI 1` | VirtIO SCSI 驱动对 discard 支持良好 |
| `Storage` | `local` |  |
| `Disk size (GiB)` | 1 |  |
| `Format` | `raw` | 更看重速度而非快照支持 |
| `Cache` | No cache |  |
| `IO thread` | No | 启用并行访问 |
| `Backup` | No | 无需备份这块盘 |
| `Async IO` | `io_uring` | 兼容性与可靠性最好 |
| `Discard` | Yes | 启用 TRIM/UNMAP |

磁盘挂好之后，需要把它格式化为 swap 并启用。为尽量简单，我们利用磁盘的 `serial` 参数（设为 `swap`）在 `/dev/disk/by-id` 目录里定位它。由于这个路径总是指向正确的设备，我们可以在 playbook 里使用它，而不必关心实际设备名或 UUID。

```yaml
# plays/tasks/provision/swap.yml
- name: Wait for swap disk to appear
  register: wait_for_swap_disk
  ansible.builtin.wait_for:
    path: "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_swap"
    state: present
    timeout: 30

- name: Configure swap disk in VM
  when:
    - not wait_for_swap_disk.failed
    - wait_for_swap_disk.state == 'link'
  block:

    - name: Create swap filesystem on disk
      community.general.filesystem:
        fstype: swap
        dev: "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_swap"

    - name: Add swap entry to '/etc/fstab'
      ansible.posix.mount:
        src: "/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_swap"
        path: none
        fstype: swap
        opts: sw
        state: present

    - name: Activate swap partition
      ansible.builtin.command:
        cmd: "swapon --all --verbose"
      register: swapon_result
      failed_when: false
      changed_when:
        - swapon_result.rc != 0
        - "'already active' not in swapon_result.stdout"
```

## 扩容系统盘

我们装在 SCSI-0 磁盘上的 Debian 11 Bullseye 与 Debian 12 Bookworm 云镜像，分区布局如下：

```console
# fdisk -l /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_os

Device                                              Start     End Sectors  Size Type
/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_os-part1  262144 6289407 6027264  2.9G Linux root (x86-64)
/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_os-part14   2048    8191    6144    3M BIOS boot
/dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_os-part15   8192  262143  253952  124M EFI System
```

> 分区表使用 <abbr title="GUID 分区表">GPT</abbr> 和 512 字节扇区（物理与逻辑皆是）。

考虑到分区表条目并不按磁盘顺序排列，通过查看起止扇区可以判断出共有三个分区，按从磁盘开头到结尾的顺序为：

1.  BIOS 启动分区[2](#fn:2)（3 MiB）
2.  EFI 系统分区[3](#fn:3)（124 MiB）
3.  Linux 根分区（2.9 GiB）

因此，要扩容系统盘（一块 QCOW2 格式的虚拟磁盘），需要执行以下步骤：

1.  用 Proxmox 命令行（或图形界面）扩容虚拟磁盘。
2.  扩大分区。
3.  调整 VM 内文件系统的大小。

在宿主机终端执行下面的命令（数值按需调整）：

```bash
qm resize 121 scsi0 +1G
```

用 `dmesg` 查看内核日志，会看到类似下面的信息（具体数字取决于原有大小和本次增加的空间）：

```console
sd 2:0:0:0: Capacity data has changed
sd 2:0:0:0: [sda] 12582912 512-byte logical blocks: (6.44 GB/6.00 GiB)
sd 2:0:0:0 sda: detected capacity change from 5368709120 to 6442450944
```

此时通过 SSH 登录 VM，用 `lsblk` 能看到内核已识别新容量，但 `/dev/sda1` 分区仍是旧大小：

```console
# lsblk /dev/sda
NAME    MAJ:MIN RM  SIZE RO TYPE MOUNTPOINT
sda       8:0    0    6G  0 disk
├─sda1    8:1    0  4.9G  0 part /
├─sda14   8:14   0    3M  0 part
└─sda15   8:15   0  124M  0 part /boot/efi
```

这时在控制台里用 `growpart` 扩大分区：

```bash
growpart /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_os 1
```

现在用 `lsblk` 就能看到分区变化：

```console
# lsblk /dev/sda
NAME    MAJ:MIN RM  SIZE RO TYPE MOUNTPOINT
sda       8:0    0    6G  0 disk 
├─sda1    8:1    0  5.9G  0 part /
├─sda14   8:14   0    3M  0 part 
└─sda15   8:15   0  124M  0 part /boot/efi
```

> 在 Debian 中，`growpart` 命令属于 `cloud-guest-utils` 包，云镜像默认已装。

但文件系统显示的还是原来的值：

```console
# df -h /
Filesystem      Size  Used Avail Use% Mounted on
/dev/sda1       4.8G  1.8G  2.8G  40% /
```

所以剩下的就是用 EXT4 的扩容工具调整文件系统：

```bash
resize2fs /dev/disk/by-id/scsi-0QEMU_QEMU_HARDDISK_os-part1
```

然后确认结果：

```console
# df -h /
Filesystem      Size  Used Avail Use% Mounted on
/dev/sda1       5.8G  1.8G  3.7G  33% /
```

---

1.  [Proxmox 存储文档](https://pve.proxmox.com/wiki/Storage)解释了 `/var/lib/vz` 如何映射到 `local` 存储类型。[↩︎](#fnref:1)
    
2.  当使用传统 BIOS 与 <abbr title="GUID 分区表">GPT</abbr> 磁盘启动计算机时，会用到 <abbr title="基本输入输出系统">BIOS</abbr> 启动分区。该分区存放 <abbr title="GRand Unified Bootloader">GRUB</abbr> 引导程序的第二阶段，使系统能够定位并加载操作系统。[↩︎](#fnref:2)
    
3.  <abbr title="可扩展固件接口">EFI</abbr> 系统分区是一个特殊分区，存放 <abbr title="统一可扩展固件接口">UEFI</abbr> 固件启动操作系统所需的引导程序和其他文件。[↩︎](#fnref:3)
