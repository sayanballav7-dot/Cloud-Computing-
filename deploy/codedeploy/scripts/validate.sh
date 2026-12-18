#!/bin/bash
# Fail the deployment (and trigger auto-rollback) if the app is not healthy within 60s.
for _ in $(seq 1 30); do
  if curl -fsS http://127.0.0.1:8080/health >/dev/null; then
    echo "healthy"; exit 0
  fi
  sleep 2
done
echo "app did not become healthy"; docker logs hybrid-app --tail 50 || true
exit 1
