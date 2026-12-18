#!/bin/bash
set -euo pipefail
source /etc/hybrid-app/env
source /opt/hybrid-app/release/image.env
aws ecr get-login-password --region "$AWS_REGION" | docker login --username AWS --password-stdin "$ECR_REGISTRY"
docker pull "$IMAGE"
