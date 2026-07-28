#!/usr/bin/env bash

generate_summary_report() {
  local selected_count="$1"
  local vm_event_start_time="$2"
  local vm_event_end_time="$3"
  local metric_start_time="$4"
  local metric_end_time="$5"

  jq -s \
    --slurpfile errors "${SCAN_ERRORS_FILE}" \
    --slurpfile vmEvents "${VM_EVENTS_FILE}" \
    --slurpfile metricAnomalies "${METRIC_ANOMALIES_FILE}" \
    --arg selectedSubscriptions "${selected_count}" '
    {
      scannedSubscriptions: ($selectedSubscriptions | tonumber),
      totalResources: length,
      byStatus: (group_by(.status) | map({status: .[0].status, count: length})),
      byCategory: (group_by(.category) | map({category: .[0].category, count: length})),
      attentionRequired: (([.[] | select(.status == "Warning" or .status == "Unhealthy" or .status == "Unknown")] | length) + ($vmEvents | length) + ($metricAnomalies | length)),
      vmAbnormalEvents: ($vmEvents | length),
      vmAbnormalEventsByCategory: ($vmEvents | group_by(.category) | map({category: .[0].category, count: length})),
      vmAbnormalEventsByStatus: ($vmEvents | group_by(.status) | map({status: .[0].status, count: length})),
      metricAnomalies: ($metricAnomalies | length),
      metricAnomaliesByCategory: ($metricAnomalies | group_by(.category) | map({category: .[0].category, count: length})),
      metricAnomaliesByKind: ($metricAnomalies | group_by(.metricKind) | map({kind: .[0].metricKind, count: length})),
      scanErrors: $errors
    }
    ' "${HEALTH_FILE}" >"${SUMMARY_FILE}"

  {
    echo "# Azure 全订阅健康巡检报告"
    echo
    echo "- 生成时间：${TIMESTAMP}"
    echo "- 订阅范围：${selected_count} 个 Enabled 订阅"
    echo "- 服务范围：${SERVICES}"
    if contains_service vm; then
      echo "- VM 异常事件检查窗口：过去 ${VM_EVENT_LOOKBACK_DAYS} 天（${vm_event_start_time} 至 ${vm_event_end_time} UTC）"
    fi
    echo "- 指标异常检查窗口：过去 ${METRIC_LOOKBACK_DAYS} 天（${metric_start_time} 至 ${metric_end_time} UTC），粒度 ${METRIC_INTERVAL}"
    echo
    echo "## 总览"
    echo
    jq -r '
      "| 指标 | 数量 |",
      "|---|---:|",
      "| 资源总数 | \(.totalResources) |",
      "| 需要关注 | \(.attentionRequired) |"
    ' "${SUMMARY_FILE}"
    if contains_service vm; then
      jq -r '"| VM 异常事件 | \(.vmAbnormalEvents) |"' "${SUMMARY_FILE}"
    fi
    jq -r '"| 指标异常 | \(.metricAnomalies) |"' "${SUMMARY_FILE}"
    jq -r '"| 扫描错误 | \(.scanErrors | length) |"' "${SUMMARY_FILE}"
    echo
    echo "## 按状态统计"
    echo
    jq -r '
      "| 状态 | 数量 |",
      "|---|---:|",
      (.byStatus[]? | "| \(.status) | \(.count) |")
    ' "${SUMMARY_FILE}"
    echo
    echo "## 按服务统计"
    echo
    jq -r '
      "| 服务 | 数量 |",
      "|---|---:|",
      (.byCategory[]? | "| \(.category) | \(.count) |")
    ' "${SUMMARY_FILE}"
    echo
    echo "## 需要关注的资源"
    echo
    jq -s -r '
      "| 状态 | 订阅 | 区域 | 资源组 | 类型 | 名称 | 原因 |",
      "|---|---|---|---|---|---|---|",
      (.[] | select(.status == "Warning" or .status == "Unhealthy" or .status == "Unknown")
        | "| \(.status) | \(.subscriptionName) | \(.location // "-") | \(.resourceGroup // "-") | \(.type) | \(.name) | \(.reason | gsub("\\|"; "/")) |")
    ' "${HEALTH_FILE}"
    echo
    echo "## 过去 ${METRIC_LOOKBACK_DAYS} 天指标异常"
    echo
    echo "### 按服务统计"
    echo
    jq -r '
      "| 服务 | 数量 |",
      "|---|---:|",
      (.metricAnomaliesByCategory[]? | "| \(.category) | \(.count) |")
    ' "${SUMMARY_FILE}"
    echo
    echo "### 按指标类型统计"
    echo
    jq -r '
      "| 指标类型 | 数量 |",
      "|---|---:|",
      (.metricAnomaliesByKind[]? | "| \(.kind) | \(.count) |")
    ' "${SUMMARY_FILE}"
    echo
    echo "### 指标异常明细"
    echo
    jq -s -r '
      "| 类型 | 服务 | 订阅 | 区域 | 资源组 | 名称 | 指标 | 聚合 | 阈值 | 异常点数 | 最大值 | 最小值 | 首次异常 | 最近异常 | 说明 |",
      "|---|---|---|---|---|---|---|---|---:|---:|---:|---:|---|---|---|",
      (.[] | "| \(.metricKind) | \(.category) | \(.subscriptionName) | \(.location // "-") | \(.resourceGroup // "-") | \(.name) | \(.metricName) | \(.aggregation) | \(.operator)\(.threshold) \(.unit) | \(.abnormalPointCount) | \(.maxValue) | \(.minValue) | \(.firstAbnormalTime) | \(.lastAbnormalTime) | \(.description | gsub("\\|"; "/")) |")
    ' "${METRIC_ANOMALIES_FILE}"
    echo
    if contains_service vm; then
      echo "## VM 过去 ${VM_EVENT_LOOKBACK_DAYS} 天异常事件"
      echo
      echo "### 按事件状态"
      echo
      jq -r '
        "| 状态 | 数量 |",
        "|---|---:|",
        (.vmAbnormalEventsByStatus[]? | "| \(.status) | \(.count) |")
      ' "${SUMMARY_FILE}"
      echo
      echo "### 按事件分类"
      echo
      jq -r '
        "| 分类 | 数量 |",
        "|---|---:|",
        (.vmAbnormalEventsByCategory[]? | "| \(.category) | \(.count) |")
      ' "${SUMMARY_FILE}"
      echo
      echo "### 事件明细"
      echo
      jq -s -r '
        "| 时间(UTC) | 级别 | 分类 | 状态 | 操作 | 资源组 | VM |",
        "|---|---|---|---|---|---|---|",
        (.[] | "| \(.time) | \(.level) | \(.category) | \(.status) | \(.operation | gsub("\\|"; "/")) | \(.resourceGroup) | \(.resourceName) |")
      ' "${VM_EVENTS_FILE}"
      echo
    fi
    echo "## 扫描错误"
    echo
    if [ -s "${SCAN_ERRORS_FILE}" ]; then
      jq -s -r '
        "| 订阅 | 类别 | 错误 |",
        "|---|---|---|",
        (.[] | "| \(.subscriptionName) | \(.category) | \(.message | gsub("\\n"; " ") | gsub("\\|"; "/")) |")
      ' "${SCAN_ERRORS_FILE}"
    else
      echo "无。"
    fi
  } >"${REPORT_FILE}"
}
