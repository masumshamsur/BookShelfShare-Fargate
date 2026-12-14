# syntax=docker/dockerfile:1
#
# BookShelfShare API image. THIS IS THE PRODUCTION ARTIFACT:
#   - on AWS: pushed to Amazon ECR and run by ECS Fargate
#   - on your laptop: built and run by docker-compose.yml
# Same image everywhere, only the environment variables change.
#
# Fargate runs X86_64 (Intel/AMD) by default in this lab. On an Apple Silicon Mac,
# build for that platform explicitly (scripts/push-image.sh does this for you):
#   docker buildx build --platform linux/amd64 -t bookshelf-api app/backend

FROM node:22-alpine

WORKDIR /app
ENV NODE_ENV=production

# 1. Dependencies first: this layer is cached until package*.json changes,
#    so editing code doesn't trigger a full reinstall on every build.
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --no-audit --no-fund && npm cache clean --force

# 2. RDS certificate bundle, so the app can verify it is really talking to RDS over TLS
#    (the task definition sets DB_CA_PATH=/app/rds-ca.pem). Unused locally (DB_SSL=false).
ADD --chmod=644 https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem /app/rds-ca.pem

# 3. Then the application code
COPY src ./src

# Don't run as root: the official image ships a "node" user
USER node

EXPOSE 3000

# Used by "docker run" and Docker Compose. ECS ignores this line: the same check is
# repeated as "healthCheck" in the task definition (terraform/modules/app/ecs.tf).
HEALTHCHECK --interval=15s --timeout=3s --start-period=20s --retries=3 \
  CMD wget -qO- http://localhost:3000/api/health || exit 1

CMD ["node", "src/server.js"]
