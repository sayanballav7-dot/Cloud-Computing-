#!/usr/bin/env bash
# Removes everything the demo created (cluster, registry, Gitea, Jenkins, demo secrets).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
(cd "$ROOT/jenkins" && docker compose -f docker-compose.yml -f ../demo/docker-compose.demo.yml down -v) 2>/dev/null
kind delete cluster --name hybrid-demo
docker rm -f gitea kind-registry aws-ec2-sim 2>/dev/null
rm -rf "$ROOT/demo/.secrets" "$ROOT/demo/.jenkins-demo.env"
echo "Demo removed."
