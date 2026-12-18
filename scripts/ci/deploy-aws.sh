#!/usr/bin/env bash
# Usage: deploy-aws.sh <image-ref> <tag> <env>
# Controlled AWS release (runs only after the approval gate):
#   1. EC2: CodeDeploy revision (appspec + image.env) -> S3 -> rolling deployment, auto-rollback
#   2. Lambda: 'sam deploy' (CloudFormation change set) with canary traffic shifting
#   3. Smoke test through the ALB
# Demo mode: builds the same revision bundle and SAM template check, then runs the
# CodeDeploy hook scripts against a local container that stands in for an EC2 instance.
source "$(dirname "$0")/common.sh"
IMAGE="${1:?image}"; TAG="${2:?tag}"; ENV="${3:-dev}"
BUNDLE_DIR="$(mktemp -d)"
cp -R "$ROOT/deploy/codedeploy/." "$BUNDLE_DIR/"
printf 'IMAGE=%s\nAPP_VERSION=%s\n' "$IMAGE" "$TAG" > "$BUNDLE_DIR/image.env"
(cd "$BUNDLE_DIR" && zip -qr "../revision-${TAG}.zip" .)
REV="$(dirname "$BUNDLE_DIR")/revision-${TAG}.zip"
log "CodeDeploy revision built: $REV"

if [[ "$DEMO_MODE" == "true" ]]; then
  log "DEMO: 'EC2 instance' = container aws-ec2-sim on http://localhost:8081"
  docker rm -f aws-ec2-sim >/dev/null 2>&1 || true
  # Same container settings as deploy/codedeploy/scripts/start.sh on a real EC2 instance.
  docker run -d --name aws-ec2-sim --restart unless-stopped -p 8081:8080 \
    -e DEPLOY_TARGET=aws-ec2-simulated -e APP_VERSION="$TAG" \
    --read-only --tmpfs /tmp --cap-drop ALL --security-opt no-new-privileges "$IMAGE" >/dev/null
  # CodeDeploy ValidateService hook, run against the simulated instance
  HEALTHY=false
  for _ in $(seq 1 30); do
    if docker exec aws-ec2-sim python -c "import urllib.request;urllib.request.urlopen('http://127.0.0.1:8080/health')" 2>/dev/null; then
      HEALTHY=true; break
    fi
    sleep 2
  done
  if [[ "$HEALTHY" != "true" ]]; then
    docker logs --tail 50 aws-ec2-sim || true
    die "simulated EC2 app did not become healthy (CodeDeploy would roll back here)"
  fi
  docker exec aws-ec2-sim python -c "import urllib.request;print(urllib.request.urlopen('http://127.0.0.1:8080/').read().decode())"
  log "DEMO: app is live on http://localhost:8081 (target aws-ec2-simulated)"
  log "DEMO: Lambda template check (sam validate --lint, runs offline)"
  if command -v sam >/dev/null; then
    (cd "$ROOT/serverless" && SAM_CLI_TELEMETRY=0 sam validate --lint --region "${AWS_REGION:-ap-south-1}") \
      || echo "(sam lint reported a problem above - not blocking the demo)"
  else
    echo "(sam not installed - skipped)"
  fi
  exit 0
fi

OUT() { terraform -chdir="$ROOT/infra/aws" output -raw "$1"; }
BUCKET=$(OUT artifacts_bucket); APP=$(OUT codedeploy_app); GROUP=$(OUT codedeploy_group); URL=$(OUT alb_url)
KEY="revisions/${TAG}.zip"
aws s3 cp "$REV" "s3://${BUCKET}/${KEY}"
log "CodeDeploy rolling deployment to the Auto Scaling Group"
DEP_ID=$(aws deploy create-deployment --application-name "$APP" --deployment-group-name "$GROUP" \
  --s3-location "bucket=${BUCKET},key=${KEY},bundleType=zip" \
  --description "Release ${TAG}" --query deploymentId --output text)
echo "Deployment: $DEP_ID"
aws deploy wait deployment-successful --deployment-id "$DEP_ID"

log "Lambda via SAM (change set + canary)"
(cd "$ROOT/serverless" && sam deploy --stack-name "hybrid-${ENV}-lambda" \
  --parameter-overrides "Env=${ENV} AppVersion=${TAG}" --no-confirm-changeset)

log "Smoke test $URL"
for _ in $(seq 1 30); do curl -fsS "$URL/health" && break; sleep 5; done
curl -fsS "$URL/"
