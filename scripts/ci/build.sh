#!/usr/bin/env bash
# Usage: build.sh <tag>  - builds the runtime image hybrid-app:<tag>.
source "$(dirname "$0")/common.sh"
TAG="${1:?tag required}"
log "Build runtime image ${LOCAL_IMAGE}:${TAG}"
docker build --target runtime --build-arg APP_VERSION="${TAG}" \
  --label "org.opencontainers.image.revision=${GIT_COMMIT:-unknown}" \
  -t "${LOCAL_IMAGE}:${TAG}" "$ROOT/app"
