# Phase 5: Edge + frontend

## 🎯 Goal
The website is live on a `https://xxxx.cloudfront.net` address. CloudFront serves the frontend and book covers from the private S3 bucket, forwards `/api/*` to the ALB, and WAF filters bad traffic in front of it all.

## 📂 Read first
- [`terraform/modules/edge/cloudfront.tf`](../terraform/modules/edge/cloudfront.tf): two origins, path routing, and the **bucket policy** (IAM Situation 4)
- [`terraform/modules/edge/waf.tf`](../terraform/modules/edge/waf.tf): managed rules + rate limit
- [`scripts/deploy-frontend.sh`](../scripts/deploy-frontend.sh)

## 🛠 Build

1. Uncomment `module "edge"` in `main.tf` and the PHASE 5 outputs in `outputs.tf`.
2. Run:

```bash
terraform init && terraform plan
```

```bash
terraform apply
```

CloudFront takes **5–15 minutes** to deploy worldwide.

3. Upload the website:

```bash
../scripts/deploy-frontend.sh "$(terraform output -raw web_bucket)" "$(terraform output -raw cloudfront_distribution_id)"
```

4. Open the site:

```bash
open "$(terraform output -raw site_url)"
```

## ✅ Verify
- [ ] The page loads over **https**
- [ ] Share a book **with a cover photo**. The image appears, served from `/covers/...` through CloudFront.
- [ ] Request to borrow it
- [ ] Refresh a few times and watch the footer: *Served by ip-10-0-11-…* / *ip-10-0-12-…*. That's each Fargate task's own hostname: the ALB is spreading requests across the tasks in both AZs.
- [ ] API through CloudFront:

```bash
curl -s "$(terraform output -raw site_url)/api/health"
```

- [ ] WAF: WAF & Shield console → Web ACLs (choose **Global (CloudFront)**) → `bookshelf-ecs-web-acl` → *Traffic overview*

**Optional rate-limit test** (the limit is 300 requests per 5 minutes per IP; blocking can take a minute to start):

```bash
URL="$(terraform output -raw site_url)/api/health"; for i in $(seq 1 400); do curl -s -o /dev/null -w "%{http_code}\n" "$URL"; done | sort | uniq -c
```

You should see a mix of `200` and `403`.

## 🔑 IAM moment: Situation 4
Read [iam-explained.md §4, Situation 4](iam-explained.md#situation-4-cloudfront-reads-the-private-bucket-phase-5). Then try to bypass CloudFront and open the bucket directly:

```bash
curl -s "https://$(terraform output -raw web_bucket).s3.amazonaws.com/index.html"
```

You get `AccessDenied`. The **bucket policy** (a resource-based policy) only lets in `cloudfront.amazonaws.com`, and only for *your* distribution. Find it in the console: S3 → web bucket → *Permissions* → *Bucket policy*.

**Experiment:** in [`modules/app/iam.tf`](../terraform/modules/app/iam.tf), comment out the `UploadBookCovers` statement of the **task role**, `terraform apply`, and try to share a book with a cover. It fails with 403, because a presigned URL only carries the signer's permissions. No redeploy is needed: IAM checks the policy on every request, so running tasks feel the change within a minute. Uncomment it and apply again.

## Optional: custom domain
If you own a domain with a Route 53 hosted zone, set these in `terraform.tfvars`, then run `terraform apply`:

```hcl
domain_name      = "books.example.com"
hosted_zone_name = "example.com"
```

Terraform requests a free ACM certificate, validates it through DNS and points the domain at CloudFront.

## ⚠️ Honest limitation (good interview talking point)
CloudFront → ALB traffic is **HTTP** inside AWS's network, protected by the security group and the secret header. In production you'd put an ACM certificate on the ALB (this needs a custom domain) and set `origin_protocol_policy = "https-only"`.

## 🧠 Check yourself
1. Why is the `/api/*` behaviour set to *CachingDisabled* while everything else is cached?
2. Why do cover uploads go **straight from the browser to S3** instead of through the API tasks? (Hint: each task only has 0.5 GB of memory.)
3. What is the difference between the old *Origin Access Identity* and *Origin Access Control*? (Look it up: OAC is the current recommendation.)

## 💰 Cost
CloudFront is pennies at this traffic. WAF is about $0.20/day. Set `enable_waf = false` in `terraform.tfvars` if you want to skip it.
