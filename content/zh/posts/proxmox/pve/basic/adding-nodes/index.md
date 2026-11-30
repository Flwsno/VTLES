+++
series = ["PVE7"]
series_order = 5
summary = "按一套明确定义的步骤添加节点，避免人为失误"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve"]
weight = 13
featureImage = "https://calabruix.es/posts/proxmox/pve/basic/adding-nodes/featured.webp"
title = "向 Proxmox 集群添加节点"
date = 2023-08-01
lastmod = 2024-09-21
description = "按一套明确定义的步骤添加节点，避免人为失误"
+++

当 Proxmox 集群跑起来之后，不管当前只有一个节点还是已经有多个节点，我们迟早都要经历添加新节点的过程。

往集群里加节点本身不复杂，但要想一切顺利，就得在细节上足够小心。

## 规划

一定要按一套明确定义的步骤来做，避免人为失误。任何已有节点都可以作为添加新节点的参照，但我们始终以第一个节点为准。

需要执行的步骤：

-   把服务器接入[虚拟交换机](/posts/proxmox/pve/basic/introduction/#creating-the-vswitches)。
-   安装并配置[操作系统](/posts/proxmox/pve/basic/operating-system/)。
-   安装 [Proxmox 软件包](/posts/proxmox/pve/basic/installation/)。
-   在所有节点（已有的和新增的）上编辑 `/etc/hosts`，保证[每个节点都有对应条目](/posts/proxmox/pve/basic/operating-system/#hostname)，包括正在添加的新节点。
-   在 `10.0.0.0/24` 网段上，用 `ping` 测试节点之间（含新服务器）的连通性。
-   如果通过 Cloudflare DNS 签发 Let's Encrypt 证书，把新服务器的公网 IP 加入 [Cloudflare 的 API Token](https://dash.cloudflare.com/profile/api-tokens)。
-   在现有集群中关闭 2FA。
-   把服务器加入集群。
-   修改 Hetzner 防火墙，撤销公网 IP 上 22 端口的临时放行。
-   可选：在新节点的 Proxmox 防火墙上放行 SSH 访问。
-   用集群中已有的某个节点，为新节点[签发 Let's Encrypt 证书](/posts/proxmox/pve/basic/cluster-creation/#issuing-the-certificate)。
-   重新为集群启用 2FA。

这些步骤大部分在前面几篇里已经讲过，因此本文只聚焦新增的部分。

## 双因素认证

添加新节点之前，需要先在现有集群里关闭 2FA。可以在 `Datacenter > Permissions > Two Factor` 中编辑 `root@pam` 账号，取消勾选 `Enabled`。之后要重新开启，仍是同一个界面。

也可以从终端操作：

```bash
mv /etc/pve/priv/tfa.cfg /etc/pve/priv/tfa.cfg.bak
```

之后重新启用时，把文件移回来即可：

```bash
mv /etc/pve/priv/tfa.cfg.bak /etc/pve/priv/tfa.cfg
```

> `pveum` 命令不允许关闭 2FA，只能删除。

## hosts 映射

关于在所有节点上编辑 `/etc/hosts`：这一点很关键，它保证各节点能正确解析彼此的主机名。如果你不打算用主机名管理集群，也不需要 IP 反解成主机名，那么这份映射只是顺手为之。

无论如何，这既可以在每个节点的 WebGUI 里通过 `System > Hosts` 完成，也可以在终端里直接编辑 `/etc/hosts`。

由于 `/etc/hosts` 不在 `/etc/pve` 下，它不会被自动同步到整个集群，所以需要手动确保所有节点拥有相同的条目（实际上就是完全相同的 `/etc/hosts` 文件）。

## 添加服务器

打开第一个节点的 Proxmox WebGUI，进入 `Datacenter: Cluster`，用 `Join information` 按钮获取新节点加入所需的信息。

-   IP 地址：`10.0.0.1`
-   指纹：`CD:5B:D4: [..]`
-   加入信息：`eyJpcEFk [..]`

> 用 `Copy information` 按钮可以省去手工复制的麻烦。

为其他每台服务器分别打开浏览器标签页（例如 `https://proxmox2.publicdomain.com:8006/`），进入 `Datacenter > Cluster`，点击 `Join cluster`，粘贴刚复制的信息，再填入：

-   密码：`<第一个节点的 root 用户密码>`
-   集群网络：从列表中选择节点私有地址 `10.0.0.1`

在第一个节点的标签页里，会看到该节点被加入现有集群；在被添加的服务器标签页里，连接会中断。刷新页面时会因为证书变化出现安全警告，直接关掉，回到第一个节点继续配置即可。

> 与新节点之间的 SSH 连接不会中断，因为数据中心层面已有规则放行 TCP 2001–2010 端口段。

任何时候都可以在终端里用下面的命令查看集群节点：

```bash
pvecm nodes
```

## 签发证书

为新节点签发 Let's Encrypt 证书，流程与创建集群时类似，区别只是这次从集群的第一个节点操作。前面说过，用任何一个已有节点都可以，但我们仍以第一个节点为准。

在第一个节点的 WebGUI 中，进入新节点的 `System > Certificates`，在 `ACME` 区域点 `Add` 按钮，添加证书申请信息：

-   Challenge 类型：`DNS` 或 `HTTP`
-   插件：`cloudflare`（如果选择 DNS challenge）
-   域名：`proxmox2.publicdomain.com`

仍然在该界面的 `ACME` 区域，点击 `Using account` 旁的 `Edit` 按钮选择账号，选中此前创建的账号（例如 `Calabruix`），点 `Apply`。最后点 `Order Certificates Now`。

流程会依次完成：

1.  校验域名所有权。
2.  发送 CSR（证书请求）。
3.  等待证书签发。
4.  安装证书并重启 PVE Proxy。

打开新标签页或新窗口，加载新节点的 WebGUI 并重新登录，此时不应再出现证书无效的错误。
