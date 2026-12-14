#!/usr/bin/env bash
# Builds the API image and pushes it to Amazon ECR.
#
#   ./scripts/push-image.sh <ecr-repository-url> <tag> [platform]
#
#   <tag>       e.g. v1 for the first manual push, the git commit SHA in CI.
#               The repository has IMMUTABLE tags: a tag can be pushed only once.
#   [platform]  default linux/amd64, to match the task definition's X86_64.
#               Use linux/arm64 if you set cpu_architecture = "ARM64" in Terraform.
#
# Tip, from the terraform/ folder:
#   ../scripts/push-image.sh "$(terraform output -raw ecr_repository_url)" v1
set -euo pipefail

if [[ $# -lt 2 ]]; then
  echo "usage: $0 <ecr-repository-url> <tag> [platform]" >&2
  exit 1
fi

REPO="$1"
TAG="$2"
PLATFORM="${3:-linux/amd64}"
REGISTRY="${REPO%%/*}"   # 123456789012.dkr.ecr.us-east-1.amazonaws.com
REGION="$(cut -d. -f4 <<<"$REGISTRY")"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# 1. Log Docker in to ECR. The password is a 12-hour token made from your AWS identity
#    (needs ecr:GetAuthorizationToken). No long-lived registry password exists.
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"

# 2. Build for the platform Fargate runs, then push.
#    On an Apple Silicon Mac, --platform linux/amd64 makes Docker build an Intel image
#    (through emulation, so it is slower). Without it, Fargate would fail to start the task
#    with "exec format error".
#    --provenance=false keeps a single plain image in ECR instead of an image index
#    plus an attestation (simpler to read in the console).
docker buildx build \
  --platform "$PLATFORM" \
  --provenance=false \
  --tag "$REPO:$TAG" \
  --push \
  "$ROOT/app/backend"

echo "Pushed $REPO:$TAG ($PLATFORM)"
