+++
featureImage = "https://calabruix.es/posts/proxmox/pve/nfs/featured.webp"
summary = "Set up an NFS server on Proxmox VE and optimise for performance"
categories = ["Virtualisation"]
tags = ["Proxmox", "Pve", "Nfs", "Zfs"]
title = "NFS"
description = "Set up an NFS server on Proxmox VE and optimise for performance"
+++

This series of articles will guide you through the process of setting up an [NFS server](https://linux-nfs.org/) on your [Proxmox VE](https://www.proxmox.com/en/proxmox-ve) cluster using <abbr title="Virtual Machine">VM</abbr>s both for the server and the clients, then configuring it for performance. It includes finetuning the VM parametres, the block sizes of every I/O layer used and the actual NFS server and clients.
