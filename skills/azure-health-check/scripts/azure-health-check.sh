#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck source=/dev/null
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/lib/metrics.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/lib/report.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/checks/vm.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/checks/mysql.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/checks/amr.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/checks/documentdb.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/checks/aks.sh"
# shellcheck source=/dev/null
source "${SCRIPT_DIR}/checks/loadbalancer.sh"

require_command az
require_command jq
init_output_files

az account show --only-show-errors >/dev/null

subscriptions_json="$(az account list --all --only-show-errors --query '[?state==`Enabled`].{id:id,name:name,tenantId:tenantId,state:state}' -o json)"
selected_count="$(normalize_subscription_filter <<<"${subscriptions_json}" | jq -s 'length')"
if [ "${selected_count}" -eq 0 ]; then
  echo "No enabled subscriptions matched the requested filter." >&2
  exit 1
fi

vm_event_start_time="$(date -u -d "${VM_EVENT_LOOKBACK_DAYS} days ago" +%Y-%m-%dT%H:%M:%SZ)"
vm_event_end_time="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
metric_start_time="$(get_metric_start_time)"
metric_end_time="$(get_metric_end_time)"

while IFS= read -r subscription; do
  subscription_id="$(jq -r '.id' <<<"${subscription}")"
  subscription_name="$(jq -r '.name' <<<"${subscription}")"

  if ! az account set --subscription "${subscription_id}" --only-show-errors >/dev/null 2>&1; then
    append_scan_error "${subscription_id}" "${subscription_name}" "subscription" "Failed to set Azure subscription context."
    continue
  fi

  contains_service vm && check_vm "${subscription_id}" "${subscription_name}" "${vm_event_start_time}" "${vm_event_end_time}"
  contains_service mysql && check_mysql "${subscription_id}" "${subscription_name}"
  contains_service amr && check_amr "${subscription_id}" "${subscription_name}"
  contains_service documentdb && check_documentdb "${subscription_id}" "${subscription_name}"
  contains_service aks && check_aks "${subscription_id}" "${subscription_name}"
  contains_service loadbalancer && check_loadbalancer "${subscription_id}" "${subscription_name}"
done < <(normalize_subscription_filter <<<"${subscriptions_json}")

collect_resource_health
collect_metric_anomalies "${metric_start_time}" "${metric_end_time}"
generate_summary_report "${selected_count}" "${vm_event_start_time}" "${vm_event_end_time}" "${metric_start_time}" "${metric_end_time}"

echo "Health check completed."
echo "Report: ${REPORT_FILE}"
echo "Raw data: ${HEALTH_FILE}"
echo "VM events: ${VM_EVENTS_FILE}"
echo "Metric anomalies: ${METRIC_ANOMALIES_FILE}"
echo "Summary: ${SUMMARY_FILE}"
