#!/usr/bin/env bash
# Uploads the frontend to the web bucket and clears the CloudFront cache.
#
#   ./scripts/deploy-frontend.sh <web-bucket> <cloudfront-distribution-id>
#
# Tip, from the terraform/ folder:
#   ../scripts/deploy-frontend.sh "$(terraform output -raw web_bucket)" "$(terraform output -raw cloudfront_distribution_id)"
set -euo pipefail

if [[ $# -ne 2 ]]; then
  echo "usage: $0 <web-bucket> <cloudfront-distribution-id>" >&2
  exit 1
fi

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

# --exclude keeps uploaded book covers from being deleted by --delete
aws s3 sync "$ROOT/app/frontend" "s3://$1" --delete --exclude "covers/*"
aws cloudfront create-invalidation --distribution-id "$2" --paths "/*" --query 'Invalidation.Id' --output text
echo "Frontend deployed. CloudFront refresh takes about a minute."
