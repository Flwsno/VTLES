+++
series = ["Grafana"]
series_order = 3
summary = "使用 Prometheus 查询语言（PromQL）查询 Prometheus 数据库。"
categories = ["基础设施"]
tags = ["Monitoring", "Grafana", "Prometheus"]
weight = 8
featureImage = "https://calabruix.es/posts/grafana/promql/featured.webp"
title = "用 PromQL 从 Prometheus 中检索指标"
date = 2024-09-24
lastmod = 2025-04-09
description = "使用 Prometheus 查询语言（PromQL）查询 Prometheus 数据库。"
+++

SQL 往往更偏命令式（`SELECT ... FROM ...`），而 Prometheus 查询语言是一门嵌套的函数式语言。这意味着你把要找的数据描述成一组嵌套表达式，每个表达式都会无副作用地求值成一个中间值。每个中间值都作为包裹它的表达式的参数或操作数，而查询最外层的表达式就是你最终在表格、图形或类似场景里看到的结果。

## 数据模型

Prometheus 的数据模型很简单：它存储数值型时序。每条时序有一个身份（指标名，以及一组在该指标名内建立维度的 `key="value"` 标签对）和随之而来的一组样本。每个样本包含一个 64 位整数（UNIX 时间戳，毫秒）和一个 64 位浮点样本值（即使它的内容只是整数）。

为说明这一点，我们以下面这个查询为例：

```promql
prometheus_http_requests_total{code="200", handler="/metrics"} →
  [@1743324977 → 15469, @1743324992 → 15470]
```

在这条时序的可视化表示中，可以识别出以下几个部分：

| 名称 | 组成 |
| --- | --- |
| 时序标识 | `prometheus_http_requests_total{code="200", handler="/metrics"}` |
| 指标名 | `prometheus_http_requests_total` |
| 标签 | `code="200"`、`handler="/metrics"` |
| 标签名 | `code`、`handler` |
| 标签值 | `200`、`/metrics` |
| 样本 | `[@1743324977 → 15469, @1743324992 → 15470]` |

在查询中，我们要么选择一组时序在给定查询步进上的最新样本，要么选择一段历史区间的样本以便做某种聚合。

## 查询的构成

以下面这个查询为例：

```promql
histogram_quantile(0.5,
    sum by(le, handler) (
        rate(
            prometheus_http_request_duration_seconds_bucket{
              job="prometheus"
            } [1h]
        )
    )
)
```

这个例子从里往外看：

-   `prometheus_http_request_duration_seconds_bucket{job="prometheus"}[1h]` 选择过去 1 小时内各 handler 请求时长的直方图桶时序[1](#fn:1)。
-   `rate(... [1h])` 计算过去 1 小时内每个桶观测值的每秒增长速率。由于直方图桶是以累计计数器实现的，需要用 `rate()` 来确定请求落入各时长桶的频率。
-   `sum by(le, handler) (...)` 按桶（`le`[2](#fn:2)）和 HTTP verb（`handler`）聚合每秒观测速率。这确保直方图仍按 handler 分组，同时在有多个实例时把速率加总。
-   `histogram_quantile(0.5, ...)` 用聚合后的直方图计算 0.5 分位数。该函数基于按速率分布后的直方图数据插值出近似分位值。

> 注意：φ 分位数是指在 N 个观测值中排名第 φ × N 位的那个观测值。0.5 分位数就是中位数，0.90 分位数就是第 90 百分位。

一个 <abbr title="Prometheus 查询语言">PromQL</abbr> 表达式不只是整条查询，也包括查询中任何可以单独拿出来执行的嵌套部分。

## 带类型的表达式

需要考虑两种类型：

-   [指标类型](/posts/grafana/prometheus/#metric-types)，由被抓取目标上报：counter、gauge、histogram、summary 或 untyped。
-   [表达式类型](https://prometheus.io/docs/prometheus/latest/querying/basics/#expression-language-data-types)：string、scalar、instant vector 或 range vector。

<abbr title="Prometheus 查询语言">PromQL</abbr> 只关心表达式类型。每个表达式都有类型，每个函数和运算符都要求其参数为特定表达式类型。

按参数类型分组、以字母序排列的函数示例：

| 函数 | 参数类型 | 求值结果 | 说明 |
| --- | --- | --- | --- |
| `avg_over_time()` | Range vector | Instant vector | 计算时间区间内的平均值 |
| `count_over_time()` | Range vector | Instant vector | 统计时间区间内的样本数 |
| `rate()` | Range vector | Instant vector | 计算每秒平均增长速率 |
| `histogram_quantile()` | Instant vector | Instant vector | 从直方图桶计算分位数 |
| `sort()` | Instant vector | Instant vector | 按值升序排列向量元素 |
| `sum()` | Instant vector | Instant vector | 把向量中所有值相加 |
| `clamp_max()` | Instant vector、Scalar | Instant vector | 限制向量值不超过最大值 |
| `vector()` | Scalar | Instant vector | 把标量转换为单元素向量 |

运算符示例（顺序无关）：

| 运算符 | 参数类型 | 求值结果 | 说明 |
| --- | --- | --- | --- |
| `+` | Instant vector、scalar | Instant vector | 给每个向量元素加上标量 |
| `and` | Instant vector、instant vector | Instant vector | 返回同时存在于两个向量中的元素 |
| `%` | Scalar、Scalar | Scalar | 对标量做取模 |
| `>` | Instant vector、Scalar | Instant vector | 返回大于标量的元素 |
| `==` | Instant vector、Instant vector | Instant vector | 返回值相等的元素 |

简而言之：

-   Scalar 就是单个数值。
-   Instant vector 是一组时序，每条在当前时刻只有一个样本。
-   Range vector 是一组时序，每条在指定时间窗口内有多个样本。

字符串值在 <abbr title="Prometheus 查询语言">PromQL</abbr> 中主要出现在两类场合：

-   作为时序的标签值，例如 `{code="200", handler="/metrics"}`；或作为标签匹配器，例如 `prometheus_http_requests_total{handler=~"^/api.*"}`。
-   作为某些函数的参数，例如 `label_replace(up, "host", "$1", "instance", "(.*):.*")`。

### 查询示例

返回标量值的查询示例：

| 类型 | 示例查询 | 示例值 |
| --- | --- | --- |
| Scalar | `prometheus_http_requests_total{handler="/metrics"}` | 11812 |
| Scalar | `prometheus_tsdb_data_replay_duration_seconds` | 2.198086471 |

返回 instant vector 的查询示例：

```promql
prometheus_http_requests_total > 0  →
  {code="200", handler="/ready"} → 7
  {code="200", handler="/api/v1/query"} → 39
  {code="200", handler="/graph"} → 3
  {code="200", handler="/metrics"} → 15452
  {code="400", handler="/api/v1/query"} → 11
```

这个 instant vector 由五个时序元素组成，每个元素包含一组标签（本例中是 `code` 和 `handler`）和一个标量值。接受 instant vector 作为输入的函数会把整个集合当作单个参数。

返回 range vector 的查询示例：

```promql
prometheus_http_requests_total{code="400"} [1m]  →
  {handler="/api/v1/query"} →
    [
      @1743324977 → 3,
      @1743324992 → 3,
      @1743325007 → 3,
      @1743325022 → 3
    ]
  {handler="/api/v1/query_range"} →
    [
      @1743324977 → 15469,
      @1743324992 → 15470,
      @1743325007 → 15471,
      @1743325022 → 15472
    ]
```

这个 range vector 由两个时序元素组成，每个元素包含一组标签（本例中是 `handler`）以及一串时间戳/值对，展示该指标在指定 1 分钟区间内的变化。

当 `rate()` 这类函数接受 range vector 作为输入时，它把整个结构当作单个参数，处理所有时序及其时间戳-值对，产出一个结果（通常是一个 instant vector）。

## 查询的类型

在 <abbr title="Prometheus 查询语言">PromQL</abbr> 中，时间参数是与表达式分开传给 [Prometheus 查询 API](https://prometheus.io/docs/prometheus/latest/querying/api/) 的，具体的时间参数取决于你发送的查询类型。时间参数可以是一段时间区间或一个时间戳，因此 Prometheus 区分两种 <abbr title="Prometheus 查询语言">PromQL</abbr> 查询：instant 查询与 range 查询。

### Instant 查询

[Instant 查询](https://prometheus.io/docs/prometheus/latest/querying/api/#instant-queries)用于类表格式的视图，你想展示查询在某一时间点的结果。它有以下参数：

-   <abbr title="Prometheus 查询语言">PromQL</abbr> 表达式。
-   一个求值时间戳。

表达式在该求值时间戳上求值，可以返回任何合法的 <abbr title="Prometheus 查询语言">PromQL</abbr> 表达式类型，即 string、scalar、instant vector 和 range vector。

示例查询：

```promql
prometheus_http_requests_total{handler="/api/v1/query"}
```

由于没有指定，这个查询的求值时间戳是 `now`。选择器 `prometheus_http_requests_total` 是一个 instant vector 选择器，它为所有指标名为 `prometheus_http_requests_total` 的时序选择最新的、未过期[3](#fn:3)的样本。注意选择器和指标同名。

该表达式返回一个包含两条时序的 instant vector，各有一个样本：

```console
{code="200", handler="/api/v1/query"} → 68 
{code="400", handler="/api/v1/query"} → 12  # yellow
```

返回样本的输出时间戳并非样本被采集的时间，而是被设为查询的求值时间戳。也就是说，假如上面这两个（当前可用的最新）样本是 36 秒前采集的，展示出来的时间也会是查询执行的时刻，即 `now`。

我们可以把求值时间戳写进查询里。这让你能查询某个特定时间点而非当前时间的指标。格式是 `<vector_selector> @ <timestamp>`，其中 `<timestamp>` 是 UNIX 时间戳（自纪元起的秒数）。

示例查询：

```promql
prometheus_http_requests_total{handler="/api/v1/query"} @ 1743493844
```

在 Prometheus Web UI 的 `Table` 标签页里可以看到这个输出。

![Prometheus HTTP 请求](https://calabruix.es/posts/grafana/promql/prometheus-instant-query-example_hu_9e55de01b984e91b.webp)

### Range 查询

[Range 查询](https://prometheus.io/docs/prometheus/latest/querying/api/#range-queries)主要用于图形，你想展示某个时间区间内的表达式结果。它有以下参数：

-   PromQL 表达式。
-   开始时间。
-   结束时间。
-   分辨率步进。

在起止时间之间按每个分辨率步进求值之后，各个单独求值的时间片会被缝合成一个 range vector。访问一段时间的历史数据，常常对计算速率、均值等区间聚合很有用。

Range 查询总是返回 range vector（标量或 instant vector 在一段时间区间上求值的结果）。

range vector 选择器的写法与 instant vector 选择器完全一样，只是在方括号里附加所需的时间区间。时间单位是必需的。可用单位有 `ms`（毫秒）、`s`（秒）、`m`（分钟）、`h`（小时）、`d`（天）、`w`（周）、`y`（年）。

示例查询：

```promql
prometheus_http_requests_total{handler="/api/v1/query"} [1h]
```

在 Prometheus Web UI 的 `Graph` 标签页可以看到这个输出（分辨率设为 `60s`）：

![Prometheus HTTP 请求](https://calabruix.es/posts/grafana/promql/prometheus-range-query-example_hu_570e49572df8a1a3.webp)

## 选择器与查询

从上面几节你可能已经发现，*instant* 与 *range* 这两个词被用于两种含义：

1.  一条完整的 <abbr title="Prometheus 查询语言">PromQL</abbr> 查询返回的类型。
2.  <abbr title="Prometheus 查询语言">PromQL</abbr> 查询中某个选择器的类型。

这容易让人混淆。

### 选择器

既然向量有两种类型（instant 与 range），选择器也就有两种：instant vector 选择器与 range vector 选择器。

-   **instant vector 选择器**让你在 instant 查询里选取求值时间戳上的最新样本值，或在 range 查询里选取每个求值步进上的最新样本值。
    
    它之所以叫向量选择器，是因为它返回一组（一个向量）时序，每条时序一个样本（因此是 instant vector）。
    
    instant vector 选择器的例子：`prometheus_http_requests_total`。
    
-   **range vector 选择器**让你在查询的每个求值步进[4](#fn:4)上选择一段时间内的整个样本区间。这让你能在这个时间窗口上做聚合：增长速率、均值、最值、分位数等等。
    
    range vector 选择器的写法与 instant vector 选择器完全一样，只是要在方括号里附加所需的时间窗口。例如 `prometheus_http_requests_total [1h]`。
    

### 查询

这个概念关乎整体查询的执行方式：整条查询是在单个时间戳上求值（instant），还是在多个连续的时间步上求值（range）。

## 回溯窗口（lookback delta）

instant vector 选择器服务于这类需求：「给我一组时序在指定时间上的最新样本值」。但这就需要定义「最新」。

由于样本可以带有任意时间戳（比如抓取间隔不同），Prometheus 中样本之间没有固定间隔。因此，很难知道某条时序是否存在「当前」的最新样本。如果某条时序的最新样本已经是几天或几周前的，它作为当前时间戳下 instant vector 选择器结果的一部分，很可能没有意义——那会导致许多过期时序在图形里「拉平」。

不过，样本也不必精确对齐求值时间戳。所以需要某种折中。

为了选出既不过期、又不必要求超快抓取间隔、甚至不必要求样本时间戳对齐网格的最新样本，Prometheus 的 instant vector 选择器最多只回溯求值时间戳之前的 5 分钟，更早的样本会从结果中丢弃。

## 陈旧标记（staleness）

尽管上面的 5 分钟规则在「排除旧数据」与「纳入足够新的样本」之间是个不错的折中，但它永远无法覆盖所有场景。因此 Prometheus 支持显式地把时序标记为陈旧。

当 Prometheus 检测到某条时序即将消失（例如目标不见了、目标不再返回它，或某条记录规则不再返回它），它会为这条时序写下一个显式的陈旧标记，内部用一个 `NaN` 样本值表示。

当 instant vector 选择器在求值时间戳之前最后看到的样本值是陈旧标记时，对应时序不会出现在结果中。这能更快地解决「重复计数」和「拉平」问题。

## 边做边学

在系列的这一阶段，我们只监控着自己的 Prometheus 服务器，所以[可用指标的列表](/posts/grafana/prometheus/#metrics-exported-by-the-prometheus-server)相对较少。不过 <abbr title="Prometheus 查询语言">PromQL</abbr> 提供了大量函数与运算符，深入掌握它们需要时间和练习。

你可以在[官方 PromQL 指南](https://prometheus.io/docs/prometheus/latest/querying/)里查看完整的[运算符](https://prometheus.io/docs/prometheus/latest/querying/operators/)与[函数](https://prometheus.io/docs/prometheus/latest/querying/functions/)列表。此外，[PromLabs](https://promlabs.com/) 提供了一份 [PromQL 速查表](https://promlabs.com/promql-cheat-sheet/)。

在做这些的同时，你或许想按复杂度顺序过一遍下面的示例查询，边做边学。

### 基础指标选择

展示 Prometheus 处理的所有 HTTP 请求的原始计数值，按 handler 与状态码细分。这引入了「查看指标」这一基本概念。

```promql
prometheus_http_requests_total
```

### 带过滤的指标选择

只显示打到 `/metrics` 端点的请求。演示用 `{}` 做标签过滤。

```promql
prometheus_http_requests_total{handler="/metrics"}
```

### 计数器速率计算

计算 1 小时窗口内的每秒请求速率。引入用于 counter 指标 `rate()` 函数。

```promql
rate(prometheus_http_requests_total[1h])
```

### 用 sum 聚合

按状态码聚合 HTTP 请求总量。引入用于维度分析的 `sum()` 与 `by` 运算符。

```promql
sum(prometheus_http_requests_total) by (code)
```

### 错误率百分比

计算 1 小时内导致客户端或服务端错误的 HTTP 请求占比（`%`）。综合运用过滤、`rate()` 与算术运算。

```promql
sum(
  rate(
    prometheus_http_requests_total{code=~"4..|5.."}[1h]
  )
) / 
sum(
  rate(
    prometheus_http_requests_total[1h]
  )
) * 100
```

这个例子的分子，从里往外看：

-   `{code=~"4..|5.."}` 用正则过滤出 4xx 或 5xx 状态码的 HTTP 请求，把错误响应从 `prometheus_http_requests_total` 计数器中分离出来。
-   `rate(...[1h])` 计算 1 小时窗口内错误的每秒速率（即错误率）。`rate()` 能处理计数器重置并外推空缺，非常适合 HTTP 请求这类瞬时指标。
-   `sum(...)` 把所有 handler（例如 `/metrics`、`/api`）的错误率加总。没有这一步，结果会是各 handler 的错误率而不是全局错误率。

分母重复了 `rate()` 计算但不做过滤，给出所有状态码的请求总速率。这确保分母代表用于对比错误的整体负载。

最后乘以 100，把比值表示成百分比。

几点重要考虑：

-   计数器需要 `rate()`。直接取计数器值（例如 `prometheus_http_requests_total`）而不做时间归一化是没有意义的。
-   聚合很关键。求和才能让结果反映全局健康度，而不是单个端点的。
-   正则过滤：`4..` 和 `5..` 能高效捕获所有 4xx 与 5xx 错误，无需逐一列出每个码（`400`、`401`、`500`、`503` 等）。

### 内存使用

显示 Prometheus 进程占用的常驻内存。引入系统级指标。

```promql
process_resident_memory_bytes{job="prometheus"}
```

### 垃圾回收影响

展示 1 小时内每秒花在垃圾回收上的时间。突出 Go 运行时指标及其影响。

```promql
rate(go_gc_duration_seconds_sum{job="prometheus"}[1h])
```

### 延迟分位数

使用直方图指标计算 HTTP 请求的 95 分位延迟。引入用于性能分析的 `histogram_quantile()`。

```promql
histogram_quantile(0.95,
  rate(
    prometheus_http_request_duration_seconds_bucket[1h]
  )
)
```

### 访问量前 5 的 handler

用 `topk()` 找出访问最频繁的 5 个端点。结合聚合与排名。

```promql
topk(5, 
  sum(
    rate(
      prometheus_http_requests_total[1h]
    )
  )
  by (handler)
)
```

### 抓取耗时分析

计算 1 小时内按 job 平均的抓取耗时。演示如何使用 `prometheus_target_interval_length_seconds` 这类自定义指标。

```promql
avg(
  rate(
    prometheus_target_interval_length_seconds_sum[1h]
  )
) 
by (scrape_job)
```

### 磁盘用量预测

用线性回归预测 7 天后的 TSDB 存储占用。引入用 `predict_linear()` 做时序预测。

```promql
predict_linear(
  prometheus_tsdb_storage_blocks_bytes[6h], 3600*24*7
)
```

### 内存压力告警

当内存使用超过可用上限的 80% 时触发。结合算术运算与阈值比较。

```promql
(process_resident_memory_bytes / process_virtual_memory_max_bytes) * 100 > 80
```

### 目标健康状态

显示所有抓取目标的健康状态（`1` 表示健康，`0` 表示不健康）。使用合成指标 `up` 来监控可靠性。

```promql
up{job=~".+"}
```

随着本系列引入更多目标，这条查询会返回更多结果。

### Goroutine 泄漏检测

当活跃 Goroutine 数超过 1000 时告警。突出 Go 运行时的并发指标。

```promql
go_goroutines{job="prometheus"} > 500
```

### 复合查询：GC 与 CPU 之比

比较花在垃圾回收（GC）上的 CPU 时间与总 CPU 使用量，即有多少 CPU 被浪费在 GC 上。综合多个指标，演示比值分析。

```promql
rate(
  go_gc_duration_seconds_sum{job="prometheus"}[1w]
) / 
rate(
  process_cpu_seconds_total{job="prometheus"}[1w]
) * 100
```

这个例子的分子，从里往外看：

-   `go_gc_duration_seconds_sum` 是一个计数器，跟踪累计花在垃圾回收上的时间。
-   `rate(...[1w])` 计算 1 周窗口内每秒平均花在 GC 上的时间（例如速率 0.05 表示每秒 0.05 秒的 GC，即占用 5% 的一个 CPU 核）。

然后是分母：

-   `process_cpu_seconds_total` 是一个计数器，跟踪 Prometheus 进程累计使用的 CPU 时间。
-   `rate(...[1w])` 把它转换成每秒的 CPU 使用率（例如 0.8 表示 80% CPU）。

最后，把 GC 表示为 CPU 的百分比（`%`）：

-   用每秒 GC 时间除以每秒 CPU 使用量，得到花在 GC 上的 CPU 时间比例。
-   乘以 100 转成百分比。

举例来说，如果 GC 时间是 0.000001，CPU 使用量是 0.066732，结果为 `(0.000001 / 0.066732) * 100 = 0.002%`，即有 0.002% 的 CPU 时间花在垃圾回收上。

几点重要考虑：

-   计数器需要归一化。两个指标都用 `rate()` 转成每秒速率，确保可比。
-   可执行的洞察。百分比偏高（例如 `> 0.01%`）可能意味着内存使用低效或分配过多。

---

1.  `_bucket` 后缀是 Prometheus 的命名约定，用于取得按桶划分的时序数据。[↩︎](#fnref:1)
    
2.  直方图中的每个桶由一个名为 `le` 的标签描述，它是 *less than or equal*（小于等于）的规范缩写。因此该标签的值编码了对应直方图桶的包含上界。[↩︎](#fnref:2)
    
3.  陈旧标记是在时序数据库中显式标记某条时序在某个时刻终止的方式。[↩︎](#fnref:3)
    
4.  求值步进的数量由查询的分辨率决定。[↩︎](#fnref:4)
