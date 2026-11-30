+++
series = ["Grafana"]
series_order = 1
summary = "使用 Grafana、Prometheus 和 Loki 采集、存储并可视化指标与日志。"
categories = ["基础设施"]
tags = ["Monitoring", "Grafana", "Prometheus", "Loki", "Alerting"]
weight = 2
featureImage = "https://calabruix.es/posts/grafana/introduction/featured.webp"
title = "用 Grafana 监控你的 Proxmox 集群"
date = 2024-09-24
lastmod = 2025-03-15
description = "使用 Grafana、Prometheus 和 Loki 采集、存储并可视化指标与日志。"
+++

你可以借助 [Grafana Labs](https://grafana.com/) 提供的工具来监控 [Proxmox](https://proxmox.com/) 集群里的宿主机与 guest。其中 Prometheus 负责存储指标数据，Loki 负责存储日志，Grafana 负责可视化。我们会在节点、容器和虚拟机上安装若干 Prometheus exporter 以及 Promtail agent，用于采集并上报数据。

## 它是怎么工作的？

简单来说：exporter 从 guest 或宿主机上采集数据，Prometheus 服务器从这些 exporter（或直接从会暴露指标的应用）拉取指标，并写入自己的时序数据库。Loki 走的是另一条链路——由 Promtail agent 把日志文件内容推送到 Loki 服务器。随后 Grafana 查询 Prometheus 和 Loki 并展示数据。最后由 [Prometheus AlertManager](https://prometheus.io/docs/alerting/latest/alertmanager/) 和 [Grafana Alerting](https://grafana.com/docs/grafana/latest/alerting/) 在事件触发时发出告警。

我们会在集群里用互相独立的容器分别部署 Prometheus、Loki 和 Grafana。

Prometheus 采用拉取（pull）模式获取指标，因此 Prometheus 服务器必须能对被监控的客户端建立 TCP 连接。guest 需要开放相应端口并在网络上可达。

Loki 采用推送（push）模式，因此 guest 和节点上的 Promtail agent 必须能连到 Loki 服务器。

## 示例应用

上面这些工具可以用来监控形形色色的应用和系统参数。为了不偏离重点，我们用一个包含若干容器的场景来举例，这些容器运行以下服务：

-   运行 Django 应用的 Gunicorn 服务器。
-   存放静态文件与媒体文件的 MinIO 服务。
-   作为反向代理的 NGINX 服务器。
-   PostgreSQL 数据库服务器。
-   用作缓存的 Redis 服务器。

作为参考，下图部分展示了我们想监控的示例场景：

![要监控的应用](https://calabruix.es/posts/grafana/introduction/example-application-components.svg)

图中的方案既不完整也谈不上最优，只是为本文提供一个足够简单的例子。你可能已经看出来了：这里既没有工作队列，也没有后台进程，没有调用外部 API，数据存储也没有做高可用，等等。

## 产生的日志与指标

上面提到的节点、guest 和服务会产生若干日志与指标（由应用自身或 exporter 产生）。本文只关注下面这些指标与日志：

| 服务/实体 | 日志文件 | 指标 | Exporter |
| --- | --- | --- | --- |
| Gunicorn | x | x | `statsd_exporter` |
| MinIO |  | x | `application` |
| NGINX | x | x | `nginx_exporter` |
| PostgreSQL |  | x | `postgres_exporter` |
| PowerDNS |  | x | `application` |
| Redis |  | x | `redis_exporter` |
| Syslog / journald | x |  |  |
| Tinyproxy |  | x | `tinyproxy_exporter` |

这并不是一份穷尽清单，只是本文关心的那部分日志与指标。除了表里列出的内容，我们还会监控 guest 与宿主机的机器指标。所有日志统一由 Promtail agent 负责投递。

## Proxmox

[Proxmox Virtual Environment](https://www.proxmox.com/en/products/proxmox-virtual-environment/overview) 是一个开源虚拟化平台，集成了用于完整虚拟化的 <abbr title="基于内核的虚拟机">KVM</abbr> 和用于轻量级容器虚拟化的 <abbr title="Linux 容器">LXC</abbr>。它提供 Web 界面、命令行界面以及功能完整的 API，用于管理存储、网络、虚拟机、容器、高可用以及虚拟化栈的方方面面。Proxmox VE 基于 Debian Linux，内置了针对虚拟化负载优化过的 Linux 内核。

Proxmox VE 的主要特性包括：支持多节点集群、虚拟机在宿主机之间的在线迁移、内置备份与恢复，以及与 <abbr title="Zettabyte 文件系统">ZFS</abbr>、Ceph、<abbr title="互联网小型计算机系统接口">iSCSI</abbr> 等多种存储后端的集成。它还提供基于角色的权限系统，并可对接 <abbr title="轻量目录访问协议">LDAP</abbr> 与 Active Directory 做认证。KVM 与 LXC 的结合让用户可以在同一套基础设施上同时运行虚拟机和容器，从而优化资源利用。

## Prometheus

[Prometheus](https://prometheus.io/) 是一个开源监控工具，通过 <abbr title="超文本传输协议">HTTP</abbr> 拉取实时指标并存入时序数据库。Prometheus 的指标就是时序数据，即属于同一分组或维度的带时间戳的数值。一条指标由名称和一组标签（键值对）唯一确定。

| 指标名称 | 标签 | 时间戳 | 值 |
| --- | --- | --- | --- |
| `node_filesystem_avail_bytes` | `{mountpoint="/", group="postgresql"}` | @1725305992 | 12753068032 |
| `node_cpu_seconds_total` | `{cpu="0", group="postgresql", mode="iowait"}` | @1725305992 | 141845.45 |

每个被监控的应用或系统都必须以上述格式暴露指标，方式可以是代码埋点，也可以是 Prometheus exporter。

我们可以用查询从源数据构造临时的时间序列。这些序列由指标名和标签定义。查询使用 PromQL 编写，用户可以实时筛选与聚合时序数据，也可以据此设定告警条件，把通知推送到外部系统。

此外，Prometheus 可以在自带 Web 界面里以表格或图形展示采集到的数据，也可以开放 API 与 Grafana 这类第三方可视化方案集成。

## Prometheus exporter

Exporter 是帮助把系统或服务的指标导出为 Prometheus 指标的 agent。当无法直接为某个应用或系统埋入 Prometheus 指标时，它们就派上用场了。同一台被监控主机上可以运行多个 exporter，导出本地指标。

Prometheus 社区维护了一份 [exporter 列表](https://prometheus.io/docs/instrumenting/exporters/)，其中少数是官方的，绝大多数来自社区贡献。

## Loki

[Loki](https://grafana.com/oss/loki/) 是一个受 Prometheus 启发的日志聚合系统，用来存储和查询应用与基础设施中各类日志文件。它不为日志内容建索引，而是为每个日志流建立一组标签（也就是说，只索引元数据）。

| 时间戳 | 标签 | 内容 |
| --- | --- | --- |
| 2024-09-24T10:01:02.123456789Z | `{service_name="nginx"}` | `GET /about` |

由于只索引元数据（前两列）而非全部日志，Loki 所需的存储更少。第三列（原始日志消息）不被索引。

Loki 的亮点在于把查询拆成小片段并行执行，从而加快在大数据量中的检索速度。与那些需要庞大全文索引的系统不同，Loki 的索引规模远小于摄入的日志量。

Loki 假定你的应用已经做好了埋点。它的理念是：大多数问题用指标就能回答，所以你几乎不需要去翻日志。计算成本从写入时转移到了查询时。指标先圈定大致范围，大幅缩小日志的搜索空间，于是日志用得越来越少——到最后，一个「花哨点的 grep」就够了。

## Promtail

[Promtail](https://grafana.com/docs/loki/latest/send-data/promtail/) 是负责收集日志并发送给 Loki 的 agent。它负责发现目标、按可配置规则为日志流附加标签，并把它们推送到 Loki 实例，供存储以及通过 Grafana 界面查询。本质上，Promtail 就是 Loki 日志栈里的采集器。

就像 Prometheus 用 exporter 采集指标一样，Promtail 是 Loki 在日志采集上的对应物。它运行在我们基础设施的每个节点上，tail 日志文件、通过一串流水线阶段处理内容，再把处理好的日志投递给 Loki，供存储与查询。Promtail 的标签体系尤其强大，它提供的维度数据模型，正是 Prometheus 指标在查询上如此灵活的原因。

## Grafana

[Grafana](https://grafana.com/grafana/) 是一个用于交互式数据可视化与分析的开源工具。它用来创建仪表盘，用面板呈现某段时间内的特定指标。它与 Loki、Prometheus 无缝集成，为日志探索与可视化提供友好的界面。仪表盘基于日志与指标数据给出富有洞察力的可视化与告警，是监控、排障和获取可执行结论的利器。

作为参考，下图部分展示了 Grafana 的生态：

![Grafana 安装](https://calabruix.es/posts/grafana/introduction/grafana-toolset.svg)

## Grafana Alerting

[Grafana Alerting](https://grafana.com/docs/grafana/latest/alerting/) 是直接内嵌在 Grafana 可视化平台中的告警管理系统。它与 Grafana 的仪表盘能力紧密耦合，允许基于已经在监控和可视化的同批指标创建告警规则。系统会持续用新数据评估这些规则，随条件变化让告警在既定状态之间流转，而全部告警管理都发生在与数据探索相同的界面里。

Grafana Alerting 的架构把多个数据源的告警统一起来，不管底层指标来自 Prometheus、InfluxDB 还是其他受支持的后端，团队都能写出一致的告警定义。这种统一方式为多数据源监控环境提供了单一入口，用于定义、评估和通知。每条告警都能通过多种渠道触发可定制的通知，并附带相关图表与注释等丰富上下文，加快排障速度。

## NGINX

NGINX 是一款开源 Web 服务器软件，广泛用于提供静态内容、反向代理、负载均衡和缓存。它以高性能、稳定和低资源占用著称，因而广受欢迎。

NGINX 的关键能力之一是充当反向代理。在这个角色下，NGINX 位于客户端与后端服务器之间，把客户端请求转发给合适的后端，再把响应返回给客户端。这种架构能显著提升 Web 应用的性能、安全性和可靠性。

当它与 Prometheus、Loki、Grafana 这类监控和日志工具配合使用时，NGINX 还能分发入站流量并增加一层安全防护，帮助复杂应用高效、安全地运行。
