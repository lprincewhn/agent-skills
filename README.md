# Agent Skills

面向 GitHub Copilot CLI 的可复用技能集合，当前聚焦 Azure 运维与支持场景。每个技能都以独立目录交付，包含一个 `SKILL.md`（行为说明、前置条件和使用流程）以及可选的脚本和数据文件。

## 技能目录

| 技能 | 用途 | 主要依赖 |
| --- | --- | --- |
| [`azure-health-check`](skills/azure-health-check/) | 以只读方式巡检所有可见订阅中的 VM、MySQL Flexible Server、AMR/Azure Redis、Cosmos DB、AKS 和 Load Balancer，并生成中文健康报告、事件和指标异常数据 | Azure CLI、`jq`、目标订阅的读权限 |
| [`azure-support-ticket`](skills/azure-support-ticket/) | 解析 Azure 服务及问题分类，生成并在用户明确批准后创建 Azure 支持工单 | Azure CLI、Azure Support 扩展、可用的支持计划 |

## 使用方式

在支持技能的 Copilot CLI 环境中，直接在请求中指定技能名称，例如：

```text
使用 azure-health-check skill，帮我巡检所有订阅的 VM、MySQL、AMR、DocumentDB、AKS 和 Load Balancer。
```

```text
使用 azure-support-ticket skill，帮我为 AKS 节点池扩容问题创建一个 Azure 工单。
```

使用前请阅读对应目录中的 `SKILL.md`，尤其是前置条件、默认参数和审批要求。

## 本地运行健康巡检

完成 Azure CLI 登录并确认已安装 `jq` 后，可直接运行入口脚本：

```bash
az login
bash skills/azure-health-check/scripts/azure-health-check.sh
```

脚本默认扫描当前账号可见的所有 `Enabled` 订阅，检查最近 7 天的 VM Activity Log 和 Azure Monitor 指标，并在时间戳目录中生成：

- `report.md`：中文汇总报告
- `summary.json`：汇总统计
- `inventory.jsonl`：资源清单
- `health.jsonl`：资源健康状态
- `vm-events.jsonl`：VM 异常事件
- `metric-anomalies.jsonl`：指标异常
- `scan-errors.jsonl`：扫描失败记录

可以通过环境变量缩小范围或调整时间窗口：

```bash
OUTPUT_DIR=./azure-health-check-output \
SUBSCRIPTIONS="subscription-name-or-id" \
SERVICES="vm,aks,loadbalancer" \
VM_EVENT_LOOKBACK_DAYS=7 \
METRIC_LOOKBACK_DAYS=7 \
bash skills/azure-health-check/scripts/azure-health-check.sh
```

## 安全边界

- `azure-health-check` 只执行读取操作，不会创建、更新、重启、扩缩容、删除或修复资源。
- `azure-support-ticket` 在创建工单前必须展示完整草稿并等待用户明确批准。
- 不应在输出、提交或共享内容中暴露 Azure 凭据、缓存令牌或无关账户信息。
- 扫描失败不会被伪装成健康状态，而会在报告中明确标记。

## 开发与维护

新增技能时，请创建 `skills/<skill-name>/SKILL.md`，并在其中提供 YAML front matter、技能使命、前置条件、流程、约束和使用示例。可执行脚本应保持可组合，并在缺少依赖或 Azure 登录状态无效时明确失败。

`azure-support-ticket` 的服务与问题分类目录由以下脚本刷新：

```bash
bash skills/azure-support-ticket/scripts/refresh-catalog.sh
```

该操作需要 Azure CLI 登录状态、Support 扩展以及可读取支持服务目录的权限。
