# Phase 3: Container registry (S3 + ECR + first image)

## 🎯 Goal
A private ECR repository holds image `v1` of the API, built for the CPU type Fargate runs. The S3 web bucket for the frontend and book covers exists too.

**Why now, before the service?** An ECS service starts tasks the moment it is created. If the image isn't in ECR yet, every task fails with `CannotPullContainerError` and the circuit breaker gives up. So: **registry → push → service (Phase 4).**

## 📂 Read first
- [`terraform/modules/registry/main.tf`](../terraform/modules/registry/main.tf): immutable tags, scan on push, lifecycle policy
- [`terraform/modules/storage/main.tf`](../terraform/modules/storage/main.tf): the web bucket
- [`scripts/push-image.sh`](../scripts/push-image.sh): ECR login, `buildx --platform`, push

## 🛠 Build

### 1. Bucket + repository
1. In [`terraform/main.tf`](../terraform/main.tf), uncomment the **PHASE 3** blocks: `module "storage"` **and** `module "registry"`.
2. In [`terraform/outputs.tf`](../terraform/outputs.tf), uncomment the **PHASE 3** outputs.
3. Run:

```bash
terraform init
```

```bash
terraform plan
```

You should see the bucket (plus its public access block and CORS rule), the ECR repository and its lifecycle policy.

```bash
terraform apply
```

### 2. Build and push image `v1`
From the `terraform/` folder:

```bash
../scripts/push-image.sh "$(terraform output -raw ecr_repository_url)" v1
```

The script does three things:
1. `aws ecr get-login-password | docker login …`: a 12-hour registry password made from **your** AWS identity.
2. `docker buildx build --platform linux/amd64 …`: builds an **Intel** image, even on an Apple Silicon Mac.
3. `--push`: uploads it as `<repo>:v1`.

`v1` matches `image_tag = "v1"` in `terraform.tfvars`. Phase 4 starts the service with that tag.

> **Apple Silicon note:** without `--platform linux/amd64` your Mac builds an ARM64 image. Fargate (X86_64) would fail to start it with `exec format error`. Want ARM64 instead? It's ~20% cheaper: set `cpu_architecture = "ARM64"` in `terraform.tfvars` and push with `../scripts/push-image.sh <repo-url> v1 linux/arm64`. GitHub's standard runners are x86, so Phase 7 would then need an ARM runner. This lab keeps X86_64.

## ✅ Verify

**CLI:** the image is there:

```bash
aws ecr describe-images --repository-name bookshelf-ecs/api --query 'imageDetails[].[imageTags[0],imageSizeInBytes,imagePushedAt]' --output table
```

**Scan result** (takes a minute after the push):

```bash
aws ecr describe-image-scan-findings --repository-name bookshelf-ecs/api --image-id imageTag=v1 --query 'imageScanFindings.findingSeverityCounts'
```

`null` or a small count of LOW/MEDIUM is normal for a Node base image.

**Immutable tags:** try pushing `v1` again:

```bash
../scripts/push-image.sh "$(terraform output -raw ecr_repository_url)" v1
```

It fails with `tag invalid: The image tag 'v1' already exists … cannot be overwritten because the repository is immutable`. That's the point: one tag, one image, forever.

**Console:** ECR → Private repositories → `bookshelf-ecs/api` → image `v1`. Click it: see the digest, the size and the *Vulnerabilities* tab.

## 🔑 IAM moment
You just pushed to a private registry **without a registry password**. The `docker login` password came from `aws ecr get-login-password`, which needs `ecr:GetAuthorizationToken`. Your admin identity has it.

In Phase 4, ECS pulls this image with the **task execution role**. In Phase 7, GitHub Actions pushes with its **deploy role**. Same registry, three different identities, each with only the ECR actions it needs. See [iam-explained.md §4](iam-explained.md#4-the-four-situations-in-this-project).

## 🧠 Check yourself
1. Why are immutable tags safer than pushing `latest` every time? What could go wrong with `latest` during a rollback?
2. The lifecycle policy keeps only 10 images. What is the trade-off?
3. Why does ECR need `docker login` at all, if the repository is in your own account?

## 💰 Cost
ECR storage is $0.10/GB-month. One image is about 60 MB, so 10 images cost under $0.10/month. The S3 bucket is empty for now.
