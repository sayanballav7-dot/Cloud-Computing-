#!/usr/bin/env bash
# Usage: test.sh <tag>  - unit tests (Dockerfile 'test' stage) + container smoke test.
source "$(dirname "$0")/common.sh"
TAG="${1:?tag required}"
log "Unit tests (pytest inside the Dockerfile 'test' stage)"
docker build --target test -t "${LOCAL_IMAGE}:test-${TAG}" "$ROOT/app"
docker rmi "${LOCAL_IMAGE}:test-${TAG}" >/dev/null 2>&1 || true
"$ROOT/scripts/ci/smoke.sh" "$TAG"
