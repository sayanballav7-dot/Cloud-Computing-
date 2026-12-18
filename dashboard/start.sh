#!/usr/bin/env bash
# Start the presentation dashboard. Run from anywhere in WSL:
#   ~/hybrid-cloud/dashboard/start.sh
# Then open http://localhost:8099 in the Windows browser.
set -uo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
# Argo CD web UI on https://localhost:8443 (same command as the README), only if not already open
if command -v kubectl >/dev/null && ! (exec 3<>/dev/tcp/127.0.0.1/8443) 2>/dev/null; then
  nohup kubectl --context kind-hybrid-demo -n argocd port-forward svc/argocd-server 8443:443 \
    >/tmp/argocd-port-forward.log 2>&1 &
  echo "Argo CD UI port-forward started (log: /tmp/argocd-port-forward.log)"
fi
if command -v kubectl >/dev/null; then
  PW=$(kubectl --context kind-hybrid-demo -n argocd get secret argocd-initial-admin-secret \
       -o jsonpath='{.data.password}' 2>/dev/null | base64 -d 2>/dev/null)
  [ -n "${PW:-}" ] && echo "Argo CD login: admin / $PW"
fi
exec python3 "$DIR/server.py"
