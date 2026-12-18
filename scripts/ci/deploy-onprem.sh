#!/usr/bin/env bash
# Usage: deploy-onprem.sh <image-ref> <tag> <overlay>
# GitOps: the pipeline NEVER touches the cluster. It commits the new image tag to
# the GitOps repo; Argo CD (inside the cluster) pulls the change and syncs.
source "$(dirname "$0")/common.sh"
IMAGE="${1:?image}"; TAG="${2:?tag}"; OVERLAY="${3:-dev}"
REPO_NAME="${IMAGE%:*}"
WORK="$(mktemp -d)"
AUTH_URL="${GITOPS_REPO_URL:?}"
if [[ -n "${GIT_USERNAME:-}" && -n "${GIT_TOKEN:-}" ]]; then
  AUTH_URL="${GITOPS_REPO_URL/:\/\//://${GIT_USERNAME}:${GIT_TOKEN}@}"
fi
git clone -q "$AUTH_URL" "$WORK/gitops"
cd "$WORK/gitops" || exit 1
K="apps/hybrid-app/overlays/${OVERLAY}/kustomization.yaml"
[[ -f "$K" ]] || die "overlay $OVERLAY not found in GitOps repo"
python3 - "$K" "$REPO_NAME" "$TAG" <<'PY'
import sys, yaml
path, name, tag = sys.argv[1:]
doc = yaml.safe_load(open(path))
doc["images"] = [{"name": "hybrid-app", "newName": name, "newTag": tag}]
open(path, "w").write(yaml.safe_dump(doc, sort_keys=False))
PY
git -c user.name="ci-bot" -c user.email="ci-bot@hybrid.local" commit -qam "deploy(${OVERLAY}): hybrid-app ${TAG}" || { log "no change"; exit 0; }
git push -q origin HEAD
log "GitOps repo updated: ${OVERLAY} -> ${REPO_NAME}:${TAG}. Argo CD will sync it."
