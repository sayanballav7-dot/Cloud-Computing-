#!/usr/bin/env bash
# Usage: tf-aws.sh plan|apply
#   plan  -> writes infra/aws/tfplan (shown to the approver before the gate)
#   apply -> applies exactly that saved plan (after approval)
# Demo mode: no AWS account, so it validates the code and prints the security
# group rules Terraform WOULD create from security/rules.yaml.
source "$(dirname "$0")/common.sh"
ACTION="${1:?plan|apply}"
TF="terraform -chdir=$ROOT/infra/aws"
if [[ "$DEMO_MODE" == "true" ]]; then
  if [[ "$ACTION" == "apply" ]]; then
    log "DEMO: skipping real terraform apply (would create the VPC, ALB, ASG, ECR, CodeDeploy and the security groups shown in the plan stage)"
    exit 0
  fi
  log "DEMO: terraform validate + rules preview (no AWS account used)"
  # Work on a throw-away copy that has NO S3 backend, so no bucket or AWS key is needed.
  # Nothing from the real infra/aws/.terraform (S3 state) is carried over.
  DEMO_TF="$(mktemp -d)"
  trap 'rm -rf "$DEMO_TF"' EXIT
  cp -R "$ROOT/infra/aws/." "$DEMO_TF/"
  rm -rf "$DEMO_TF/.terraform" "$DEMO_TF/backend.hcl" "$DEMO_TF"/*.tfstate* "$DEMO_TF"/*_override.tf "$DEMO_TF/override.tf"
  sed -i '/backend "s3"/d' "$DEMO_TF"/*.tf          # drop the S3 backend line itself
  printf 'terraform {\n  backend "local" {}\n}\n' > "$DEMO_TF/backend_override.tf"
  # Settings that could point Terraform somewhere else are cleared for this step.
  unset TF_DATA_DIR TF_WORKSPACE TF_CLI_ARGS TF_CLI_ARGS_init TF_CLI_ARGS_console TF_CLI_ARGS_validate
  export TF_PLUGIN_CACHE_DIR="${HOME:-/tmp}/.terraform.d/plugin-cache"   # 2nd run is fast
  mkdir -p "$TF_PLUGIN_CACHE_DIR"
  TF="terraform -chdir=$DEMO_TF"
  if ! $TF init -input=false -reconfigure >"$DEMO_TF/init.log" 2>&1; then
    cat "$DEMO_TF/init.log"
    die "terraform init failed (log above)"
  fi
  $TF validate
  log "Security group rules Terraform would create (from security/rules.yaml)"
  # Cosmetic preview: if Terraform cannot print it, Python prints the same list and the run goes on.
  if ! echo '{ alb_from_internet = local.public_rules, ec2_app = local.aws_private_rules }' \
       | $TF console -var alert_email=demo@example.com -var rules_file="$ROOT/security/rules.yaml"; then
    echo "(terraform console preview not available - showing the rules with Python instead)"
    python3 - "$ROOT/security/rules.yaml" <<'PY' || echo "(rules preview skipped)"
import sys, yaml
rules = yaml.safe_load(open(sys.argv[1]))
for title, key in (("alb_from_internet", "public"), ("ec2_app", "aws_private")):
    print(f"{title}:")
    for r in rules.get(key) or []:
        frm = r.get("from_port", r.get("port")); to = r.get("to_port", r.get("port"))
        print(f"  - {r['name']}: {r['protocol']} {frm}-{to} from {r['source']}  ({r.get('description', r['name'])})")
PY
  fi
  exit 0
fi
$TF init -input=false -backend-config="bucket=${TF_STATE_BUCKET:?}" \
  -backend-config="key=aws/terraform.tfstate" -backend-config="region=${AWS_REGION:-ap-south-1}" \
  -backend-config="use_lockfile=true" -backend-config="encrypt=true"
case "$ACTION" in
  plan)  $TF plan -input=false -out=tfplan ;;
  apply) $TF apply -input=false tfplan ;;
  *) die "unknown action $ACTION" ;;
esac
