#!/usr/bin/env bash

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../../.." && pwd)"
TIMESTAMP="$(date -u +%Y%m%dT%H%M%SZ)"
OUTPUT_DIR="${OUTPUT_DIR:-"${ROOT_DIR}/azure-health-check-${TIMESTAMP}"}"
SUBSCRIPTIONS="${SUBSCRIPTIONS:-}"
SERVICES="${SERVICES:-vm,mysql,amr,documentdb,aks,loadbalancer}"
VM_EVENT_LOOKBACK_DAYS="${VM_EVENT_LOOKBACK_DAYS:-7}"
METRIC_LOOKBACK_DAYS="${METRIC_LOOKBACK_DAYS:-7}"
METRIC_INTERVAL="${METRIC_INTERVAL:-PT1H}"

INVENTORY_FILE="${OUTPUT_DIR}/inventory.jsonl"
HEALTH_FILE="${OUTPUT_DIR}/health.jsonl"
VM_EVENTS_FILE="${OUTPUT_DIR}/vm-events.jsonl"
METRIC_ANOMALIES_FILE="${OUTPUT_DIR}/metric-anomalies.jsonl"
SUMMARY_FILE="${OUTPUT_DIR}/summary.json"
REPORT_FILE="${OUTPUT_DIR}/report.md"
SCAN_ERRORS_FILE="${OUTPUT_DIR}/scan-errors.jsonl"

init_output_files() {
  mkdir -p "${OUTPUT_DIR}"
  : >"${INVENTORY_FILE}"
  : >"${HEALTH_FILE}"
  : >"${VM_EVENTS_FILE}"
  : >"${METRIC_ANOMALIES_FILE}"
  : >"${SCAN_ERRORS_FILE}"
}

require_command() {
  command -v "$1" >/dev/null 2>&1 || {
    echo "Missing required command: $1" >&2
    exit 1
  }
}

contains_service() {
  case ",${SERVICES}," in
    *",$1,"*) return 0 ;;
    *) return 1 ;;
  esac
}

normalize_subscription_filter() {
  if [ -z "${SUBSCRIPTIONS}" ]; then
    jq -c '.[]'
  else
    jq -c --arg filter "${SUBSCRIPTIONS}" '
      ($filter | split(",") | map(ascii_downcase | gsub("^\\s+|\\s+$"; ""))) as $wanted
      | .[]
      | select((.id | ascii_downcase) as $id | (.name | ascii_downcase) as $name | $wanted | index($id) or index($name))
    '
  fi
}

append_scan_error() {
  local subscription_id="$1"
  local subscription_name="$2"
  local category="$3"
  local message="$4"

  jq -cn \
    --arg subscriptionId "${subscription_id}" \
    --arg subscriptionName "${subscription_name}" \
    --arg category "${category}" \
    --arg message "${message}" \
    '{subscriptionId:$subscriptionId, subscriptionName:$subscriptionName, category:$category, message:$message}' \
    >>"${SCAN_ERRORS_FILE}"
}

append_resource_inventory() {
  local subscription_id="$1"
  local subscription_name="$2"
  local category="$3"
  local resource_type="$4"

  local payload
  if ! payload="$(az resource list --resource-type "${resource_type}" --only-show-errors -o json 2>&1)"; then
    append_scan_error "${subscription_id}" "${subscription_name}" "${category}" "${payload}"
    return
  fi

  jq -c \
    --arg subscriptionId "${subscription_id}" \
    --arg subscriptionName "${subscription_name}" \
    --arg category "${category}" '
    .[]
    | {
        subscriptionId: $subscriptionId,
        subscriptionName: $subscriptionName,
        category: $category,
        id,
        name,
        resourceGroup,
        location,
        type,
        provisioningState: .properties.provisioningState,
        powerState: .properties.powerState.code,
        size: null,
        sku: .sku.name,
        kind,
        extra: {
          state: .properties.state,
          version: .properties.version,
          kubernetesVersion: .properties.kubernetesVersion,
          nodeResourceGroup: .properties.nodeResourceGroup,
          frontendIpCount: ((.properties.frontendIPConfigurations // []) | length),
          backendPoolCount: ((.properties.backendAddressPools // []) | length),
          probeCount: ((.properties.probes // []) | length),
          ruleCount: ((.properties.loadBalancingRules // []) | length),
          locations: (.properties.locations // null)
        }
      }
    ' <<<"${payload}" >>"${INVENTORY_FILE}"
}

resource_health() {
  local resource_id="$1"
  az rest --only-show-errors \
    --method get \
    --url "https://management.azure.com${resource_id}/providers/Microsoft.ResourceHealth/availabilityStatuses/current?api-version=2025-05-01" \
    -o json 2>/dev/null || echo '{}'
}

classify_resource() {
  local resource_json="$1"
  local health_json="$2"

  jq -cn \
    --argjson resource "${resource_json}" \
    --argjson health "${health_json}" '
    def lower_or_empty: if . == null then "" else tostring | ascii_downcase end;
    def reason_parts:
      [
        (if (.resourceHealth.availabilityState // "") != "" then "ResourceHealth=" + .resourceHealth.availabilityState else empty end),
        (if (.provisioningState // "") != "" then "ProvisioningState=" + (.provisioningState|tostring) else empty end),
        (if (.powerState // "") != "" then "PowerState=" + (.powerState|tostring) else empty end)
      ];

    ($health.properties // {}) as $hp
    | ($resource + {
        resourceHealth: {
          availabilityState: ($hp.availabilityState // null),
          summary: ($hp.summary // null),
          reasonType: ($hp.reasonType // null),
          reasonChronicity: ($hp.reasonChronicity // null)
        }
      }) as $r
    | ($r.provisioningState | lower_or_empty) as $prov
    | ($r.resourceHealth.availabilityState | lower_or_empty) as $avail
    | ($r.powerState | lower_or_empty) as $power
    | $r
      + {
          status:
            (if $avail == "unavailable" then "Unhealthy"
             elif ($prov != "" and $prov != "succeeded") then "Unhealthy"
             elif ($power | test("stopped|deallocated")) then "Warning"
             elif $avail == "available" then "Healthy"
             elif $prov == "succeeded" then "Warning"
             else "Unknown"
             end)
        }
    | . + {reason: (reason_parts | if length == 0 then "No health signal returned" else join("; ") end)}
  '
}

collect_resource_health() {
  while IFS= read -r resource; do
    resource_id="$(jq -r '.id' <<<"${resource}")"
    health="$(resource_health "${resource_id}")"
    classify_resource "${resource}" "${health}" >>"${HEALTH_FILE}"
  done <"${INVENTORY_FILE}"
}
