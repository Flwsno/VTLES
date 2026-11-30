+++
series = ["Grafana"]
series_order = 21
summary = "基于多数据源的指标与日志创建、管理并响应告警规则"
categories = ["基础设施"]
tags = ["Monitoring", "Grafana", "Alerting"]
weight = 40
featureImage = "https://calabruix.es/posts/grafana/alerting/featured.webp"
title = "用 Grafana Alerting 发现并通知问题"
date = 2025-10-28
description = "基于多数据源的指标与日志创建、管理并响应告警规则"
+++

[Grafana Alerting](https://grafana.com/docs/grafana/latest/alerting/) 是直接内嵌在 Grafana 可视化平台中的一体化告警管理系统。它与 Grafana 的仪表盘能力紧密耦合，允许基于已经在监控和可视化的同批指标创建告警规则。

系统会持续用新数据评估这些规则，随着条件变化让告警在既定状态（normal、pending、alerting）之间流转，而全部告警管理都发生在与数据探索相同的那个熟悉界面里。

## 核心概念

Grafana Alerting 让你可以跨多个数据源定义告警规则，并用灵活的路由管理通知。以下是我们会用到的核心概念：

-   **告警规则（Alert rules）**。一条或多条查询与表达式，用来选定要度量的数据。它还包含告警触发所需达到或超过的阈值，以及接收通知的联系点。只有处于 firing 或 resolved 状态的告警实例才会被发送通知，也就是说同一条告警不会被重复触发。
    
-   **告警实例（Alert instances）**。每条告警规则可以产生多个告警实例，每个时序或维度一个。这让一个表达式就能观察多个资源，例如每个核心的 CPU 使用率。
    
-   **联系点（Contact points）**。它们决定通知发往哪里以及通知内容，例如[给 Slack 发一条消息](https://grafana.com/docs/grafana/latest/alerting/configure-notifications/manage-contact-points/integrations/configure-slack/)或[在 Jira 上创建工单](https://grafana.com/docs/grafana/latest/alerting/configure-notifications/manage-contact-points/integrations/configure-jira/)。
    
-   **通知消息（Notification messages）**。包含告警详情，可以定制。
    
-   **通知策略（Notification policies）**。以树形结构定义，根节点是默认通知策略，它们通过标签匹配把告警路由到联系点。在管理大型告警系统时很有用，可以按不同范围处理通知，例如按团队（运维或安全）或按服务。
    
-   **通知分组（Notification grouping）**。为减少噪音，相关的触发告警默认会被归并成一条通知，这个行为可以定制。
    
-   **静默与静音时段（Silences and mute timings）**。它们让你在不中断告警规则评估的前提下暂停通知。静默用于一次性场合（例如维护窗口），静音时段用于在固定周期（例如周末）暂停通知。
    

## 它是怎么工作的

概括来说，Grafana Alerting 遵循这样的工作流：

1.  它周期性地执行告警规则：通过各数据源运行查询并检查条件。
2.  如果条件满足，某个告警实例就会触发。
3.  触发与恢复的告警实例会被送去通知，可以直接发给联系点，也可以经由通知策略。

每条告警规则可以产生多个告警实例，每个时序或维度一个。例如，使用下面这条 PromQL 表达式的规则，在首次评估之后会产生与 CPU 数量一样多的告警实例，让一条规则就能报告每个 CPU 的状态。

```promql
sum by(cpu) (rate(node_cpu_seconds_total{mode!="idle"}[1m]))
```

| 告警实例 | 值 | 状态 |
| --- | --- | --- |
| `{cpu="cpu-0"}` | 92 | Firing |
| `{cpu="cpu-1"}` | 30 | Normal |
| `{cpu="cpu-2"}` | 95 | Firing |
| `{cpu="cpu-3"}` | 26 | Normal |

多维度告警有助于暴露单个组件上的问题，而对聚合数据（例如总 CPU 使用率）告警时这些问题可能会被漏掉。

每个告警实例针对一个特定组件，由其唯一的标签集合标识，这让告警更精确。在上面的例子里，可能有两条触发中的告警实例，摘要分别是：

-   `cpu-0` 的 CPU 使用率过高。
-   `cpu-2` 的 CPU 使用率过高。

## 告警配置

我们先从配置四条基础告警开始：

-   CPU 使用率过高。
-   系统负载过高。
-   RAM 使用率过高。
-   磁盘空间使用率过高。

为此需要经过这些步骤：

1.  打通互联网访问。
2.  设置联系点。
3.  设置告警规则。
4.  接收触发与恢复的告警通知。

## 互联网访问

我们 Proxmox 集群里的 Linux 容器没有直接的互联网访问，只有少数例外，例如 NGINX 反向代理、跳板机、DNS 递归解析器等等。而 Grafana 需要访问互联网才能发送通知。由于我们不想给这个 LXC 分配公网 IP，就用 HTTP 代理。

假设该 LXC 已经有这样一个 `/etc/environment` 文件：

```ini
HTTP_PROXY=http://proxy.localdomain.com:8080
HTTPS_PROXY=http://proxy.localdomain.com:8080
NO_PROXY=localhost,127.0.0.1,127.0.1.1,192.168.0.0/16,.localdomain.com
```

> `localdomain.com` 是我们 Proxmox 集群的内部域名，其区域由 PowerDNS 管理。

让 Grafana Alerting 能上网最简单方便的做法，是创建一个 systemd override 文件 `/etc/systemd/system/grafana-server.service.d/override.conf`，内容如下：

```ini
[Service]
EnvironmentFile=/etc/environment
```

接下来只需让 systemd 重新加载 unit 文件与 drop-in，并重启 Grafana：

```bash
systemctl daemon-reload
systemctl restart grafana-server
```

可以用 `systemctl status grafana-server` 查看服务状态。更重要的是，可以用下面的命令确认 Grafana 确实看到了这些环境变量：

```bash
PID=$(cat /run/grafana/grafana-server.pid)
cat /proc/$PID/environ | tr '\0' '\n' | grep -E 'HTTP|NO_PROXY'
```

> systemd 的 `EnvironmentFile` 解析器要求严格的 `KEY=value` 形式：不要引号、不要 export、`=` 两边不要空格。

## Slack 联系点

我们先用 Slack 作为第一个联系点，用于警告级别的通知。因此在深入 Grafana 之前，需要为我们的账号配置 [Slack API token](https://docs.slack.dev/authentication/tokens/)。

### Slack 应用

创建 Slack 应用，按以下步骤操作：

1.  用你的凭据[登录 Slack](https://slack.com/signin)。
2.  访问 [Slack API: Applications](https://api.slack.com/apps/) 页面。
3.  点击 `Create new app` 按钮，选择 `From scratch`。

按向导创建 Grafana 用来发消息的应用，可以填这些信息：

-   应用名：Grafana Alerting
-   工作区：*从你已有的工作区里选一个*

然后点击 `Create app` 按钮。在新窗口里进入 `OAuth & Permissions`，按以下步骤操作：

-   在 `Scopes > Bot token scopes` 区域，用 `Add an OAuth scope` 按钮添加 `chat:write` 权限，好让应用能向它加入的所有频道（无论公开还是私有）发帖。
-   可选：在 `Restrict API Token usage` 区域添加 Grafana Alerting 会使用的 IP 地址列表（例如你的服务器和办公室）。全部添加完后点 `Save IP address ranges` 按钮。
-   在 `OAuth Tokens` 区域点击 `Install to <your workspace>` 按钮，在下一个界面确认。回到页面后，复制 `Bot User OAuth Token`（以 `xoxb` 开头）。配置 Grafana Alerting 联系点时要用到它。

可选：在离开 Slack 之前，进入 `Basic information > Display information` 填写简短描述与详细描述，例如：

-   简短描述：「出问题时发送通知」。
-   详细描述：「由我们 Proxmox VE 中的 Grafana 使用，当任何告警规则阈值被突破时发送消息，消息包含所触发告警规则的详情。拥有在它加入的所有公开或私有频道发帖的权限。」

更重要的是，为应用选一个背景色并上传图标。这样在使用 Slack 桌面端或移动端时，更容易把它和其他应用、用户区分开。例如：

-   图标：[告警铃铛图标](https://grafana.com/media/docs/alerting/alerting-bell-icon.png)
-   背景色：#342abf

离开页面之前别忘了点 `Save changes`。

### Slack 工作区

剩下的就是创建一个频道并把 Grafana Alerting 应用加入该频道。

用浏览器访问 [Slack 首页](https://slack.com/)，在创建了 Grafana Alerting 应用的那个工作区上点 `Launch Slack`。如果你装了桌面应用，它会启动桌面端；也可以点 `Use Slack in your browser` 链接使用网页版。

两种方式都可以完成接下来的步骤：

1.  右键点击 `Channels` 菜单，选择 `Create > Create channel`。
2.  默认选中 `Blank channel` 选项，点 `Next` 按钮。
3.  输入频道名，例如 `alerts`；如果需要，把可见性设为 `Private`（默认是 `Public`）。点 `Create` 按钮。
4.  可选：往频道里加人或点 `Skip for now`。你当前登录的账号已经是新频道的成员。
5.  可选：在频道里用 `Add description` 按钮加一条描述，例如「Grafana Alerting 在告警规则触发时发布通知的频道」。
6.  可选：用 `Notifications` 下拉菜单把通知设为 `All new posts`，以免错过消息。
7.  在消息输入框里输入 `/add` 命令，选择 `Add apps to this channel`。
8.  在应用列表里找到 `Grafana Alerting` 应用，点 `Add` 按钮 [1](#fn:1)。

> 你随时可以访问[可用应用列表](https://api.slack.com/apps/)。

### Grafana

在 Grafana 界面里进入 `Alerting > Contact points`，点击 `Create contact point` 按钮，按下表填写：

-   名称：Slack
-   集成：Slack
-   Token：你从 Slack 应用复制的 `Bot User OAuth Token`。

> 如果你有多个工作区，把工作区名加进联系点名称里。

可选：用 `Test` 按钮测试配置。比如当你的 Grafana 需要 HTTP 代理才能访问互联网时，这一步会很管用。

最后点 `Save contact point` 按钮。

## 告警规则

Grafana Alerting 中的告警规则决定告警是否触发、以及是否通过联系点发送通知。操作位置是 Grafana 界面的 `Alerting > Alert rules`。

Grafana 从 9 版开始正式引入[可用于生产的统一告警（Unified Alerting）](https://grafana.com/blog/2024/04/04/legacy-alerting-removal-what-you-need-to-know-about-upgrading-to-grafana-alerting/)，从那时起它成为官方默认的告警系统，并一直演进。

其中一点是它强制单一条件块，也就是说我们不能有两个阈值不同（例如 `> 80` 与 `> 95`）的条件分别被赋予不同标签（例如分别是 `warning` 与 `critical`）。

不过，即便 Grafana Alerting 没有强制我们为 `warning` 和 `critical` 阈值使用不同的告警规则，由于 LXC（PVE Exporter）和 VM（Node Exporter）用的查询语义与指标来源完全不同[2](#fn:2)，我们仍然会分别维护两套告警规则。

> 我们的 Prometheus 抓取间隔配置为 15 秒。

我们先从几条监控 guest 的 CPU、RAM 和磁盘使用率的告警规则开始，参考 [Node Exporter Full](https://grafana.com/grafana/dashboards/1860) 和 [Proxmox via Prometheus](https://grafana.com/grafana/dashboards/10347-proxmox-via-prometheus/) 两个仪表盘。

下表汇总了第一批告警规则要实现的目标：

| 告警 | 目标 | 来源 | 警告 | 严重 | 标签 |
| --- | --- | --- | --- | --- | --- |
| 磁盘使用率 | LXC | PVE | 80% | 90% | `host_type=lxc`、`alert_group=disk` |
| CPU 使用率 | LXC | PVE | 80% | 95% | `host_type=lxc`、`alert_group=cpu` |
| RAM 使用率 | LXC | PVE | 80% | 95% | `host_type=lxc`、`alert_group=ram` |
| 磁盘使用率 | VM | Node | 80% | 90% | `host_type=vm`、`alert_group=disk` |
| CPU 使用率 | VM | Node | 80% | 95% | `host_type=vm`、`alert_group=cpu` |
| RAM 使用率 | VM | Node | 80% | 95% | `host_type=vm`、`alert_group=ram` |

> 这只是起点。随着系统演进，我们很可能要调整时间窗口和阈值。

点击界面里的 `New alert rule` 按钮后，你会看到表单分成几个部分：

1.  输入告警规则名称。
2.  定义查询与告警条件。
3.  添加文件夹与标签。
4.  设置评估行为。
5.  配置通知。
6.  配置通知消息。

> 告警规则名称会出现在告警通知里，所以要简短好读。

设置告警规则时，我们需要对查询施加阈值。例如下面这条 PromQL 查询：

```promql
100 * avg(
  1 - rate(
    node_cpu_seconds_total{
      mode="idle",job="node_exporter",group="qemu"
    }[5m]
  )
) by (instance) > 80
```

这个表达式返回那些 5 分钟平均 CPU 使用率超过 80% 的实例。你可以在 Prometheus 界面上试试这个表达式。

> 创建告警规则时，用右键菜单里的 `Duplicate` 选项可以加快操作。

如上表所述，我们会为 `warning` 和 `critical` 级别使用不同的阈值。

### 通用取值

以下是我们要创建的告警规则之间的共同取值：

-   数据源：Prometheus
-   文件夹：新建或复用 `Infrastructure` 文件夹。
-   评估组：新建或复用 `default` 评估组，评估间隔 `30s`。
-   待定期（Pending period）：`2m`。
-   持续触发保持（Keep firing for）：`None`。
-   Runbook URL：指向你知识库里说明该告警规则触发后该怎么处理的页面 [3](#fn:3)。

### 特有取值

本节说明各条告警规则中不同的取值。

| 名称 | 当查询 | 联系点 | 标签 |
| --- | --- | --- | --- |
| LXC 磁盘使用率过高 | `is above`：`80` | Slack | `severity=warning` |
| LXC 磁盘使用率严重 | `is above`：`90` | Click2Call | `severity=critical` |
| VM 磁盘使用率过高 | `is above`：`80` | Slack | `severity=warning` |
| VM 磁盘使用率严重 | `is above`：`90` | Click2Call | `severity=critical` |
| LXC CPU 使用率过高 | `is above`：`80` | Slack | `severity=warning` |
| LXC CPU 使用率严重 | `is above`：`95` | Click2Call | `severity=critical` |
| VM CPU 使用率过高 | `is above`：`80` | Slack | `severity=warning` |
| VM CPU 使用率严重 | `is above`：`95` | Click2Call | `severity=critical` |
| LXC RAM 使用率过高 | `is above`：`80` | Slack | `severity=warning` |
| LXC RAM 使用率严重 | `is above`：`95` | Click2Call | `severity=critical` |
| VM RAM 使用率过高 | `is above`：`80` | Slack | `severity=warning` |
| VM RAM 使用率严重 | `is above`：`95` | Click2Call | `severity=critical` |

可选：设置摘要与描述，并针对每条规则调整摘要里的阈值：

-   告警组 `disk`：
    -   摘要：「磁盘使用率已超过 80%」。
    -   描述：「该 guest 的磁盘使用率已达到 {{ $values.A.Value | printf "%.1f" }}%。Grafana 连续评估该条件 2 分钟后才触发告警。」
-   告警组 `cpu`：
    -   摘要：「过去 5 分钟 CPU 使用率已超过 80%」。
    -   描述：「过去 5 分钟该 guest 的 CPU 使用率达到 {{ $values.A.Value | printf "%.1f" }}%。Grafana 连续评估该条件 2 分钟后才触发告警。」
-   告警组 `ram`：
    -   摘要：「RAM 使用率已超过 80%」。
    -   描述：「该 guest 的 RAM 使用率已达到 {{ $values.A.Value | printf "%.1f" }}%。Grafana 连续评估该条件 2 分钟后才触发告警。」

现在唯一还缺的就是查询。由于不同指标、不同 guest 类型的查询各不相同，下面分节说明。

> Grafana 会自动为每条查询分配一个字母名，从 A、B、C 开始，即使你从未显式命名。

### 磁盘使用率

我们要计算每台实例的磁盘使用率。VM 使用 Node Exporter 的指标，LXC 使用 PVE Exporter 的指标。

对 VM 来说，我们的 [PromQL](/posts/grafana/promql/) 查询可以是这样：

```promql
100 * (1 - (node_filesystem_avail_bytes{fstype!~"tmpfs|overlay|squashfs",job="node_exporter",group="qemu"} / node_filesystem_size_bytes{fstype!~"tmpfs|overlay|squashfs",job="node_exporter",group="qemu"}))
```

这个查询根据 VM 每个挂载点的总空间与已用空间计算空闲比例，并排除了几个我们不关心的文件系统类型。另外注意，这个查询会返回 `device`、`fstype` 和 `mountpoint` 属性。

对 LXC 来说，PVE Exporter 提供 `pve_disk_usage_bytes` 与 `pve_disk_size_bytes` 两个指标，可以据此算出磁盘空闲百分比：

```promql
(pve_disk_usage_bytes{id=~"lxc/.+"} / pve_disk_size_bytes{id=~"lxc/.+"}) * 100
```

### CPU 使用率

我们要计算每台实例的 CPU 使用率百分比。VM 使用 Node Exporter 的指标，LXC 使用 PVE Exporter 的指标。

对 VM 来说，用 5 分钟的速率窗口来平滑短期尖峰，我们的 [PromQL](/posts/grafana/promql/) 查询可以是这样：

```promql
100 * avg(
  1 - rate(
    node_cpu_seconds_total{
      mode="idle",job="node_exporter",group="qemu"
    }[5m]
  )
) by (instance)
```

它返回每台宿主机过去 5 分钟的平均 CPU 使用率百分比，因为我们按 `instance` 标签分组。按实例分组确保每台宿主机只有一条序列（也就是一个告警实例）。

> 为了方便，我们让 Node Exporter 在抓取 VM 时设置标签 `group="qemu"`。

对 LXC 来说，PVE Exporter 提供 `pve_cpu_usage_ratio` 指标，它是 Proxmox API 上报的瞬时比值（`0-1`）。这意味着它已经是 Proxmox 自己在过去几秒内平滑、平均过的值。但为了对 Proxmox 上报的使用率再做一层平滑，我们用一个移动平均把它包起来：

```promql
avg_over_time(pve_cpu_usage_ratio{id=~"lxc/.+"}[5m]) * 100
```

这会在告警之前忽略偶发尖峰，从而只在 CPU 持续高负载时才触发告警。

关于 PromQL 查询里的 5 分钟范围向量与 Grafana 的 `Evaluation behavior > Pending period` 设置，需要强调它们是两件不同的事，二者协同工作。

一方面，我们用的 PromQL 查询让 Prometheus 在每次评估时计算过去 5 分钟内空闲 CPU 秒数的平均速率。这不影响告警计时，而是决定指标如何计算——在评估时刻为每台宿主机产出一个平滑、平均后的 CPU 使用率。

另一方面，Grafana 的 `Pending period` 是告警引擎的特性，因此它不改变 PromQL 算出什么，而是控制阈值条件满足之后告警何时真正触发。

在我们的场景里，两者结合正对应我们想关注的「CPU 持续高负载」逻辑。

### RAM

我们要计算每台实例的 RAM 使用率。VM 使用 Node Exporter 的指标，LXC 使用 PVE Exporter 的指标。

对 VM 来说，我们的 [PromQL](/posts/grafana/promql/) 查询可以是这样：

```promql
(1 - (node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)) * 100
```

这个查询根据某一时刻的可用字节数与 VM 内总字节数算出已用 RAM 的百分比。

对 LXC 来说，PVE Exporter 提供 `pve_memory_usage_bytes` 与 `pve_memory_size_bytes` 指标，可以据此算出 RAM 空闲百分比：

```promql
(pve_memory_usage_bytes{id=~"lxc/.+"} / pve_memory_size_bytes{id=~"lxc/.+"}) * 100
```

### 小技巧

创建新告警规则时的一些技巧：

-   用 `Run queries` 按钮预览 PromQL 查询的结果。
-   用 `Preview alert rule condition` 预览告警规则是否（在条件满足时）触发。
-   让评估间隔接近 Prometheus 里定义的抓取间隔会方便很多。我们的抓取间隔是 15s，而评估间隔必须是 10s 的倍数，所以设为 30s。
-   让通知摘要保持简洁、易于扫读。
-   只有在你没有外部 runbook URL 可链接时才用描述字段。

## 系统负载

配好一套针对 guest 的基础告警规则之后，我们来看更复杂的查询。假设现在想按 VM 实例计算系统负载百分比。Node Exporter 仪表盘借助下面这条 [PromQL](/posts/grafana/promql/) 查询使用 `node_load1` 指标：

```promql
scalar(
  node_load1{instance="$node",job="$job"}
) * 100
/
count(
  count(
    node_cpu_seconds_total{instance="$node",job="$job"}
  ) by (cpu)
)
```

> PVE Exporter 既不上报节点的系统负载，也不上报 guest 的。

这个查询把*系统负载*表示为*总 CPU 容量的百分比*，用 `node_load1` 除以 CPU 核心数做归一化。深入查询之前，先给点背景：

| 核心数 | 负载 | 负载 % | 解读 |
| --- | --- | --- | --- |
| 1 | 1 | 100% | 满载 |
| 2 | 1 | 50% | 半载 |
| 2 | 2 | 100% | 满载 |
| 2 | 3 | 150% | 有进程在等 CPU 时间 |
| 4 | 1 | 25% | 轻载 |
| 4 | 2 | 50% | 半载 |
| 4 | 4 | 100% | 满载 |
| 4 | 8 | 200% | 队列在堆积 |
| 8 | 4 | 50% | 中等负载 |
| 8 | 8 | 100% | 满载 |
| 8 | 12 | 150% | 存在一定 CPU 争用 |

所以大致上：

-   低于 `100%` 表示运行得比较从容。
-   `100%` 表示可运行进程数大致等于核心数。
-   大于 `100%` 表示系统比 CPU 能承受的更忙（上下文切换、等待）。

上面的查询是为单台宿主机设计的，因为仪表盘变量 `$node` 会过滤到只留一个实例。如果我们的目标是 5 分钟平均窗口，可以改写成：

```promql
100 * avg(node_load5) by (instance)
/
count(
  count(node_cpu_seconds_total) by (instance, cpu)
) by (instance)
> 85
```

这个查询把 5 分钟平均系统负载算成百分比，并在超过 `85%` 时触发。你可以在 Prometheus 界面上试试。供参考，下面逐段拆解：

-   `node_load5` 返回 5 分钟内可运行进程[4](#fn:4)的平均数量，即正在使用或等待 CPU 的进程。它不按 CPU 数量归一化——例如 4 核 VM 的 `node_load5 = 4` 表示满载（`100%`），而 1 核 VM 的 `node_load5 = 4` 表示过载（`400%`）。
-   `node_cpu_seconds_total` 对每个 CPU 核心、每种模式各有一条时序。对不同的 `cpu` 标签计数就得到逻辑核心总数。

关于分母：

-   `instance` 是 Prometheus 抓取的每个唯一目标，通常是主机名与端口的组合。
-   `cpu` 是每个实例内的逻辑 CPU 核心编号，例如 `cpu="0"`、`cpu="1"` 等。每个实例有多条 `cpu` 值不同的时序。

这就是分母用 `count(count(node_cpu_seconds_total) by (instance, cpu)) by (instance)` 来统计每个实例有多少个 CPU 核心的原因。

此外注意，`node_load1`、`node_load5`、`node_load15` 这三个指标是内核计算出的、分别针对 1、5、15 分钟的指数衰减平均值[5](#fn:5)。与 Prometheus 用 `rate()` 从原始计数器推导出的 CPU 使用率不同，这些负载均值已经被内核在时间上平滑过了。

因此，告警时可用的时间相关控制有三个：

1.  内置的负载均值，可以更短或更长（1 到 15 分钟的均值）。
2.  触发告警规则的阈值（上例中的 `85%`）。
3.  告警规则的待定期。上例中我们用 2 分钟待定期。

下面的表可以帮助理解如何调整这条告警规则以找到最适合你系统的配置：

| 用途 | 指标 | 条件 | 持续 | 目的 |
| --- | --- | --- | --- | --- |
| 立即告警 | `node_load1` | `> 150%` | 2m | 抓住影响响应性的短时严重尖峰 |
| 典型负载警告 | `node_load5` | `> 85%` | 2m | 饱和前的预警 |
| 持续过载 | `node_load5` | `> 150%` | 5m | 发现长期过载或资源争用 |

对数据库服务器而言，检查点期间的尖峰可能是正常的，但持续高负载往往意味着查询低效或 CPU 不足。对共享虚拟机而言，短暂的争用没关系，但若负载持续偏高，说明虚拟化宿主可能超卖。

## 文件夹与标签

Grafana Alerting 里的文件夹主要用于组织和划分告警规则，它们控制权限、可见性和命名空间。如何组织文件夹取决于你的需求，常见策略有：

| 策略 | 示例文件夹名 | 适用 |
| --- | --- | --- |
| 按层次 | `system`、`apps`、`network`、`databases` | 区分节点级与应用级告警 |
| 按环境 | `production`、`staging`、`developmnet` | 不同风险等级 |
| 按团队 | `backend`、`frontend`、`dba` | 明确团队归属 |
| 按服务 | `pve`、`web`、`backoffice`、`api`、`dns` | 每个服务有若干节点/告警 |

Grafana Alerting 里的标签对过滤和路由极其有用。它们不影响逻辑，但让你可以：

-   在 Grafana 的「Alert rules」视图里过滤告警列表。
-   在联系点策略里按标签路由告警。
-   在通知里把相关告警分组。

常见打标签实践：

| 标签键 | 示例值 | 用途 |
| --- | --- | --- |
| `environment` | `production`、`staging` | 路由、严重级别与静默 |
| `service` | `webapp`、`pdns`、`nginx` | 哪个服务产生的告警 |
| `team` | `dba`、`backoffice`、`website` | 归属与路由 |
| `severity` | `warning`、`critical` | 升级策略 |
| `category` | `cpu`、`ram`、`disk`、`network` | 按资源类型过滤告警 |
| `job` | `node_exporter`、`promtail` | 信息来源 |
| `cluster` | `hetzner`、`ovh`、`pve-bcn` | 区分区段或数据中心 |

## 严重级别与路由

常见做法是定义若干严重级别，以便区别处理。这因组织需求而异，但一个不错的起点可以是：

| 严重级别 | 示例用途 |
| --- | --- |
| `info` | 影响很小，仅作知会 |
| `warning` | 需要关注但不紧急 |
| `critical` | 很可能影响服务或用户 |

然后通过规则标签设定严重级别，并在通知策略里使用它。像 [Grafana OnCall](https://grafana.com/oss/oncall/) 这样的工具会很管用。

## 状态监控

为了监控宿主机是否在线运行，VM 和节点我们使用 Node Exporter 的数据，所有 guest 和节点还使用 PVE Exporter 的数据。

对装了 Node Exporter 的宿主机，使用标准的 `up` 指标。目标不可达时告警规则就会触发。

```yaml
- alert: InstanceDown
  expr: up == 0
  for: 2m
  labels:
    severity: critical
  annotations:
    summary: "Instance {{ $labels.instance }} down"
    description: "{{ $labels.job }} instance {{ $labels.instance }} has been down for more than 2 minutes."
```

PVE Exporter 为 Proxmox 节点和 guest（VM 与 LXC）提供 `pve_up` 指标。要对任何 guest 掉线告警，我们会把 `pve_guest_info` 与它做 `join`。

```yaml
- alert: ProxmoxGuestDown
  expr: (pve_guest_info * on(id) group_left(name) pve_up) == 0
  for: 5m
  labels:
    severity: critical
  annotations:
    summary: "Proxmox guest {{ $labels.name }} down"
    description: "Guest {{ $labels.name }} (ID: {{ $labels.id }}) on node {{ $labels.instance }} has been down for more than 5 minutes."
```

这条规则把 `pve_guest_info`（对每个 guest 恒为 1）与 `pve_up`（在线为 1、离线为 0）按 guest ID 做 join 后相乘。guest 掉线时结果为 0，从而触发告警。把 `pve_guest_info` 与 `pve_up` 结合使用，能在告警里带上 `name`、`tags`、`type` 等更丰富的标签。

---

1.  如果你需要把应用从频道里移除，用 `/remove @grafana_alerting` 命令。[↩︎](#fnref:1)
    
2.  它们的单位、平滑方式、缩放、灵敏度乃至阈值都可能不同。[↩︎](#fnref:2)
    
3.  搭建知识库有很多开源选择，例如 [Docmost](https://docmost.com/)、[Appflowy](https://appflowy.com/) 或 [Outline](https://www.getoutline.com/)。[↩︎](#fnref:3)
    
4.  与 `uptime` 或 `top` 命令显示的值相同。[↩︎](#fnref:4)
    
5.  内核确实是用指数衰减公式而非简单算术平均来计算它们的。这个公式也叫指数移动平均（EMA），它让近期样本权重更大、较早样本权重更小，但从不会完全丢弃——旧样本的贡献随时间指数衰减。[↩︎](#fnref:5)
