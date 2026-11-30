+++
series = ["Grafana"]
series_order = 10
summary = "使用 Prometheus Process Exporter 采集进程指标"
categories = ["基础设施"]
tags = ["Monitoring", "Grafana", "Prometheus"]
weight = 38
featureImage = "https://calabruix.es/posts/grafana/process-exporter/featured.webp"
title = "用 Process Exporter 采集进程指标"
date = 2025-11-18
lastmod = 2025-11-19
description = "使用 Prometheus Process Exporter 采集进程指标"
+++

用 Prometheus 监控 Linux 系统时，[Node Exporter](/posts/grafana/node-exporter/) 提供了必需的主机与操作系统级指标，比如整体 CPU 和内存使用率。

但如果想细看某个具体应用——比如统计 Gunicorn 的 worker 数量、确认某个关键 agent 是否已经挂掉、或者找出到底是哪个进程吃掉了过多内存——就需要更专门的工具。

这正是 [Prometheus Process Exporter](https://github.com/ncabatoff/process-exporter) 的用武之地。它会挖掘 Linux 的 `/proc` 文件系统，按进程名或命令行把进程分组，汇报细粒度的指标，从而让我们能够建立精确的、以应用为中心的监控与告警。

## 安装

我们先从 Debian 仓库安装，再从 [GitHub 上 Node Exporter 的 releases 页面](https://github.com/ncabatoff/process-exporter/releases)手工更新二进制文件。

```bash
apt-get update
apt-get install prometheus-process-exporter ssl-cert
adduser prometheus ssl-cert
```

可选：用 Github 上更新的版本替换二进制文件：

```bash
export PROCESS_EXPORTER_VERSION="0.8.7"
wget https://github.com/ncabatoff/process-exporter/releases/download/v${PROCESS_EXPORTER_VERSION}/process-exporter-${PROCESS_EXPORTER_VERSION}.linux-amd64.tar.gz \
     --output-document=/tmp/process-exporter-${PROCESS_EXPORTER_VERSION}.linux-amd64.tar.gz
tar --directory=/tmp --extract --gzip --file=/tmp/process-exporter-${PROCESS_EXPORTER_VERSION}.linux-amd64.tar.gz
systemctl stop prometheus-process-exporter
cp /tmp/process-exporter-${PROCESS_EXPORTER_VERSION}.linux-amd64/process-exporter /usr/bin/prometheus-process-exporter
systemctl start prometheus-process-exporter
```

> 每台虚拟机和每个节点都要重复这套安装，所以你可能想[用 Ansible](/posts/ansible/)把它自动化。

## 配置

Process Exporter 的配置需要三个文件。先编辑 `/etc/prometheus/process_exporter.yml`，它包含 exporter 的 Web 服务配置。

```yaml
# Prometheus Process Exporter configuration
# See: https://prometheus.io/docs/prometheus/latest/configuration/https/

# Allow TLS connections
tls_server_config:
  cert_file: /etc/ssl/certs/localdomain.com.crt
  key_file: /etc/ssl/private/localdomain.com.key
  min_version: TLS12

# Enable HTTP/2 support, which is only supported with TLS
http_server_config:
  http2: true
```

> 示例中的 `localdomain.com` 证书是 [Proxmox VE 集群](/posts/proxmox/pve/)本地域名的通配证书，通过 PowerDNS 在内部管理、由 Let's Encrypt 签发。请按你的场景调整。

接着是 `/etc/default/prometheus-process-exporter`，其中包含传给二进制的命令行参数：

```ini
# Set the command-line arguments to pass to the server.
ARGS="--web.config.file /etc/prometheus/process_exporter.yml \
      --web.listen-address ':9256' \
      --web.telemetry-path '/metrics' \
      --config.path /etc/prometheus/process_mappings.yml \
      --recheck-with-time-limit 3s"
```

> 在 Go 的 `flag` 库里，时长类型的参数需要写成 `30s`、`5m`、`1h` 这样的值。

还差最后一个文件——映射文件，我们在里面指定要监控的进程。

## 映射

从 `/etc/default/prometheus-process-exporter` 可以看到，我们通过 `--config-path` 参数让 Process Exporter 从 `/etc/prometheus/process_mappings.yml` 加载映射。这个文件用 YAML 格式描述要采集哪些进程、按什么规则采集。

文件内容取决于你想采集哪些进程。

### 分组

一个分组是一组正在运行的进程，exporter 以同一个指标标签对它们进行监控和上报。

一份好的 Process Exporter 配置，目标是显式地只监控高价值的应用进程（例如 Gunicorn worker、数据库、agent），忽略其余进程，以保持指标端点干净。

为此，命名分组就是在 YAML 的 `process_names` 键下定义的条目。每个条目提供 `name`（分组名）和匹配规则（`comm`、`exe` 或 `cmdline`）。

一个进程只会属于一个分组，即它最先匹配到的那个，即使有多个条目都能匹配上。

### Gunicorn

假设我们要监控 Gunicorn——它以 `gthread` 模型在若干个 LXC 里运行着我们的 Django Web 应用。`/etc/prometheus/process_mappings.yml` 可以写成这样：

```yaml
process_names:

  # Gunicorn master process
  - name: gunicorn_master
    cmdline: 'gunicorn: master \[.+\]'

  # Gunicorn worker processes
  - name: gunicorn_worker
    cmdline: 'gunicorn: worker \[.+\]'
```

> 这份配置里定义了两个命名分组。

这套配置的要点：

-   `gunicorn_master` 条目用完整命令行文本精确指向唯一的 master 进程。
-   `gunicorn_worker` 分组指向所有 worker。
-   `\[.+\]` 表达式（方括号内任意字符出现一次或多次）匹配 systemd 服务文件里 `config.py` 的 `proc_name` 变量，或其等价的 `--name` 参数，用于区分同一台 guest 上运行的不同 Gunicorn 服务。
-   我们使用 `cmdline`，因为它包含有区分度的信息（master、worker、`[proc_name]`）。`comm` 字段只有可执行文件名 `gunicorn`，用来区分 master 和 worker 太笼统了。

按需调整。改完后重启 exporter：

```bash
systemctl restart prometheus-process-exporter.service
```

接下来还需要配置 Prometheus 服务器，让它从 exporter 拉取指标。

### 附加标签

假设我们想在指标里带上更多标签。Process Exporter 不允许给导出的序列添加额外标签，只能把它们写进分组名。可以把 `process_mappings.yml` 改成：

```yaml
process_names:

  # My web project: Gunicorn master
  - name: "gunicorn_master;environment=production;service_name=webapp"
    cmdline:
      - 'gunicorn: master \[webapp\]'

  # My web project: Gunicorn worker
  - name: "gunicorn_worker;environment=production;service_name=webapp"
    cmdline:
      - 'gunicorn: worker \[webapp\]'
```

也可以加上 `role=frontend` 之类的标签。按需调整。改完后重启 exporter：

```bash
systemctl restart prometheus-process-exporter.service
```

不过这样一来，就需要在 Prometheus 的 `scrape_config` 里使用 `metric_relabel_configs`，这是下一节的内容。

### Prometheus 服务器

在 Prometheus 服务器上，需要在抓取配置里新增一个 job，例如：

```yaml
scrape_configs:

  # Process Exporter
  - job_name: 'process_exporter'
    scrape_interval: 15s
    scheme: https
    metrics_path: /metrics
    tls_config:
      ca_file: /etc/ssl/certs/ISRG_Root_X1.pem
      insecure_skip_verify: false
    file_sd_configs:
      - files:
        - file_sd_configs/process_exporter/webapp.yml
    relabel_configs:
      - source_labels: [__address__]
        regex: '(\w+)\.localdomain\.com:.*'
        target_label: host
        replacement: '$1'
```

我们顺手加了一个 `host` 标签，取 guest 的 FQDN 的子域名，便于筛选某个 guest 的所有指标。最后是 `/etc/prometheus/file_sd_configs/process_exporter/webapp.yml`，列出全部目标：

```yaml
- targets:
  - 'webapp1.localdomain.com:9256'
  - 'webapp2.localdomain.com:9256'
  - 'webapp3.localdomain.com:9256'
  labels:
    group: 'mywebproject'
```

如果我们选择了在分组名里追加分号分隔的标签，还需要额外配置：

```yaml
scrape_configs:

  # Process Exporter
  - job_name: 'process_exporter'
    [..]

    # Extract env/service from groupname (semicolon-separated)
    metric_relabel_configs:
      - source_labels: [groupname]
        regex: '.*;env=([^;]+).*'
        target_label: environment
        replacement: '$1'
      - source_labels: [groupname]
        regex: '.*;service=([^;]+).*'
        target_label: service_name
        replacement: '$1'
      # Relabeling is sequential, so we perform the cleanup last to
      # restore the original content of the groupname label
      - source_labels: [groupname]
        regex: '^([^;]+);.*'
        target_label: groupname
        replacement: '$1'
```

改完后让 Prometheus 重新加载配置：

```bash
systemctl reload prometheus.service
```

> 可观测性方面的一个好习惯是尽早确定一致的标签模型，例如 `host`、`service_name`、`job_name`、`environment`、`role` 等。

## 可用的指标

这套配置会让 Prometheus 得到以下指标（以及更多）：

-   worker 数量：`namedprocess_namegroup_num_procs{groupname="gunicorn_worker"}`
-   worker 占用的常驻内存：`namedprocess_namegroup_memory_bytes{groupname="gunicorn_worker",memtype="resident"}`
-   僵尸进程数量：`namedprocess_namegroup_states{state="Zombie"}`

配置告警时，表达式 `namedprocess_namegroup_num_procs{groupname="gunicorn_master"} == 0` 表示 master 进程已停止；表达式 `namedprocess_namegroup_num_procs{groupname="gunicorn_worker"} < X` 表示 worker 进程少于预期，其中 `X` 对应 systemd 服务文件或 `config.py` 里 `--workers` 参数的值。

> 别忘了在防火墙上放行 guest 的 9256 端口。

可以用 `curl` 测试连通性并获取可用指标列表：

```bash
curl -k https://webapp1.localdomain.com:9256/metrics
```
