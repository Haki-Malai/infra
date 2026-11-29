#!/usr/bin/env bash
set -euo pipefail

# The plan and apply jobs run from the shared terraform root.
target=${1:?Expected a deployment target}
plan_args=(-input=false -lock-timeout=5m -out=tfplan)
if [[ "$target" == full-stack ]]; then
  exec terraform plan "${plan_args[@]}"
fi

config="$(dirname "$0")/deployment-targets.json"
addresses=$(jq -cer --arg target "$target" '.[$target] | select(type == "array" and length > 0) | .[]' "$config")
while IFS= read -r address; do
  plan_args+=("-target=$address")
done <<< "$addresses"
terraform plan "${plan_args[@]}"

# Terraform also visits dependencies of the requested addresses. Check the
# actual plan before saving it for approval, including imports and moves.
terraform show -json tfplan | jq -er --arg target "$target" --slurpfile config "$config" '
  $config[0][$target] as $allowed |
  [.resource_changes[]? | select(.mode == "managed") |
   select(.change.actions != ["no-op"] or .change.importing or .previous_address) |
   (.address, (.previous_address // empty)) |
   select((split("[")[0] as $base | $allowed | index($base)) == null)] as $outside |
  if $outside == [] then "Verified deployment target: " + $target
  else error("Changes outside " + $target + ": " + ($outside | join(", "))) end'
