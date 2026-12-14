#!/usr/bin/env bash
# Deploys a new image to the ECS service (the pipeline runs this too).
#
#   ./scripts/deploy-service.sh <cluster> <service> <task-family> <image-uri>
set -euo pipefail

[[ $# -eq 4 ]] || { echo "usage: $0 <cluster> <service> <task-family> <image-uri>" >&2; exit 1; }
CLUSTER="$1" SERVICE="$2" FAMILY="$3" IMAGE="$4"

# 1+2. Copy the latest task definition with only the image changed
#      (and without the read-only fields AWS won't accept back).
NEW_DEF=$(aws ecs describe-task-definition --task-definition "$FAMILY" --query taskDefinition |
  jq --arg IMAGE "$IMAGE" '
    .containerDefinitions |= map(if .name == "api" then .image = $IMAGE else . end)
    | del(.taskDefinitionArn, .revision, .status, .requiresAttributes, .compatibilities,
          .registeredAt, .registeredBy, .deregisteredAt)')

# 3. Register it as a new revision (needs iam:PassRole on the two task roles).
NEW_ARN=$(aws ecs register-task-definition --cli-input-json "$NEW_DEF" \
  --query taskDefinition.taskDefinitionArn --output text)
echo "Registered $NEW_ARN"

# 4. Rolling update: new tasks start, pass health checks, then old ones stop.
aws ecs update-service --cluster "$CLUSTER" --service "$SERVICE" --task-definition "$NEW_ARN" > /dev/null

# 5. Wait, then make sure ECS didn't roll back ("stable" is true after a rollback too).
echo "Waiting for the deployment to become stable..."
aws ecs wait services-stable --cluster "$CLUSTER" --services "$SERVICE"
RUNNING=$(aws ecs describe-services --cluster "$CLUSTER" --services "$SERVICE" \
  --query 'services[0].deployments[?status==`PRIMARY`].taskDefinition | [0]' --output text)
[[ "$RUNNING" == "$NEW_ARN" ]] || { echo "Deployment failed: ECS rolled back to $RUNNING" >&2; exit 1; }

echo "Deployed $IMAGE"
