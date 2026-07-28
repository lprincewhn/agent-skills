#!/usr/bin/env bash

check_vm() {
  local subscription_id="$1"
  local subscription_name="$2"
  local start_time="$3"
  local end_time="$4"

  append_vm_inventory "${subscription_id}" "${subscription_name}"
  append_vm_abnormal_events "${subscription_id}" "${subscription_name}" "${start_time}" "${end_time}"
}

append_vm_inventory() {
  local subscription_id="$1"
  local subscription_name="$2"

  local payload
  if ! payload="$(az vm list -d --only-show-errors -o json 2>&1)"; then
    append_scan_error "${subscription_id}" "${subscription_name}" "vm" "${payload}"
    return
  fi

  jq -c \
    --arg subscriptionId "${subscription_id}" \
    --arg subscriptionName "${subscription_name}" '
    .[]
    | {
        subscriptionId: $subscriptionId,
        subscriptionName: $subscriptionName,
        category: "vm",
        id,
        name,
        resourceGroup,
        location,
        type: "Microsoft.Compute/virtualMachines",
        provisioningState,
        powerState,
        size: .hardwareProfile.vmSize,
        sku: null
      }
    ' <<<"${payload}" >>"${INVENTORY_FILE}"
}

append_vm_abnormal_events() {
  local subscription_id="$1"
  local subscription_name="$2"
  local start_time="$3"
  local end_time="$4"

  local payload
  if ! payload="$(az monitor activity-log list \
    --start-time "${start_time}" \
    --end-time "${end_time}" \
    --namespace Microsoft.Compute \
    --max-events 10000 \
    --only-show-errors \
    -o json 2>&1)"; then
    append_scan_error "${subscription_id}" "${subscription_name}" "vm-events" "${payload}"
    return
  fi

  jq -c \
    --arg subscriptionId "${subscription_id}" \
    --arg subscriptionName "${subscription_name}" '
    .[]
    | select(.resourceId // "" | test("/virtualMachines/"; "i"))
    | select(
        ((.status.value // "") | test("Failed|Error|Conflict|Unauthorized|Forbidden"; "i"))
        or ((.level // "") | test("Error|Critical"; "i"))
        or ((.category.value // "") | test("ResourceHealth|ServiceHealth"; "i"))
      )
    | {
        subscriptionId: $subscriptionId,
        subscriptionName: $subscriptionName,
        time: .eventTimestamp,
        level: (.level // "Unknown"),
        category: (.category.value // "Unknown"),
        status: (.status.value // "Unknown"),
        operation: (.operationName.value // "Unknown"),
        resourceGroup: (.resourceGroupName // "Unknown"),
        resourceId: .resourceId,
        resourceName: (.resourceId | split("/")[-1]),
        caller: (.caller // null),
        subStatus: (.subStatus.value // null),
        message: (.properties.statusMessage // .description // "")
      }
    ' <<<"${payload}" >>"${VM_EVENTS_FILE}"
}
