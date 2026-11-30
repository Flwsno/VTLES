+++
featureImage = "https://calabruix.es/posts/proxmox/pve/nfs/featured.webp"
summary = "在 Proxmox VE 上搭建 NFS 服务器并进行性能优化"
categories = ["虚拟化"]
tags = ["Proxmox", "Pve", "Nfs", "Zfs"]
title = "NFS"
description = "在 Proxmox VE 上搭建 NFS 服务器并进行性能优化"
+++

本系列文章将带你用 <abbr title="虚拟机">VM</abbr> 在 [Proxmox VE](https://www.proxmox.com/en/proxmox-ve) 集群上搭建 [NFS 服务器](https://linux-nfs.org/)，服务端与客户端都跑在虚拟机里，随后针对性能进行配置。内容包括虚拟机参数调优、各 I/O 层的块大小，以及 NFS 服务端和客户端本身的调优。
