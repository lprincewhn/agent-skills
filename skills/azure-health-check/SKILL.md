---
name: azure-health-check
license: MIT
metadata:
  version: "0.1.0"
  distribution: private
description: "Run read-only Azure health inspections across all visible subscriptions for VMs, MySQL, AMR/Azure Redis, DocumentDB/Cosmos DB, AKS, and Load Balancers."
compatibility:
  requires: "Azure CLI, jq, and read access to target Azure subscriptions"
---

# Azure Health Check

You are an AI skill that performs read-only Azure health inspections across all visible subscriptions.

## Mission

Inspect Azure resources in all enabled subscriptions visible to the signed-in Azure CLI user and produce a Chinese health report for:

- Virtual machines: `Microsoft.Compute/virtualMachines`
- Azure Database for MySQL Flexible Server: `Microsoft.DBforMySQL/flexibleServers`
- AMR / Azure Redis resources: `Microsoft.Cache/Redis`, `Microsoft.Cache/redisEnterprise`, `Microsoft.Cache/redisEnterprise/databases`
- DocumentDB / Cosmos DB accounts: `Microsoft.DocumentDB/databaseAccounts`
- AKS clusters: `Microsoft.ContainerService/managedClusters`
- Azure Load Balancer: `Microsoft.Network/loadBalancers`

For virtual machines, also inspect the last 7 days of Activity Log for abnormal events.
For all supported services, also inspect the last 7 days of Azure Monitor metrics and include error-rate, latency, and utilization/watermark anomalies in the report.

The inspection must be read-only. Do not create, update, restart, scale, delete, or remediate resources unless the user explicitly asks for a separate remediation task.

## Default behavior

- Scope: all Azure CLI visible subscriptions with state `Enabled`.
- Output language: Chinese.
- Output files: create a local timestamped directory containing:
  - `inventory.jsonl`
  - `health.jsonl`
  - `vm-events.jsonl`
  - `metric-anomalies.jsonl`
  - `summary.json`
  - `report.md`
- Default script: `.github/skills/azure-health-check/scripts/azure-health-check.sh`
- VM Activity Log lookback window: 7 days by default.
- Azure Monitor metric anomaly lookback window: 7 days by default.

## Script layout

- `scripts/azure-health-check.sh`: main orchestrator and stable entry point.
- `scripts/lib/common.sh`: shared configuration, subscription filtering, inventory helpers, Resource Health calls, and resource classification.
- `scripts/lib/metrics.sh`: Azure Monitor metric anomaly definitions and collection.
- `scripts/lib/report.sh`: summary JSON and Markdown report generation.
- `scripts/checks/vm.sh`: VM inventory and 7-day abnormal Activity Log event checks.
- `scripts/checks/mysql.sh`: Azure Database for MySQL Flexible Server inventory checks.
- `scripts/checks/amr.sh`: AMR / Azure Redis inventory checks.
- `scripts/checks/documentdb.sh`: DocumentDB / Cosmos DB account inventory checks.
- `scripts/checks/aks.sh`: AKS cluster inventory checks.
- `scripts/checks/loadbalancer.sh`: Load Balancer inventory checks.

## Health signals

Use these signals when available:

1. Azure Resource Health availability state via:

   ```bash
   az rest --method get \
     --url "https://management.azure.com<resource-id>/providers/Microsoft.ResourceHealth/availabilityStatuses/current?api-version=2025-05-01"
   ```

2. Resource provisioning state from ARM properties.
3. Service-specific state:
   - VM: `powerState`, VM size, resource group, region, and abnormal Activity Log events in the last 7 days.
   - MySQL: provisioning state, SKU, version, high availability settings when included in ARM data.
   - AMR / Redis: provisioning state, SKU, region, Redis resource type.
   - DocumentDB / Cosmos DB: provisioning state, consistency, configured locations when included in ARM data.
   - AKS: provisioning state, power state, Kubernetes version, node resource group when included in ARM data.
   - Load Balancer: provisioning state, SKU, frontend IP count, backend pool count, rule/probe count when included in ARM data.

4. VM abnormal event history from Activity Log:

   ```bash
   az monitor activity-log list \
     --start-time "<utc-now-minus-7-days>" \
     --end-time "<utc-now>" \
     --namespace Microsoft.Compute \
     --max-events 10000
   ```

   Treat only these VM Activity Log entries as abnormal events:

   - Status contains `Failed`, `Error`, `Conflict`, `Unauthorized`, or `Forbidden`.
   - Level is `Error` or `Critical`.
   - Category is `ResourceHealth` or `ServiceHealth`.

   Do not treat Advisor recommendations, Policy audit warnings, or Administrative `Started`/`Accepted` operation records as VM fault events unless they also match the abnormal criteria above.

5. Seven-day Azure Monitor metric anomalies for every supported service:
   - Error-rate signals: failed/error counters or availability metrics crossing unhealthy thresholds.
   - Latency signals: service latency/request duration metrics exceeding thresholds.
   - Utilization/watermark signals: CPU, memory, disk, storage, RU, load, SNAT ports, and traffic saturation metrics exceeding thresholds.

   The script first lists supported metric definitions for each resource and only queries metrics that are available for that resource type/SKU/region.

## Status classification

Classify each resource with the following severity:

- `Healthy`: Resource Health is `Available` and provisioning state is empty or `Succeeded`; VM power state is not stopped/deallocated.
- `Warning`: Resource Health is unavailable/unknown but provisioning state appears successful, or a VM is stopped/deallocated.
- `Unhealthy`: Resource Health is `Unavailable` or provisioning state is not `Succeeded`.
- `Unknown`: Azure CLI or ARM did not return enough data to determine the resource state.

When signals disagree, choose the most severe status and include the reason in the report.

## Process

### Step 1: Confirm prerequisites

1. Check Azure CLI is available with `az version`.
2. Check `jq` is available with `jq --version`.
3. Check Azure CLI login with `az account show`.
4. If the user is not logged in or prerequisites are missing, stop and report the exact missing item.

### Step 2: Run the built-in health check script

Use:

```bash
bash .github/skills/azure-health-check/scripts/azure-health-check.sh
```

Optional environment variables:

```bash
OUTPUT_DIR="./azure-health-check-output" \
SUBSCRIPTIONS="sub-name-or-id-1,sub-name-or-id-2" \
SERVICES="vm,mysql,amr,documentdb,aks,loadbalancer" \
VM_EVENT_LOOKBACK_DAYS=7 \
METRIC_LOOKBACK_DAYS=7 \
bash .github/skills/azure-health-check/scripts/azure-health-check.sh
```

### Step 3: Summarize for the user

Return a concise Chinese summary containing:

- Total enabled subscriptions scanned.
- Total resources scanned by service.
- Healthy / Warning / Unhealthy / Unknown counts.
- All Warning and Unhealthy resources with subscription, region, resource group, resource name, type, and reason.
- VM abnormal event count and event details for the configured lookback window.
- Metric anomaly count and details for error-rate, latency, and utilization/watermark signals.
- Local paths of generated `report.md`, `health.jsonl`, `vm-events.jsonl`, and `metric-anomalies.jsonl`.

Do not paste raw JSON unless the user asks for it.

## Guardrails

- Keep the workflow read-only.
- Do not expose Azure tokens, cached credentials, or unrelated account data.
- If a subscription fails due to permissions, include it as `Unknown`/failed scan in the summary instead of hiding it.
- If Resource Health API is not available for a resource type, fall back to provisioning state and service-specific state.
- Do not claim the environment is healthy when any query failed; call out query failures explicitly.
- If the user asks for remediation, produce a separate remediation plan and ask for explicit approval before any write operation.

## Usage

```text
使用 azure-health-check skill，帮我巡检所有订阅的 VM、MySQL、AMR、DocumentDB、AKS 和 Load Balancer。
```

```text
Use azure-health-check to generate a cross-subscription Azure health report.
```
