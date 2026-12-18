#!/usr/bin/env bash
# Usage: smoke.sh <tag>  - start the built image and check /health from inside the container.
source "$(dirname "$0")/common.sh"
TAG="${1:?tag required}"
NAME="smoke-${TAG//[^a-zA-Z0-9]/-}"
docker rm -f "$NAME" >/dev/null 2>&1 || true
docker run -d --name "$NAME" "${LOCAL_IMAGE}:${TAG}" >/dev/null
trap 'docker rm -f "$NAME" >/dev/null 2>&1 || true' EXIT
for _ in $(seq 1 20); do
  if docker exec "$NAME" python -c "import urllib.request,sys;sys.exit(0 if urllib.request.urlopen('http://127.0.0.1:8080/health').status==200 else 1)" 2>/dev/null; then
    log "Smoke test passed"; exit 0
  fi
  sleep 1
done
docker logs "$NAME" || true
die "container did not become healthy"
