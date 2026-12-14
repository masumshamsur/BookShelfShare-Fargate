# BookShelfShare (ECS Fargate) build guide

You build this project yourself, one phase at a time. Each guide tells you **what** to build, **which files** to read, the **exact commands** to run, and **how to check** it worked.

This is the container version of BookShelfShare: the same app, but the API runs as **Docker containers on ECS Fargate**, pulled from **Amazon ECR**, instead of on EC2 servers.

## How each guide is laid out

| Section | What it gives you |
|---|---|
| 🎯 **Goal** | What exists at the end of the phase |
| 📂 **Read first** | The files to open and skim before running anything |
| 🛠 **Build** | Numbered steps and commands |
| ✅ **Verify** | How to prove it works, in the console and the CLI |
| 🔑 **IAM moment** | Where IAM shows up in this phase, with a link to [iam-explained.md](iam-explained.md) |
| 🧠 **Check yourself** | 3 questions an interviewer could ask. Answer them out loud. |
| 💰 **Cost** | What starts billing in this phase |

## Roadmap

| # | Guide | You build | Time |
|---|---|---|---|
| 0 | [Prerequisites](00-prerequisites.md) | Tools, AWS login, budget alert, run the container locally | 30 min |
| 1 | [Network](01-network.md) | State bucket, VPC, 6 subnets, NAT, security group chain | 45 min |
| 2 | [Database](02-database.md) | RDS PostgreSQL in isolated subnets, password in Secrets Manager | 30 min |
| 3 | [Container registry](03-registry.md) | S3 web bucket, ECR repository, build and push the first image | 30 min |
| 4 | [App tier](04-app-tier.md) | ALB, ECS cluster, task definition, Fargate service, the 2 task roles | 60 min |
| 5 | [Edge + frontend](05-edge.md) | CloudFront, WAF, bucket policy, website live | 45 min |
| 6 | [Monitoring](06-monitoring.md) | Alarms, email alerts, dashboard | 20 min |
| 7 | [CI/CD](07-cicd.md) | GitHub repo, OIDC role, automatic image builds and deploys | 45 min |
| 8 | [Test + teardown](08-test-and-teardown.md) | Self-healing, scaling, bad-deploy rollback, failover, destroy | 60 min |

**Why is the registry its own phase?** The Fargate service needs an image to start. If ECR is empty, every task fails with `CannotPullContainerError`. So the order is: **ECR → push image → service.**

**Reference:** [IAM explained](iam-explained.md) · [Troubleshooting](troubleshooting.md) · [Architecture diagram](architecture.svg)

## Progress checklist

Tick these off as you go (edit this file, or copy the list into a GitHub issue):

- [ ] Phase 0: `aws sts get-caller-identity` works, budget alert set, app runs in Docker on localhost
- [ ] Phase 1: VPC resource map shows 6 subnets in 2 AZs
- [ ] Phase 2: RDS is "Available"; its secret appears in Secrets Manager
- [ ] Phase 3: image `v1` is in ECR with a scan result
- [ ] Phase 4: 2 tasks RUNNING, both targets "healthy" in the target group
- [ ] Phase 5: site loads on the CloudFront URL; a book with a cover was added
- [ ] Phase 6: alarm test email received; dashboard screenshot taken
- [ ] Phase 7: a `git push` built a new image and deployed a visible change
- [ ] Phase 8: demos recorded, README screenshots added, `terraform destroy` done

## Ground rules

1. **Always `plan` before `apply`.** Read the plan: what will be created, changed, destroyed?
2. **One phase per sitting is fine.** If you stop for more than a day, either keep going or `terraform destroy` (the NAT Gateway, ALB, RDS and Fargate tasks bill by the hour).
3. **When something breaks**, check [troubleshooting.md](troubleshooting.md) first, then read the error message slowly: it usually names the exact problem.
4. **Write down what surprised you.** It becomes the "What I learned" section of your README.
5. **Both labs can run side by side.** This one uses the `bookshelf-ecs` prefix and its own state bucket, so it never touches the EC2 version.
