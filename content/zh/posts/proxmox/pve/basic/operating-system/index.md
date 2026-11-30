+++
series = ["PVE7"]
series_order = 2
summary = "借助 Hetzner 提供的工具，在独立服务器上安装并配置 Debian 系统"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve"]
weight = 6
featureImage = "https://calabruix.es/posts/proxmox/pve/basic/operating-system/featured.webp"
title = "在 Hetzner 上安装与配置 Debian 操作系统"
date = 2023-08-01
lastmod = 2026-01-13
description = "借助 Hetzner 提供的工具，在独立服务器上安装并配置 Debian 系统"
+++

本文将带你走完在 [Hetzner](https://www.hetzner.com/) 的独立服务器上安装 Debian GNU/Linux 操作系统的必要步骤。

先登录 [Hetzner 控制面板](https://accounts.hetzner.com/login)，进入 [Robot 控制面板](https://robot.hetzner.com/)，再到[服务器列表](https://robot.hetzner.com/server)。然后按以下步骤操作：

-   找到目标服务器，点击服务器 id（例如 `EX52-NVMe #1569272`）展开详情与管理选项。
-   进入 `Rescue` 标签页，选择你的公钥 [1](#fn:1)，点 `Activate rescue` 按钮。
-   进入 `Reset` 标签页，选中 `Press power button of server` 单选项，点 `Send`。服务器会关机。重复该操作把它开机。
-   进入 `Firewall` 标签页，确认允许通过 TCP 访问 22 端口。

等一分钟，然后用 `root` 用户和你之前选择的密钥连上 22 端口的[救援系统](https://docs.hetzner.com/robot/dedicated-server/troubleshooting/hetzner-rescue-system/)。我们将用 [InstallImage](https://docs.hetzner.com/robot/dedicated-server/operating-systems/installimage) 以自定义配置安装操作系统，但在此之前，需要先停掉当前活动的软件 RAID 并删除现有分区，以免安装过程中或安装之后出问题。

```bash
mdadm --stop /dev/md/*
wipefs -fa /dev/sd*
wipefs -fa /dev/nvme*n1
```

> 可以用 `lsblk` 命令查看当前的分区与设备情况。

最后，按以下步骤通过 `installimage` 安装操作系统：

-   执行 `installimage` 命令。
-   选择 `Debian`。
-   选择最新的 Debian 11 Bullseye 镜像名。

默认情况下，`installimage` 会用所有可用磁盘创建软件 RAID（找到两块盘就建 RAID 1，四块及以上就建 RAID 5）。对只有两块 NVMe（系统盘 + 本地存储）的服务器来说这没问题。但如果服务器是两块盘专供系统、两块或更多盘专供存储（例如 ZFS 池），这个默认配置就需要调整。

因此在接下来出现的 [Midnight Commander](https://midnight-commander.org/) 界面里，把软件 RAID 的级别（`SWRAIDLEVEL`）从 5 改成 1，并把不参与系统盘 RAID 的硬盘注释掉。

下面这个例子适用于两块 NVMe 做系统盘、两块 HDD 做 ZFS 池的服务器：

```ini
DRIVE1 /dev/nvme0n1
DRIVE2 /dev/nvme1n1
# DRIVE3 /dev/sda
# DRIVE4 /dev/sdb

SWRAIDLEVEL 1
```

按 `F10` 并选择 `Yes` 保存修改。确认操作并在控制台里观察进度。过程结束后，输入 `reboot` 重启进入新装好的系统。

## 系统配置

Hetzner 的 Debian AMD64 基础安装包含 `sudo`、`locales`、`net-tools` 和 `vim-tiny`。还有一些额外软件包值得安装（按你的偏好调整）。

```bash
apt-get update
apt-get install --yes ccze dnsutils htop jq nmap parted tcpdump
```

如果你用 Vim 作为编辑器，移除 `nano` 和 `vim-tiny`，再安装完整版 [Vim](https://www.vim.org/)。

```bash
apt-get purge --yes nano vim-tiny
apt-get install --yes vim
```

然后把 `vim` 设为系统级默认编辑器，以及 `root` 用户选定的编辑器：

```bash
update-alternatives --set editor /usr/bin/vim.basic
echo 'SELECTED_EDITOR="/usr/bin/vim.basic"' > ~/.selected_editor
```

## DNS 记录

为方便起见，在你的 `publicdomain.com` DNS 区域里配置 A 记录，以及可选的 AAAA 记录，好让主机能通过 FQDN 访问：

```conf
proxmox1 IN A    v4.public.ip.addr
proxmox1 IN AAAA v6:public:ip:addr::2
[..]
```

## 主机名 {#hostname}

配置系统主机名及相关设置。Hetzner 在官网上维护着[机房列表](https://www.hetzner.com/unternehmen/rechenzentrum/)。用 `hostnamectl status` 命令检查最终结果。

```bash
hostnamectl set-hostname --static proxmox1
hostnamectl set-deployment "production"
hostnamectl set-chassis "server"
hostnamectl set-location "Data Center Park Falkenstein, Germany"
```

按需调整 `/etc/hosts` 中的静态 DNS 条目。为简单起见，我们让节点编号与 IP 地址最后一位保持一致。

```conf
# IPv4
127.0.0.1 localhost.localdomain      localhost
10.0.0.1  proxmox1.localdomain.com   proxmox1
10.0.0.2  proxmox2.localdomain.com   proxmox2
10.0.0.3  proxmox3.localdomain.com   proxmox3
```

当集群节点超过最初三台之后，所有节点上的 `/etc/hosts` 映射表都要更新，而不只是新加入的那些服务器。

> IPv6 的支持会在另一个系列中讨论。

## Locale

配置并生成系统级 locale：

```bash
localectl set-locale LANG=en_US.UTF-8 LANGUAGE=en_US.UTF-8
locale-gen
```

然后重启。查看 `/etc/default/locale` 的内容即可确认默认 locale。

## Debian 软件包镜像

通过删除 `/etc/apt/sources.list.d/hetzner-security-updates.list` 文件、编辑 `/etc/apt/sources.list` 文件，让 APT 同时使用德国镜像站和 Hetzner 的镜像。

```conf
# Packages and security updates from the Hetzner Debian mirror
deb http://mirror.hetzner.de/debian/packages bullseye main contrib non-free
deb http://mirror.hetzner.de/debian/packages bullseye-updates main contrib non-free
deb http://mirror.hetzner.de/debian/packages bullseye-backports main contrib non-free

# Debian mirror
deb http://ftp.de.debian.org/debian bullseye main contrib non-free
deb http://ftp.de.debian.org/debian bullseye-updates main contrib non-free
deb http://ftp.de.debian.org/debian bullseye-backports main contrib non-free

# Security updates
deb http://mirror.hetzner.de/debian/security bullseye-security main contrib non-free
deb http://security.debian.org/debian-security bullseye-security main contrib non-free
```

更新软件包索引，然后把现有软件包升级到最新版本：

```bash
apt-get update
apt-get dist-upgrade
```

重启。

## 服务器时间与时区

Proxmox VE 集群栈高度依赖所有节点时间精确同步。Debian 默认使用 `systemd-timesyncd`。Hetzner 的版本里包含三个 NTP 服务器，配置在 `/etc/systemd/timesyncd.conf.d/hetzner.conf` 文件中。

可以用 `timedatectl status` 命令查看时间同步状态。

服务器应始终存储 <abbr title="协调世界时">UTC</abbr>。本地时间只是展示层的事情，只有人需要看。可以用 `timedatectl status` 查看服务器时区，用 `timedatectl set-timezone Etc/UTC` 把时区设为 `UTC`。

Proxmox [建议使用 Chrony](https://pve.proxmox.com/wiki/Time_Synchronization)，所以我们来安装并配置它。

```bash
apt-get install chrony
```

这会自动移除 `systemd-timesyncd`。编辑 `/etc/chrony/chrony.conf`，加入 Hetzner 的 NTP 服务器，同时把请求限制在主机本地网络内。

```properties
pool ntp1.hetzner.de ntp2.hetzner.com ntp3.hetzner.net iburst
allow 10.0.0.0/24
```

用 `systemctl restart chrony` 重启 Chrony，再用 `chronyc sources` 查看时间同步状态。

### 调整实时时钟

如果需要调整系统时钟（软件时钟）和实时时钟（硬件时钟），同样可以用 `timedatectl`。

```bash
timedatectl set-ntp false
timedatectl set-time "2024-09-15 09:00:45"
timedatectl set-ntp true
```

日期和时间必须采用系统时钟所在的时区（UTC）。硬件时钟的值会随之更新。另一种方式是使用 `hwclock` 和 `date` 命令。

```bash
hwclock -r
date +%Y%m%d --set "20240915"
date +%T --set "09:00:45"
```

## OpenSSH

编辑 `/etc/ssh/sshd_config`，做如下修改：

```properties
# Port 22
# Listen on port 2001 for external connections
ListenAddress v4.public.ip.addr:2001
# Listen to port 22 to let the Proxmox VE establish an SSH tunnel among hosts
ListenAddress 10.0.0.1:22
PermitRootLogin prohibit-password
PasswordAuthentication no
X11Forwarding no
# TCP Forwarding is required when migrating VMs
AllowTcpForwarding yes
AllowAgentForwarding no
AuthorizedKeysFile .ssh/authorized_keys
```

我们把服务器公网 IP 上的默认端口 22 改掉，计划是：`proxmox1` 用 2001，`proxmox2` 用 2002，`proxmox3` 用 2003，依此类推。端口随你喜好。

Proxmox 要求节点在内部 IP 地址上监听 22 端口，这就是第二条 `ListenAddress` 指令的由来。

最后，迁移 VM 需要 TCP 转发。其余设置只是关掉不需要的功能、收紧访问。

重启服务前，先用 `sshd -t` 检查语法错误，然后用 `systemctl restart sshd` 重启。之后确认 `sshd` 守护进程已在你要的端口上监听。

```bash
netstat --program -all --numeric | grep --word-regexp LISTEN
```

可选：把主机加入你本机的 `.ssh/config` 文件。

```properties
# Keep connections alive
Host *
    ServerAliveInterval 60
    ServerAliveCountMax 2
    ControlMaster auto
    ControlPath /tmp/%r@%h:%p
    TCPKeepAlive yes

Host proxmox1
    ControlMaster auto
    User devops
    Hostname proxmox1.publicdomain.com
    Port 2001
    IdentityFile ~/.ssh/devops

Host proxmox2
    ControlMaster auto
    User devops
    Hostname proxmox2.publicdomain.com
    Port 2002
    IdentityFile ~/.ssh/devops

Host proxmox3
    ControlMaster auto
    User devops
    Hostname proxmox3.publicdomain.com
    Port 2003
    IdentityFile ~/.ssh/devops
```

> `devops` 用户会在本文后面创建。

在退出当前默认端口的会话之前，先确认能通过 2001 端口 SSH 连接服务器。别忘了调整 Hetzner 的防火墙规则。

## OpenSSH 上的 Fail2Ban

Fail2Ban 通过封禁多次认证失败的主机来抵御暴力破解攻击，防止攻击者在短时间内尝试大量密码。

从 [Proxmox VE 7.4 版](https://pve.proxmox.com/wiki/Roadmap#Proxmox_VE_7.4)起，其内核使用 `iptables`，而 Fail2Ban 默认也用它 [2](#fn:2)。

安装 Fail2ban 并启用 systemd 服务：

```bash
apt-get install fail2ban
systemctl enable fail2ban
```

创建本地配置文件 `/etc/fail2ban/jail.local`，内容如下，端口及其他参数按你的需要调整：

```ini
[DEFAULT]

# A list of IP addresses, CIDR masks or DNS hosts that Fail2ban will not ban
ignoreip = 127.0.0.1/8 ::1

# The number of seconds that a host is banned
bantime  = 1d

# The number of failures before a host get banned
maxretry = 5

# A host is banned if it has generated "maxretry" during the last "findtime"
findtime  = 1h

[sshd]
# As per /etc/ssh/sshd_config port configuration
port = 2001

[pam-generic]
# Default values of pam-generic already use the default backend,
# but we need to enable the jail
enabled = yes
```

默认只启用了 SSH 这一项服务，可在 `/etc/fail2ban/jail.d/defaults-debian.conf` 里看到：

```ini
[sshd]
enabled = true
```

重启服务使改动生效，然后用 `fail2ban-client` 确认它已作用于 `sshd` 守护进程：

```bash
systemctl restart fail2ban
fail2ban-client status sshd
```

## 电子邮件

Proxmox 通过邮件发送告警和通知，因此 `proxmox-ve` 软件包依赖 `postfix`。[Postfix](https://www.postfix.org/) 是一款极受欢迎的 <abbr title="邮件传输代理">MTA</abbr>，负责决定路由并投递邮件。

在所有宿主机和 guest 上组织系统邮件投递，最敏感也最实用的方式是使用中继主机（relay host）：应用使用本机的 Postfix，由它通过 relayhost 投递邮件。实践中这意味着没有任何邮件在本地投递，而是全部中继出去——名字也由此而来。relay host 也叫 smart host 或 relay server，这种结构被称为 satellite system。

集群节点上的 Postfix 会使用你邮箱服务商的中继主机，例如 [Zoho Mail](https://www.zoho.com/mail/)、[Proton Mail](https://proton.me/mail) 等等。与之对应，建议 guest 上的 Postfix 使用一个内部中继主机，例如 Proxmox Mail Gateway，再由它通过你的邮箱服务商转发出去。

通过 APT 安装 Postfix：

```bash
apt-get install mailutils postfix
```

把它配置为 *satellite system*。你需要查阅邮箱服务商的文档来完成这一步。如果暂时不想折腾，可以把 Postfix 配成 *local only*，*system mail name* 保持原样（例如 `proxmox1.publicdomain.com`）。之后可以用 `dpkg-reconfigure postfix` 命令修改配置。

| 参数 | 值 |
| --- | --- |
| 邮件服务器配置类型 | Satellite system |
| 系统邮件名 | `proxmox1.publicdomain.com` |
| SMTP 中继主机 | `relayhost.mailprovider.com` |
| root 与 postmaster 邮件接收者 | `root` |
| 其他接受邮件的目标 | `proxmox1.publicdomain.com`、`localhost` |
| 是否强制邮件队列同步更新 | 否 |
| 本地网络 | `127.0.0.0/8` `[::ffff:127.0.0.0]/104` `[::1]/128` |
| 邮箱大小限制（字节） | 0 |
| 本地地址扩展字符 | + |
| 使用的互联网协议 | all |

编辑 `/etc/aliases` 文件，把别名正确映射到本地用户账户和外部邮箱地址。

```text
postmaster: root
admin: root
debian: root
root: [email protected]
```

每次修改该文件后都要运行 `newaliases` 命令。此外，你还需要在邮箱服务商的控制面板里创建 `postmaster` 账户或别名。

要测试节点发出的邮件能否送达，可以用 `mailutils` 包里的 `mail` 命令：

```bash
mail --subject="Test from $(hostname)" --append="From: <root@$(hostname -f)>" root@$(hostname -f) <<< "This is a test message from $(hostname -f) using the mail command."
```

默认情况下，所有节点都通过 `root@$hostname` 地址发送通知。

在安装和配置集群每个节点时，重复上述过程。

## 非 root 用户

你可能会想创建一个普通用户并加入 `sudo` 组，用于日常维护。如果是这样，先在你的个人电脑上生成 SSH 密钥。

```bash
ssh-keygen -t ed25519 -a 100 -q -f ~/.ssh/devops -N '' -C "Proxmox VE DevOps"
```

然后在服务器上创建该用户并设置密码。

```bash
useradd --comment "DevOps User" --home /home/devops --create-home --shell /bin/bash --no-user-group --gid adm --groups sudo devops
passwd devops
```

最后把公钥加到该用户下，并测试连通性与权限。

```bash
su - devops
mkdir --mode=0700 ~/.ssh
echo "ssh-rsa <your '~/.ssh/devops.pub' key> devops@hostname" > ~/.ssh/authorized_keys
```

确认你能用惯用的密钥通过 SSH 登录，并且能正常使用 `sudo`。

---

1.  公钥可以在 Robot 控制面板的 `Key management` 标签页里添加。[↩︎](#fnref:1)
    
2.  对 `nftables` 的支持在 Proxmox VE 8.2 中以可选的技术预览形式引入。[↩︎](#fnref:2)
