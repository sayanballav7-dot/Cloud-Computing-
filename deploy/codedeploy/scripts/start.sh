#!/bin/bash
set -euo pipefail
source /opt/hybrid-app/release/image.env
docker run -d --name hybrid-app --restart always -p 8080:8080 \
  -e DEPLOY_TARGET=aws-ec2 -e APP_VERSION="$APP_VERSION" \
  --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges \
  "$IMAGE"
