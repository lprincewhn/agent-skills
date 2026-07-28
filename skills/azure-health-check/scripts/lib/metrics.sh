#!/usr/bin/env bash

METRIC_LOOKBACK_DAYS="${METRIC_LOOKBACK_DAYS:-7}"
METRIC_INTERVAL="${METRIC_INTERVAL:-PT1H}"

get_metric_start_time() {
  date -u -d "${METRIC_LOOKBACK_DAYS} days ago" +%Y-%m-%dT%H:%M:%SZ
}

get_metric_end_time() {
  date -u +%Y-%m-%dT%H:%M:%SZ
}

metric_specs_for_category() {
  local category="$1"

  case "${category}" in
    vm)
      cat <<'EOF'
[
  {"name":"Percentage CPU","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"CPU 使用率超过 90%"},
  {"name":"Available Memory Bytes","kind":"水位","aggregation":"Minimum","operator":"<","threshold":536870912,"unit":"bytes","description":"可用内存低于 512 MiB"},
  {"name":"OS Disk Read Operations/Sec","kind":"水位","aggregation":"Maximum","operator":">","threshold":5000,"unit":"ops/s","description":"OS 磁盘读 IOPS 超过 5000"},
  {"name":"OS Disk Write Operations/Sec","kind":"水位","aggregation":"Maximum","operator":">","threshold":5000,"unit":"ops/s","description":"OS 磁盘写 IOPS 超过 5000"},
  {"name":"Data Disk Read Operations/Sec","kind":"水位","aggregation":"Maximum","operator":">","threshold":5000,"unit":"ops/s","description":"数据磁盘读 IOPS 超过 5000"},
  {"name":"Data Disk Write Operations/Sec","kind":"水位","aggregation":"Maximum","operator":">","threshold":5000,"unit":"ops/s","description":"数据磁盘写 IOPS 超过 5000"}
]
EOF
      ;;
    mysql)
      cat <<'EOF'
[
  {"name":"cpu_percent","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"CPU 使用率超过 90%"},
  {"name":"memory_percent","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"内存使用率超过 90%"},
  {"name":"storage_percent","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"存储使用率超过 90%"},
  {"name":"io_consumption_percent","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"IO 消耗超过 90%"},
  {"name":"aborted_connections","kind":"错误率","aggregation":"Total","operator":">","threshold":0,"unit":"count","description":"存在异常中断连接"},
  {"name":"connections_failed","kind":"错误率","aggregation":"Total","operator":">","threshold":0,"unit":"count","description":"存在连接失败"},
  {"name":"replication_lag","kind":"时延","aggregation":"Maximum","operator":">","threshold":300,"unit":"seconds","description":"复制延迟超过 300 秒"}
]
EOF
      ;;
    amr)
      cat <<'EOF'
[
  {"name":"errors","kind":"错误率","aggregation":"Total","operator":">","threshold":0,"unit":"count","description":"存在 Redis 错误"},
  {"name":"cacheLatency","kind":"时延","aggregation":"Maximum","operator":">","threshold":100,"unit":"ms","description":"缓存时延超过 100 ms"},
  {"name":"usedmemorypercentage","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"内存使用率超过 90%"},
  {"name":"serverLoad","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"服务器负载超过 90%"}
]
EOF
      ;;
    documentdb)
      cat <<'EOF'
[
  {"name":"ServiceAvailability","kind":"错误率","aggregation":"Minimum","operator":"<","threshold":99,"unit":"%","description":"服务可用性低于 99%"},
  {"name":"ServerSideLatency","kind":"时延","aggregation":"Maximum","operator":">","threshold":100,"unit":"ms","description":"服务端时延超过 100 ms"},
  {"name":"NormalizedRUConsumption","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"标准化 RU 消耗超过 90%"},
  {"name":"DataUsage","kind":"水位","aggregation":"Maximum","operator":">","threshold":1099511627776,"unit":"bytes","description":"数据使用量超过 1 TiB"},
  {"name":"IndexUsage","kind":"水位","aggregation":"Maximum","operator":">","threshold":1099511627776,"unit":"bytes","description":"索引使用量超过 1 TiB"}
]
EOF
      ;;
    aks)
      cat <<'EOF'
[
  {"name":"node_cpu_usage_percentage","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"节点 CPU 使用率超过 90%"},
  {"name":"node_memory_working_set_percentage","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"节点内存工作集超过 90%"},
  {"name":"node_disk_usage_percentage","kind":"水位","aggregation":"Maximum","operator":">","threshold":90,"unit":"%","description":"节点磁盘使用率超过 90%"},
  {"name":"apiserver_request_duration_seconds","kind":"时延","aggregation":"Maximum","operator":">","threshold":1,"unit":"seconds","description":"API Server 请求时延超过 1 秒"},
  {"name":"apiserver_current_inflight_requests","kind":"水位","aggregation":"Maximum","operator":">","threshold":300,"unit":"count","description":"API Server 并发请求数超过 300"}
]
EOF
      ;;
    loadbalancer)
      cat <<'EOF'
[
  {"name":"DipAvailability","kind":"错误率","aggregation":"Average","operator":"<","threshold":99,"unit":"%","description":"后端实例可用性低于 99%"},
  {"name":"VipAvailability","kind":"错误率","aggregation":"Average","operator":"<","threshold":99,"unit":"%","description":"前端 VIP 可用性低于 99%"},
  {"name":"UsedSnatPorts","kind":"水位","aggregation":"Maximum","operator":">","threshold":900,"unit":"count","description":"已用 SNAT 端口超过 900"},
  {"name":"ByteCount","kind":"水位","aggregation":"Total","operator":">","threshold":1099511627776,"unit":"bytes","description":"流量超过 1 TiB"}
]
EOF
      ;;
    *)
      echo '[]'
      ;;
  esac
}

resource_metric_definitions() {
  local resource_id="$1"

  az monitor metrics list-definitions \
    --resource "${resource_id}" \
    --only-show-errors \
    -o json
}

resource_metric_values() {
  local resource_id="$1"
  local metric_name="$2"
  local aggregation="$3"
  local start_time="$4"
  local end_time="$5"

  az monitor metrics list \
    --resource "${resource_id}" \
    --metric "${metric_name}" \
    --aggregation "${aggregation}" \
    --start-time "${start_time}" \
    --end-time "${end_time}" \
    --interval "${METRIC_INTERVAL}" \
    --only-show-errors \
    -o json
}

append_metric_anomalies_for_resource() {
  local resource="$1"
  local start_time="$2"
  local end_time="$3"

  local category
  local resource_id
  category="$(jq -r '.category' <<<"${resource}")"
  resource_id="$(jq -r '.id' <<<"${resource}")"

  local specs
  specs="$(metric_specs_for_category "${category}")"
  if [ "$(jq 'length' <<<"${specs}")" -eq 0 ]; then
    return
  fi

  local definitions
  if ! definitions="$(resource_metric_definitions "${resource_id}" 2>&1)"; then
    append_scan_error \
      "$(jq -r '.subscriptionId' <<<"${resource}")" \
      "$(jq -r '.subscriptionName' <<<"${resource}")" \
      "metrics" \
      "Failed to list metric definitions for ${resource_id}: ${definitions}"
    return
  fi

  while IFS= read -r spec; do
    local metric_name
    local aggregation
    metric_name="$(jq -r '.name' <<<"${spec}")"
    aggregation="$(jq -r '.aggregation' <<<"${spec}")"

    if ! jq -e --arg name "${metric_name}" '
      (if type == "object" then (.value // []) elif type == "array" then . else [] end) as $definitions
      | any($definitions[]?; (.name.value == $name) or (.name.localizedValue == $name))
    ' <<<"${definitions}" >/dev/null; then
      continue
    fi

    local values
    if ! values="$(resource_metric_values "${resource_id}" "${metric_name}" "${aggregation}" "${start_time}" "${end_time}" 2>&1)"; then
      append_scan_error \
        "$(jq -r '.subscriptionId' <<<"${resource}")" \
        "$(jq -r '.subscriptionName' <<<"${resource}")" \
        "metrics" \
        "Failed to query metric ${metric_name} for ${resource_id}: ${values}"
      continue
    fi

    jq -c \
      --argjson resource "${resource}" \
      --argjson spec "${spec}" \
      --arg startTime "${start_time}" \
      --arg endTime "${end_time}" '
      def value_for($agg):
        if $agg == "Average" then .average
        elif $agg == "Minimum" then .minimum
        elif $agg == "Maximum" then .maximum
        elif $agg == "Total" then .total
        elif $agg == "Count" then .count
        else null
        end;
      def abnormal($op; $threshold):
        if . == null then false
        elif $op == ">" then . > $threshold
        elif $op == ">=" then . >= $threshold
        elif $op == "<" then . < $threshold
        elif $op == "<=" then . <= $threshold
        else false
        end;

      [ .value[]?.timeseries[]?.data[]?
        | {timeStamp, value: value_for($spec.aggregation)}
        | select(.value | abnormal($spec.operator; $spec.threshold))
      ] as $points
      | select($points | length > 0)
      | {
          subscriptionId: $resource.subscriptionId,
          subscriptionName: $resource.subscriptionName,
          category: $resource.category,
          id: $resource.id,
          name: $resource.name,
          resourceGroup: $resource.resourceGroup,
          location: $resource.location,
          type: $resource.type,
          metricName: $spec.name,
          metricKind: $spec.kind,
          aggregation: $spec.aggregation,
          operator: $spec.operator,
          threshold: $spec.threshold,
          unit: $spec.unit,
          description: $spec.description,
          startTime: $startTime,
          endTime: $endTime,
          abnormalPointCount: ($points | length),
          maxValue: ($points | map(.value) | max),
          minValue: ($points | map(.value) | min),
          firstAbnormalTime: ($points | first | .timeStamp),
          lastAbnormalTime: ($points | last | .timeStamp)
        }
      ' <<<"${values}" >>"${METRIC_ANOMALIES_FILE}"
  done < <(jq -c '.[]' <<<"${specs}")
}

collect_metric_anomalies() {
  local start_time="$1"
  local end_time="$2"

  while IFS= read -r resource; do
    append_metric_anomalies_for_resource "${resource}" "${start_time}" "${end_time}"
  done <"${INVENTORY_FILE}"
}
