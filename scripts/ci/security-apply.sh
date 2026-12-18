#!/usr/bin/env bash
# Usage: security-apply.sh <step>
#   validate   - check rules.yaml
#   aws-plan   - terraform plan (security groups come from rules.yaml)
#   aws-apply  - apply the saved plan
#   onprem     - ansible firewall role on every VM (one at a time)
#   k8s        - regenerate NetworkPolicy and commit it to the GitOps repo (Argo CD applies)
source "$(dirname "$0")/common.sh"
STEP="${1:?step}"
case "$STEP" in
  validate) python3 "$ROOT/scripts/validate_rules.py" "$ROOT/security/rules.yaml" ;;
  aws-plan) "$ROOT/scripts/ci/tf-aws.sh" plan ;;
  aws-apply) "$ROOT/scripts/ci/tf-aws.sh" apply ;;
  onprem)
    if [[ "$DEMO_MODE" == "true" ]]; then
      log "DEMO: render the nftables firewall each VM would get"
      ansible-playbook -i localhost, -c local "$ROOT/ansible/playbooks/render-firewall.yml"
      cat /tmp/nftables-preview.conf
    else
      cd "$ROOT/ansible" && ansible-playbook playbooks/firewall.yml
    fi ;;
  k8s)
    WORK="$(mktemp -d)"
    AUTH_URL="${GITOPS_REPO_URL:?}"
    [[ -n "${GIT_USERNAME:-}" ]] && AUTH_URL="${GITOPS_REPO_URL/:\/\//://${GIT_USERNAME}:${GIT_TOKEN}@}"
    git clone -q "$AUTH_URL" "$WORK/gitops"
    python3 "$ROOT/scripts/rules_to_networkpolicy.py" "$ROOT/security/rules.yaml" \
      > "$WORK/gitops/apps/hybrid-app/base/networkpolicy.yaml"
    cd "$WORK/gitops" || exit 1
    git add -A
    git -c user.name="ci-bot" -c user.email="ci-bot@hybrid.local" commit -qm "security: NetworkPolicy from rules.yaml" || { log "NetworkPolicy unchanged"; exit 0; }
    git push -q origin HEAD
    log "NetworkPolicy committed; Argo CD applies it" ;;
  *) die "unknown step $STEP" ;;
esac
