# Phase 0: Prerequisites

## 🎯 Goal
Your laptop can talk to AWS, a budget alert protects you from surprise bills, and the app runs locally **in the same Docker image that will later run on Fargate**.

## 🛠 Build

### 1. Tools
Check each one (install with Homebrew if missing):

```bash
aws --version
```

```bash
terraform version
```

```bash
node --version
```

```bash
docker --version
```

```bash
docker buildx version
```

```bash
jq --version
```

| Tool | Need | Install |
|---|---|---|
| AWS CLI | v2 | `brew install awscli` |
| Terraform | 1.10 or newer | `brew install terraform` |
| Node.js | 22 or newer | `brew install node@22` |
| Docker Desktop | any recent (includes `buildx`) | docker.com |
| jq | any | `brew install jq` (the deploy script uses it) |
| Session Manager plugin | for ECS Exec (a shell inside a container) in Phase 4 | `brew install --cask session-manager-plugin` |

### 2. AWS login

```bash
aws sts get-caller-identity
```

You should see your account ID and an ARN. 🔑 **This is the identity Terraform will use** to create everything. It needs admin-level rights for this lab.

### 3. Budget alert (do not skip)
AWS Console → **Billing and Cost Management → Budgets → Create budget** → *Use a template* → **Monthly cost budget** → amount **$25** → your email → Create.

If you already made one for the EC2 version, it covers this lab too.

### 4. Run the app locally with Docker Compose
In this lab the **Dockerfile is the production artifact**. The image you build here is the same kind of image Fargate runs. Only the environment variables change.

| Compose service | What it is | AWS equivalent (later phases) |
|---|---|---|
| `db` | official `postgres:16` image (no Dockerfile needed) | RDS PostgreSQL |
| `api` | built from [`app/backend/Dockerfile`](../app/backend/Dockerfile) | same image, pushed to ECR, run by ECS Fargate |
| frontend | files served by the `api` container | S3 + CloudFront |

First, read [`app/backend/Dockerfile`](../app/backend/Dockerfile) and [`docker-compose.yml`](../docker-compose.yml). The comments explain each line.

From the `BookShelfShare-Fargate` folder:

```bash
docker compose up --build
```

Open http://localhost:3000, share a book (skip the cover: uploads need S3, which arrives in Phase 4), then request to borrow it. Edits to `app/frontend/` show up on refresh. Changes to backend code need `docker compose up --build` again.

Useful commands:

```bash
docker compose ps
```

```bash
docker compose logs -f api
```

```bash
docker compose exec db psql -U bookshelf -d bookshelf -c 'SELECT id, title, owner_name FROM books;'
```

Stop with `Ctrl+C`, then `docker compose down` (add `-v` to delete the data too).

**Alternative while coding the backend:** run only the database in Docker and the API with Node (auto-restarts on save):

```bash
docker compose up -d db
```

```bash
cd app/backend && cp .env.example .env && npm install && npm run dev
```

Run the tests:

```bash
cd app/backend && npm test
```

### 5. Apple Silicon Mac? Build once for Intel
Fargate in this lab runs **X86_64** (Intel/AMD). A Mac with an M-series chip builds **ARM64** images by default. Try a cross-platform build now, so Phase 3 has no surprises:

```bash
docker buildx build --platform linux/amd64 -t bookshelf-api:amd64 app/backend
```

```bash
docker image inspect bookshelf-api:amd64 --format '{{.Os}}/{{.Architecture}}'
```

It should print `linux/amd64`. The build is slower than normal because Docker emulates an Intel CPU. On an Intel Mac or Linux PC you don't need `--platform`, but it doesn't hurt.

## ✅ Verify
- [ ] `aws sts get-caller-identity` prints your account
- [ ] Budget created
- [ ] You added a book on localhost and saw "1 pending request"
- [ ] The `linux/amd64` build worked

## 🔑 IAM moment
`aws sts get-caller-identity` answers "who am I?" for AWS. Keep this in mind: in Phase 4 you'll ask the same question **from inside a running container** and get a completely different answer (a role). Read [iam-explained.md §1–2](iam-explained.md#1-the-one-question) now; it takes about 5 minutes.

## 🧠 Check yourself
1. In the Dockerfile, why are `package*.json` copied and installed **before** `src/`? (Hint: layer caching.)
2. Inside Compose the API connects to `DB_HOST=db`, not `localhost`. Why?
3. What is the difference between the app's **health** endpoint and **health/db** endpoint, and why does the load balancer use the first one? (Hint: [app.js](../app/backend/src/app.js))
4. Where does the app get its database password locally, and who gives it the password on AWS? (Hint: [db.js](../app/backend/src/db.js))
5. What would happen if you pushed an ARM64 image and Fargate tried to run it on X86_64?

## 💰 Cost (whole project, us-east-1, approximate)

| Resource | Per hour | Notes |
|---|---|---|
| NAT Gateway | $0.045 + data | Biggest fixed cost |
| ALB | ~$0.025 | |
| RDS db.t4g.micro | ~$0.016 | ×2 with Multi-AZ |
| 2× Fargate task (0.25 vCPU, 0.5 GB) | ~$0.025 | No free tier for Fargate |
| WAF | ~$0.008 | $5/month + $1 per rule, prorated |
| Public IPv4 addresses | $0.005 each | NAT EIP + ALB IPs |
| ECR, Container Insights, CloudWatch | cents | ECR storage $0.10/GB-month |
| **Total** | **≈ $0.14/hour ≈ $3.30/day** | Destroy when you're not using it |
