#!/usr/bin/env bash
# Usage: wait-onprem.sh <tag> <overlay>
# Read-only check that Argo CD rolled out the new version (does not deploy anything).
# Uses KUBECONFIG if set (demo), else SSH to the first RKE2 server (real on-prem).
source "$(dirname "$0")/common.sh"
TAG="${1:?tag}"; OVERLAY="${2:-dev}"
NS="hybrid-app-${OVERLAY}"
if [[ -n "${KUBECONFIG:-}" && -f "${KUBECONFIG}" ]]; then
  K="kubectl"
else
  K="ssh -o StrictHostKeyChecking=no ${ONPREM_SSH_USER:-ops}@${ONPREM_K8S_HOST:?} sudo /var/lib/rancher/rke2/bin/kubectl --kubeconfig /etc/rancher/rke2/rke2.yaml"
fi
# ask Argo CD to look at Git now instead of waiting for its 3-minute poll
$K -n argocd annotate application "hybrid-app-${OVERLAY}" argocd.argoproj.io/refresh=normal --overwrite >/dev/null 2>&1 || true
log "Waiting for Argo CD to roll out ${TAG} in ${NS}"
for _ in $(seq 1 60); do
  CUR=$($K -n "$NS" get deploy hybrid-app -o jsonpath='{.spec.template.spec.containers[0].image}' 2>/dev/null || true)
  if [[ "$CUR" == *":${TAG}" ]]; then
    $K -n "$NS" rollout status deploy/hybrid-app --timeout=180s
    $K -n "$NS" get pods -o wide
    exit 0
  fi
  sleep 5
done
die "Argo CD did not apply ${TAG} within 5 minutes (check the Argo CD UI)"
