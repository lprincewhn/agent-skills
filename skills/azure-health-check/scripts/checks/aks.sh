#!/usr/bin/env bash

check_aks() {
  local subscription_id="$1"
  local subscription_name="$2"

  append_resource_inventory "${subscription_id}" "${subscription_name}" "aks" "Microsoft.ContainerService/managedClusters"
}
