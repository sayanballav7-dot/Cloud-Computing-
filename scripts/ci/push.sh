#!/usr/bin/env bash
# Usage: push.sh <public|private> <tag>
# Pushes the scanned image to the registry of the chosen side and prints the
# full image reference on the last line (pipelines read it).
#   public  -> Amazon ECR          (demo: local registry, repo 'ecr/hybrid-app')
#   private -> Harbor on-prem      (demo: local registry, repo 'harbor/hybrid-app')
source "$(dirname "$0")/common.sh"
TARGET="${1:?public|private}"; TAG="${2:?tag}"
if [[ "$DEMO_MODE" == "true" ]]; then
  REG="${DEMO_REGISTRY:-localhost:5001}"
  [[ "$TARGET" == "public" ]] && REPO="$REG/ecr/hybrid-app" || REPO="$REG/harbor/hybrid-app"
elif [[ "$TARGET" == "public" ]]; then
  ACCOUNT=$(aws sts get-caller-identity --query Account --output text)
  REG="${ACCOUNT}.dkr.ecr.${AWS_REGION:-ap-south-1}.amazonaws.com"
  REPO="$REG/hybrid-app"
  aws ecr get-login-password --region "${AWS_REGION:-ap-south-1}" | docker login --username AWS --password-stdin "$REG" >&2
else
  REG="${HARBOR_HOST:?HARBOR_HOST not set}"
  REPO="$REG/${HARBOR_PROJECT:-hybrid}/hybrid-app"
  echo "${HARBOR_PASSWORD:?}" | docker login --username "${HARBOR_USERNAME:?}" --password-stdin "$REG" >&2
fi
log "Push ${REPO}:${TAG}" >&2
docker tag "${LOCAL_IMAGE}:${TAG}" "${REPO}:${TAG}"
docker push "${REPO}:${TAG}" >&2
echo "${REPO}:${TAG}"
