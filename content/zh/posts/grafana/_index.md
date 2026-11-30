+++
featureImage = "https://calabruix.es/posts/grafana/featured.webp"
summary = "在 Proxmox 基础设施中安装、配置和运维 Grafana 系列方案"
categories = ["监控"]
tags = ["Grafana", "Prometheus", "Loki", "Alerting", "Proxmox"]
title = "Grafana"
description = "在 Proxmox 基础设施中安装、配置和运维 Grafana 系列方案"
+++

这里收录与 [Grafana Labs](https://grafana.com/) 系列开源软件的安装、配置和运维相关的文章。Grafana Labs 打造了一套开源可观测性平台：以 Grafana 做可视化，Prometheus 采集指标，Loki 聚合日志，Promtail 作为 Loki 的日志采集器，Grafana Alerting 则统一管理指标与日志的告警。

-   Grafana 是用于可视化与分析时序数据的开源平台。
-   Prometheus 是开源的监控与告警工具包，负责采集指标。
-   Loki 是可横向扩展、多租户的日志聚合系统，通过标签为日志建索引。
-   Grafana Alerting 支持在指标、日志和链路数据之间统一创建与管理告警。
-   Promtail 是日志采集器，带标签与过滤能力，把日志送往 Loki。

文章通常按系列组织。
