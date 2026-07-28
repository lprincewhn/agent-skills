#!/usr/bin/env bash

check_amr() {
  local subscription_id="$1"
  local subscription_name="$2"

  append_resource_inventory "${subscription_id}" "${subscription_name}" "amr" "Microsoft.Cache/Redis"
  append_resource_inventory "${subscription_id}" "${subscription_name}" "amr" "Microsoft.Cache/redisEnterprise"
  append_resource_inventory "${subscription_id}" "${subscription_name}" "amr" "Microsoft.Cache/redisEnterprise/databases"
}
