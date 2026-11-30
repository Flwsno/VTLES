+++
series = ["PVE7"]
series_order = 6
summary = "按一套明确定义的步骤移除节点，避免人为失误"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve"]
weight = 14
featureImage = "https://calabruix.es/posts/proxmox/pve/basic/removing-nodes/featured.webp"
title = "从 Proxmox 集群中移除节点"
date = 2023-08-01
lastmod = 2024-09-21
description = "按一套明确定义的步骤移除节点，避免人为失误"
+++

Proxmox 的官方文档给出了[移除集群节点的流程](https://pve.proxmox.com/wiki/Cluster_Manager#_remove_a_cluster_node)。本文在其基础上补充了一些步骤。

## 前置条件

该节点需要：

1.  是空的。也就是说，所有容器和虚拟机都要迁移到其他节点。
2.  没有复制任务。进入该节点的 `Replication` 菜单，确认列表为空。
3.  可选：处于离线状态 [1](#fn:1)。

## 移除节点

假设集群有五个节点，名称从 `proxmox1` 到 `proxmox5`，现在要移除 `proxmox5`。我们需要同时与待删除的节点（即 `proxmox5`）和任意另一个节点（例如 `proxmox1`）保持 SSH 会话。

在 `proxmox1` 节点上，用 `pvecm nodes` 命令列出节点，找到要移除的那一个。

```bash
# pvecm nodes

Membership information
----------------------
    Nodeid      Votes Name
         1          1 proxmox1 (local)
         2          1 proxmox2
         3          1 proxmox3
         4          1 proxmox4
         5          1 proxmox5
```

执行 `pvecm delnode proxmox5`，把该节点从集群中移除。

```bash
# pvecm delnode proxmox5

Killing node 5
```

如果执行命令时该节点已经下线，你会看到 `Could not kill node (error = CS_ERR_NOT_EXIST)` 的提示。这条信息可以安全忽略——它并不表示删除失败，只是 `corosync` 尝试结束一个离线节点时失败了。

用 `pvecm nodes` 再次检查节点列表。

```bash
# pvecm nodes

Membership information
----------------------
    Nodeid      Votes Name
         1          1 proxmox1 (local)
         2          1 proxmox2
         3          1 proxmox3
         4          1 proxmox4
```

在已移除的节点（例如 `proxmox5`）的 SSH 会话里，把它关机：

```bash
shutdown -h now
```

官方文档强调：节点一旦被移除并关机，就绝不应该再（在同一网络里）重新上线。要快速做到这一点，可以：

-   把服务器从虚拟交换机上移除。
-   用 Hetzner 的救援系统擦除磁盘。

如果你日后需要重装它并复用同一个主机名或 IP，请务必先按下一节做好清理。

## 清理

回到 `proxmox1` 的 SSH 会话，从集群中删除该节点的配置文件。由于 `/etc/pve` 是集群范围的分布式文件系统，删除该节点的配置目录与指纹后会自动同步到其余节点。

```bash
rm --recursive --force /etc/pve/nodes/proxmox5
```

此时，还有一些 SSH 相关文件里残留着刚被删除节点的指纹（例如 `proxmox5` 或 `10.0.0.5`）：

| 文件路径 | 被谁链接 |
| --- | --- |
| `/etc/pve/priv/known_hosts` | `/etc/ssh/ssh_known_hosts` |
| `/etc/pve/priv/authorized_keys` | `/root/authorized_keys` |
| `/root/.ssh/known_hosts` |  |

在 `proxmox1` 节点的 SSH 会话中执行以下命令进行清理：

```text
sed -i.bak '/proxmox5\|\b10.0.0.5\b/d' /etc/pve/priv/known_hosts
sed -i.bak '/proxmox5\|\b10.0.0.5\b/d' /etc/pve/priv/authorized_keys
ssh-keygen -f "/root/.ssh/known_hosts" -R "proxmox5"
ssh-keygen -f "/root/.ssh/known_hosts" -R "10.0.0.5"
```

同样地，`/etc/pve/priv/` 目录下文件的改动会同步到整个集群，而 `/root/.ssh/known_hosts` 的改动不会。

我们不能对 `/etc/pve/priv/` 里的文件使用 `ssh-keygen -R`，因为存在指向这些文件的硬链接，命令会报错：

```bash
# ssh-keygen -f "/etc/pve/priv/known_hosts" -R "10.0.0.5"

# Host 10.0.0.5 found: line 25
link /etc/pve/priv/known_hosts to /etc/pve/priv/known_hosts.old: Function not implemented
```

## 补充说明

在 Proxmox 8 中，`/etc/ssh/ssh_known_hosts` 这个链接已经不存在了；如果仍然存在，可以用 `pvecm updatecerts --unmerge-known-hosts` 安全删除。

如果用相同 IP 或主机名重新加入节点后遇到 SSH 报错，请在每个节点上各执行一次 `pvecm updatecerts`，以更新集群范围内的指纹。

如果被删除的节点上有 ZFS 池，还需要编辑 `/etc/pve/storage.cfg`，把该节点名从 `zfspool` 条目的 `nodes` 键中删掉。

---

1.  这是官方文档推荐的做法。[↩︎](#fnref:1)
