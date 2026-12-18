#!/usr/bin/env bash
# Shared helpers for every CI tool (Jenkins, Azure Pipelines, Cloud Build, OCI DevOps).
# All pipelines call the same scripts, so behaviour is identical whichever tool runs them.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
export ROOT
DEMO_MODE="${DEMO_MODE:-false}"      # true = laptop demo (no AWS account, no hypervisor)
export DEMO_MODE
LOCAL_IMAGE="hybrid-app"
log() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
