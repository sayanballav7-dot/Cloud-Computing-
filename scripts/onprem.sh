#!/usr/bin/env bash
# Create / update / destroy the on-prem VMs on every host in hypervisors.yaml.
#
#   ./scripts/onprem.sh plan       # show what would change on every host
#   ./scripts/onprem.sh apply      # create/update the VMs (asks before each host)
#   ./scripts/onprem.sh destroy    # remove the VMs
#   ./scripts/onprem.sh apply pve1 # only one host
#
# Secrets come from environment variables (never from files in Git):
#   Proxmox: TF_VAR_proxmox_api_token   VMware: TF_VAR_vsphere_password
#   Hyper-V: TF_VAR_hyperv_password     KVM: SSH key (no password)
set -euo pipefail
ACTION="${1:-plan}"
ONLY="${2:-}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CFG="$ROOT/infra/onprem/hypervisors.yaml"
export CHECKPOINT_DISABLE=1

case "$ACTION" in plan|apply|destroy) ;; *) echo "usage: $0 plan|apply|destroy [host]"; exit 2 ;; esac

python3 "$ROOT/scripts/onprem_inventory.py" --check "$CFG"

python3 - "$CFG" <<'PY' > /tmp/onprem_hosts.txt
import sys, yaml
for h in yaml.safe_load(open(sys.argv[1]))["hosts"]:
    print(h["name"], h["type"])
PY

while read -r HOST TYPE; do
  [[ -n "$ONLY" && "$ONLY" != "$HOST" ]] && continue
  STACK="$ROOT/infra/onprem/stacks/$TYPE"
  echo "=================== $HOST ($TYPE) : $ACTION ==================="
  terraform -chdir="$STACK" init -input=false -upgrade >/dev/null
  # one Terraform workspace (= separate state) per host
  terraform -chdir="$STACK" workspace select -or-create "$HOST" >/dev/null
  terraform -chdir="$STACK" "$ACTION" -var "host_name=$HOST" -var "hypervisors_file=$CFG"
done < /tmp/onprem_hosts.txt

if [[ "$ACTION" == "apply" ]]; then
  python3 "$ROOT/scripts/onprem_inventory.py" "$CFG" > "$ROOT/ansible/inventory/hosts.yml"
  echo "Ansible inventory written to ansible/inventory/hosts.yml"
fi
