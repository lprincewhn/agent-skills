#!/usr/bin/env bash

check_loadbalancer() {
  local subscription_id="$1"
  local subscription_name="$2"

  append_resource_inventory "${subscription_id}" "${subscription_name}" "loadbalancer" "Microsoft.Network/loadBalancers"
}
