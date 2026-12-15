# BookShelfShare on ECS Fargate

**A book-lending web app on a highly available 3-tier AWS architecture, with the API running as containers on ECS Fargate. Built entirely with Terraform and deployed through GitHub Actions.**

People share the books on their shelf; neighbours browse, search and request to borrow them.

![BookShelfShare app running on AWS: a shared book with its cover, and the Share a book form](docs/images/app.png)

_The live app, served through CloudFront: a shared book with its cover photo (stored in S3) and the **Share a book** form. The footer shows which Fargate task answered._

![Architecture](docs/architecture.svg)

## Architecture at a glance

| Tier | AWS services | Lives in |
|---|---|---|
| **Edge** | Route 53 (optional), CloudFront, AWS WAF, ACM | Global |
| **Web** | Application Load Balancer, NAT Gateway | Public subnets, 2 AZs |
| **App** | ECS Fargate service (Node.js API container), task execution role + task role | Private subnets, 2 AZs |
| **Data** | RDS PostgreSQL (Multi-AZ capable), Secrets Manager | Isolated subnets (no internet route) |
| **Images + storage** | Amazon ECR (API image), S3 (frontend, book covers) | Regional |
| **Operations** | CloudWatch Logs (awslogs), Container Insights, alarms, dashboard; SNS email alerts | Regional |
| **Delivery** | GitHub Actions with OIDC (no stored AWS keys): build → ECR → ECS rolling deploy | GitHub → AWS |

### How this differs from the EC2 version

| | EC2 version | This version (Fargate) |
|---|---|---|
| What runs the API | EC2 Auto Scaling Group | ECS Fargate service (no servers to patch) |
| Deployable artifact | zip in S3, unpacked by user-data | Docker image in ECR, immutable SHA tags |
| DB password | app calls Secrets Manager with the instance role | ECS injects it at start with the task **execution** role |
| IAM for the app tier | 1 instance role | 2 roles: execution role (ECS) + task role (app code) |
| ALB targets | instances | task IPs (`target_type = "ip"`) |
| Logs | CloudWatch agent | `awslogs` log driver |
| Shell access | Session Manager | ECS Exec |
| Bad deploy | instance refresh (no auto rollback set up) | circuit breaker rolls back automatically |
| CI/CD deploy role needs | S3 put, `StartInstanceRefresh` | ECR push, `RegisterTaskDefinition`, `UpdateService`, `iam:PassRole` |

### Design decisions
- **The image is the release:** the same Dockerfile runs on a laptop (Compose) and on Fargate. Tags are immutable and set to the git commit SHA, so "what is running?" always has one answer.
- **Defence in depth on the network:** CloudFront → `sg-alb` (CloudFront IPs only) → `sg-app` (ALB only) → `sg-db` (tasks only). The database subnets have no route to the internet at all.
- **Two locks on the load balancer:** the security group allows only CloudFront's IP ranges, and the listener rejects any request without a secret origin header.
- **No credentials anywhere:** RDS generates the DB password in Secrets Manager; ECS injects it; the app uses a task role; GitHub uses short-lived OIDC credentials.
- **Least-privilege IAM:** execution role and task role are split, each scoped to exact ARNs, and the deploy role may pass only those two roles to ECS (see [IAM explained](docs/iam-explained.md)).
- **Self-healing, elastic and safe to deploy:** ECS replaces failed tasks, service auto scaling runs 2 to 4 tasks on CPU, and the deployment circuit breaker rolls back a bad release.
- **Direct-to-S3 uploads:** the API signs short-lived presigned URLs, so large images never pass through the containers.
- **Explicit CPU platform:** the task definition pins `X86_64`; images are built with `buildx --platform linux/amd64`, which also works on Apple Silicon Macs.
- **Cost-aware lab defaults:** a single NAT Gateway, single-AZ RDS until the failover demo, small 0.25 vCPU tasks, and an S3 gateway endpoint (ECR image layers come from S3 through it, not the NAT).

## Repository layout

```
BookShelfShare-Fargate/
├── app/
│   ├── backend/          Node.js 22 + Express 5 REST API (pg, AWS SDK v3) + Dockerfile (the production image)
│   └── frontend/         Static HTML/CSS/JS, served from S3 via CloudFront
├── terraform/
│   ├── bootstrap/        S3 bucket for remote Terraform state (run once)
│   ├── main.tf           Root module: one module block per phase
│   └── modules/
│       ├── network/      VPC, subnets, IGW, NAT, routes, security groups
│       ├── database/     RDS PostgreSQL + managed secret
│       ├── storage/      S3 web bucket
│       ├── registry/     ECR repository (immutable tags, scan on push, lifecycle)
│       ├── app/          ALB, ECS cluster, task definition, Fargate service, auto scaling, 2 IAM roles
│       ├── edge/         CloudFront, OAC, bucket policy, WAF, optional domain
│       ├── monitoring/   CloudWatch alarms, dashboard, SNS
│       └── cicd/         GitHub OIDC deploy role
├── scripts/              push-image.sh, deploy-service.sh, deploy-frontend.sh
├── docker-compose.yml    local development only: db + api containers
├── .github/workflows/    test → build/push → deploy pipeline
└── docs/                 step-by-step build guide, IAM explainer, troubleshooting
```

## API

| Method | Path | Purpose |
|---|---|---|
| GET | `/api/health` | Load balancer and container health check |
| GET | `/api/health/db` | Database connectivity check |
| GET | `/api/books?search=` | List / search books |
| POST | `/api/books` | Share a book |
| GET | `/api/books/:id` | Book details |
| GET / POST | `/api/books/:id/requests` | List / create borrow requests |
| POST | `/api/uploads/cover-url` | Get a presigned S3 upload URL |

## Build it yourself

Follow the phased guide in [`docs/`](docs/README.md): network → database → container registry → app tier → edge → monitoring → CI/CD → demos and teardown.

**Run locally** (Docker only; Compose is for local development, not used on AWS):

```bash
docker compose up --build
# open http://localhost:3000
```

This starts PostgreSQL (`postgres:16`) and the API (built from [`app/backend/Dockerfile`](app/backend/Dockerfile)), which also serves the frontend.

**Cost:** about $3.30/day while running (NAT Gateway, ALB, RDS, 2 Fargate tasks, WAF). Everything is removable with `terraform destroy`. It uses its own `bookshelf-ecs` names and state bucket, so it can run next to the EC2 version in the same account.

## Screenshots

_The app itself is shown at the top. Add after Phase 8: ECS service with running tasks, target group health (IP targets), ECR images, CloudWatch dashboard, GitHub Actions run, circuit breaker rollback._

## What I learned

_Fill in as you build: what surprised you, what broke, and how you fixed it._

## Possible next steps
- HTTPS between CloudFront and the ALB (ACM certificate on the ALB)
- User sign-up and login with Amazon Cognito
- Interface VPC endpoints for ECR, Secrets Manager and CloudWatch Logs, to drop the NAT Gateway dependency
- ARM64 (Graviton) tasks with an ARM GitHub runner, for about 20% lower compute cost
- Blue/green deployments with ECS built-in blue/green or CodeDeploy
- FARGATE_SPOT for part of the tasks
- Read replica for search-heavy traffic
