# Troubleshooting

Start by asking: **timeout or AccessDenied?** A timeout usually means network (security group, route table). AccessDenied usually means IAM.

For ECS, the best clue is almost always the **stopped reason** of a task: ECS console → service → *Tasks* → filter **Stopped** → click a task → *Stopped reason*. Or:

```bash
aws ecs describe-tasks --cluster bookshelf-ecs-cluster --tasks $(aws ecs list-tasks --cluster bookshelf-ecs-cluster --desired-status STOPPED --query 'taskArns[0]' --output text) --query 'tasks[0].[stoppedReason,containers[0].reason]'
```

## Terraform

| Symptom | Likely cause | Fix |
|---|---|---|
| `terraform init`: *bucket does not exist* | `versions.tf` still says `ACCOUNT_ID` | Paste the bucket name from the bootstrap output |
| `terraform plan`: *Reference to undeclared module* | You uncommented an output before its module | Uncomment the module block in `main.tf` too |
| `terraform plan`: *Module not installed* | New module appeared | Run `terraform init` |
| Apply fails: *Unable to assume the service linked role* | Brand-new account: ECS creates its service-linked role on first use, a little too late | Run `terraform apply` again |
| You changed the task definition in Terraform, but running tasks don't change | The service ignores `task_definition` (so CI deploys aren't undone) | Run the pipeline (*Actions* → *Run workflow*) or `deploy-service.sh` with the current image: both start from the newest revision |

## Image and ECR

| Symptom | Likely cause | Fix |
|---|---|---|
| `push-image.sh`: *no basic auth credentials* / *403* | ECR login expired (12 h) or wrong region | Re-run the script; it logs in first |
| Push fails: *tag … already exists … immutable* | Tags can be pushed only once | Use a new tag (`v2`, or the commit SHA) |
| Task stopped: `CannotPullContainerError: … not found` | Image tag isn't in ECR (Phase 4 before Phase 3, or a typo in `image_tag`) | Push it: `../scripts/push-image.sh "$(terraform output -raw ecr_repository_url)" v1`. The service retries on its own; or run `aws ecs update-service --cluster bookshelf-ecs-cluster --service bookshelf-ecs-api --force-new-deployment` |
| Task stopped: `CannotPullContainerError: … i/o timeout` | Tasks can't reach ECR | NAT Gateway and the app route table (`0.0.0.0/0 → nat`); `sg-app` must allow outbound |
| Task stopped: `CannotPullContainerError: … AccessDenied` | Execution role can't pull | Check `PullOurImage` and `EcrLogin` in `modules/app/iam.tf` |
| Container log: `exec format error` | Image built for ARM64 (Apple Silicon) but the task runs X86_64 | Rebuild with `--platform linux/amd64` (the script's default) and push a **new** tag |
| Build on Mac is very slow | Emulating x86 on Apple Silicon | Normal. Or switch the lab to `cpu_architecture = "ARM64"` and build `linux/arm64` |

## Tasks and the service

| Symptom | Likely cause | Fix |
|---|---|---|
| Task stopped: `ResourceInitializationError: unable to retrieve secret` | Execution role lacks `secretsmanager:GetSecretValue`, or the secret ARN changed | Check `InjectDatabasePassword` in `modules/app/iam.tf`; `terraform apply` |
| Task stopped: `ResourceInitializationError: failed to validate logger args` / log stream error | Execution role can't write to the log group | Check `WriteContainerLogs` |
| Container log: `database not ready … timeout` | `sg-db` doesn't allow `sg-app`, or the DB is still creating | Check RDS status; check the `db_from_app` rule |
| Container log: `password authentication failed` / `database password rejected` | RDS rotated the password; this task started before the rotation | Nothing: the app exits and ECS starts a task with the new password. Or force a new deployment |
| Container log: `no pg_hba.conf entry … no encryption` | SSL is off | `DB_SSL` must not be `false` on AWS (only in Compose) |
| Targets stay **unhealthy**, tasks keep restarting | App crashes on start, or health check fails | Read the logs: `aws logs tail /ecs/bookshelf-ecs/api --since 15m` |
| Deployment *Failed*, rolled back | Circuit breaker: new tasks kept failing | Look at the stopped reason of the new tasks, fix, deploy again |
| `execute-command`: *SessionManagerPlugin is not found* | Plugin missing on your laptop | `brew install --cask session-manager-plugin` |
| `execute-command`: *TargetNotConnectedException* | Task started before exec was enabled, or task role lacks `ssmmessages:*` | Check `EcsExecShell`; then force a new deployment and use a new task |
| Pipeline: `Deployment failed: ECS rolled back to …` | The new image doesn't start or isn't healthy | Same as above. The old version keeps running |

## Edge, uploads, alerts, CI/CD

| Symptom | Likely cause | Fix |
|---|---|---|
| `curl` to the ALB times out | Expected: `sg-alb` only allows CloudFront | Test through the CloudFront URL instead |
| CloudFront `/api/*` returns **403 "Forbidden"** (plain text) | Request reached the ALB without the secret header | Re-apply so CloudFront and the ALB rule share the same `origin_secret` |
| CloudFront returns **403 AccessDenied (XML)** for the page | Bucket policy missing, or `index.html` not uploaded | Run `deploy-frontend.sh`; check S3 → Permissions → Bucket policy |
| CloudFront **502/504** on `/api/*` | No healthy targets | See "Targets stay unhealthy" above |
| Old page still showing after deploy | CloudFront cache | `deploy-frontend.sh` invalidates `/*`; wait a minute or hard-refresh |
| Cover upload fails: **CORS error** in browser console | Bucket CORS missing | Check `aws_s3_bucket_cors_configuration.web` was applied |
| Cover upload fails: **403** | Task role lacks `s3:PutObject` on `covers/*`, or the presigned URL expired (5 min) | Check `UploadBookCovers` in `modules/app/iam.tf` |
| Requests get **403** from WAF | Rate limit (300/5 min per IP) or a managed rule matched | WAF console → Web ACL → *Sampled requests* shows which rule |
| No alarm emails | Subscription not confirmed | Confirm the email, or check SNS → Subscriptions status |
| GitHub: `Not authorized to perform sts:AssumeRoleWithWebIdentity` | Repo/branch doesn't match the trust policy, or wrong `AWS_ROLE_ARN` | Check `github_repo` in tfvars (exact `owner/name`, case-sensitive). To see what GitHub sends: `gh api repos/<owner>/<repo>/actions/oidc/customization/sub` (`use_immutable_subject: true` means the `owner@id/name@id` form) |
| GitHub: `Could not load credentials` | Workflow is missing `id-token: write` | Keep the `permissions:` block in `deploy.yml` |
| GitHub: `not authorized to perform: iam:PassRole` | The deploy role may not hand one of the task roles to ECS | Check `HandTheTwoTaskRolesToEcs` in `modules/cicd/main.tf` lists both role ARNs |
| GitHub: `not authorized to perform: ecr:…` | ECR push permissions, or the wrong `ECR_REPOSITORY_URL` variable | Compare the variable with `terraform output ecr_repository_url` |
| GitHub: *No OpenIDConnect provider found* during apply | Provider doesn't exist (maybe the EC2 lab's was destroyed) | Set `create_github_oidc_provider = true`, apply |
| `terraform destroy` hangs on CloudFront | Normal: disabling takes 5–15 min | Wait |
| Tasks fail after re-creating everything | The new ECR repository is empty | Follow "To bring it all back later" in [Phase 8](08-test-and-teardown.md#6-tear-down) |
