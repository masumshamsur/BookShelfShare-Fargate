# Phase 7: CI/CD

## 🎯 Goal
Pushing to `main` on GitHub tests the code, builds a new image tagged with the commit SHA, pushes it to ECR, rolls it out to ECS with no downtime (and checks it didn't roll back), then publishes the frontend. GitHub gets into AWS with **temporary** credentials through OIDC, so no access keys are stored in GitHub.

## 📂 Read first
- [`terraform/modules/cicd/main.tf`](../terraform/modules/cicd/main.tf): **IAM Situation 3**, read every comment, especially `iam:PassRole`
- [`.github/workflows/deploy.yml`](../.github/workflows/deploy.yml): look for `permissions: id-token: write` and `role-to-assume`
- [`scripts/deploy-service.sh`](../scripts/deploy-service.sh): render → register → update → wait → check

### The pipeline

| Step | What happens | IAM it needs |
|---|---|---|
| test | `npm ci`, `npm test`, `docker build` (on every PR too) | none |
| 1. build + push | image `<repo>:<commit-sha>` → ECR | `ecr:GetAuthorizationToken`, ECR push actions |
| 2. render | latest task definition, with only the image changed | `ecs:DescribeTaskDefinition` |
| 3. register | that copy becomes revision N+1 | `ecs:RegisterTaskDefinition` + **`iam:PassRole`** |
| 4. update + wait | rolling deployment, wait until stable, fail on rollback | `ecs:UpdateService`, `ecs:DescribeServices` |
| 5. frontend | S3 sync + CloudFront invalidation | `s3:*Object`, `s3:ListBucket`, `cloudfront:CreateInvalidation` |

## 🛠 Build

### 1. Make it a git repo (this folder only)
From the `BookShelfShare-Fargate` folder:

```bash
git init -b main
```

Check that commits will carry **your** name and email:

```bash
git config user.name && git config user.email
```

Then add everything and check what's staged:

```bash
git add . && git status
```

Make sure **no** `terraform.tfvars`, `*.tfstate`, `.env` or `node_modules` files are listed. `.gitignore` handles them, but always look.

```bash
git commit -m "BookShelfShare on ECS Fargate: 3-tier AWS app with Terraform"
```

### 2. Create the GitHub repo and push
With the GitHub CLI:

```bash
gh repo create BookShelfShare-Fargate --public --source=. --remote=origin --push
```

Or create an empty repo on github.com, then:

```bash
git remote add origin https://github.com/<you>/BookShelfShare-Fargate.git && git push -u origin main
```

The first workflow run will **fail at the deploy step**. That's expected: AWS doesn't trust GitHub yet.

### 3. Create the deploy role
1. Set `github_repo = "<you>/BookShelfShare-Fargate"` in `terraform.tfvars`.
2. Check whether your account already has GitHub's OIDC provider (there's one per account):

```bash
aws iam list-open-id-connect-providers
```

If the list includes `token.actions.githubusercontent.com`, keep `create_github_oidc_provider = false`. If not, set it to `true`.

> **Running both labs?** Only one of them may create the provider. If the EC2 lab created it, keep `false` here. But then destroying the EC2 lab deletes the provider and breaks this pipeline. If that happens, set `true` here and apply again.

3. Uncomment `module "cicd"` in `main.tf` and the PHASE 7 output.
4. Run:

```bash
terraform init && terraform apply
```

### 4. Tell GitHub the values (repo variables, not secrets: none of these are secret)
From the `terraform/` folder:

```bash
gh variable set AWS_ROLE_ARN --body "$(terraform output -raw github_actions_role_arn)"
```

```bash
gh variable set AWS_REGION --body "us-east-1"
```

```bash
gh variable set ECR_REPOSITORY_URL --body "$(terraform output -raw ecr_repository_url)"
```

```bash
gh variable set ECS_CLUSTER --body "$(terraform output -raw ecs_cluster_name)"
```

```bash
gh variable set ECS_SERVICE --body "$(terraform output -raw ecs_service_name)"
```

```bash
gh variable set TASK_FAMILY --body "$(terraform output -raw task_family)"
```

```bash
gh variable set WEB_BUCKET --body "$(terraform output -raw web_bucket)"
```

```bash
gh variable set CF_DISTRIBUTION_ID --body "$(terraform output -raw cloudfront_distribution_id)"
```

(Without `gh`: repo → Settings → Secrets and variables → Actions → *Variables* tab.)

### 5. Ship a visible change
Change the tagline in [`app/frontend/index.html`](../app/frontend/index.html), and the health message in [`app/backend/src/app.js`](../app/backend/src/app.js) (for example `status: 'ok, v2'`), so both the frontend and a new image ship. Then:

```bash
git commit -am "Update tagline and health message" && git push
```

Watch it run:

```bash
gh run watch
```

The deploy step takes about 5 minutes: the build, then ECS starts 2 new tasks, waits for them to be healthy, drains the old ones (30 s) and stops them.

## ✅ Verify
- [ ] The workflow is green: *test* → *deploy*
- [ ] The new tagline shows on the site (after about a minute)
- [ ] ECR has a new image tagged with the commit SHA:

```bash
aws ecr describe-images --repository-name bookshelf-ecs/api --query 'sort_by(imageDetails,&imagePushedAt)[-3:].[imageTags[0],imagePushedAt]' --output table
```

- [ ] ECS → service → *Deployments* tab: a new deployment, task definition revision **2**, status *Completed*. The site stayed up the whole time.
- [ ] The new image is the one running:

```bash
curl -s "$(terraform output -raw site_url)/api/health"
```

- [ ] Every commit shows only you as the author:

```bash
git log --format='%h %an <%ae>%n%b' | head -20
```

## 🔑 IAM moment: Situation 3
Read [iam-explained.md §4, Situation 3](iam-explained.md#situation-3-github-actions-deploys-phase-7). Then:
- IAM console → Roles → `bookshelf-ecs-github-deploy` → **Trust relationships**. Find the `sub` condition: only *your repo's main branch* can assume this role.
- Same role → *Permissions* → find `HandTheTwoTaskRolesToEcs`. It allows `iam:PassRole` on exactly two role ARNs, and only to `ecs-tasks.amazonaws.com`.
- **Experiment:** remove the task role ARN from that statement, `terraform apply`, and re-run the workflow (*Actions* → the last run → *Re-run all jobs*). The register step fails with `… is not authorized to perform: iam:PassRole on resource: …bookshelf-ecs-task`. Put it back and apply again.
- CloudTrail → *Event history* → filter by *Event name* `AssumeRoleWithWebIdentity`. You can see each pipeline run assuming the role.

## 🧠 Check yourself
1. Why are OIDC roles safer than an IAM user's access keys stored as GitHub secrets? List at least two reasons.
2. Explain `iam:PassRole` in one sentence. What could an attacker do if the deploy role had `iam:PassRole` on `*`?
3. `aws ecs wait services-stable` also succeeds after a circuit-breaker rollback. How does the script still catch a failed deploy?

## 💰 Cost
GitHub Actions is free for public repos. Each push adds one image to ECR; the lifecycle policy keeps the last 10.
