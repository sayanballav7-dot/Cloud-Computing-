#!/usr/bin/env bash
# Usage: scan.sh <tag>  - security gate. Fails the pipeline on:
#   * any CRITICAL fixable vulnerability in the image
#   * any secret (keys, passwords) committed in the repo
# HIGH image findings and IaC misconfigurations are reported (not blocking) - see reports/.
source "$(dirname "$0")/common.sh"
TAG="${1:?tag required}"
mkdir -p "$ROOT/reports"
log "Secret scan of the repository"
trivy fs --scanners secret --exit-code 1 --skip-dirs .terraform --skip-dirs reports "$ROOT"
log "Image vulnerability scan (blocking: CRITICAL)"
trivy image --exit-code 1 --ignore-unfixed --severity CRITICAL "${LOCAL_IMAGE}:${TAG}"
log "Image vulnerability report (HIGH, non-blocking)"
trivy image --exit-code 0 --ignore-unfixed --severity HIGH --format table \
  --output "$ROOT/reports/image-high.txt" "${LOCAL_IMAGE}:${TAG}"
log "Infrastructure-as-code misconfiguration report (non-blocking)"
trivy config --exit-code 0 --severity HIGH,CRITICAL --format table \
  --output "$ROOT/reports/iac.txt" "$ROOT/infra" || true
python3 "$ROOT/scripts/validate_rules.py" "$ROOT/security/rules.yaml"
