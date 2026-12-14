# Phase 8: Test, show off, tear down

## 🎯 Goal
Prove the architecture does what the diagram claims (it heals itself, scales, rolls back a bad deploy and survives a database failover), capture evidence for your README, then delete everything so it stops costing money.

Run the commands from the `terraform/` folder.

## 1. Self-healing demo (5 min)
List the running tasks:

```bash
aws ecs list-tasks --cluster bookshelf-ecs-cluster --service-name bookshelf-ecs-api --query 'taskArns' --output table
```

Stop one (paste an ARN from the table):

```bash
aws ecs stop-task --cluster bookshelf-ecs-cluster --task <task-arn> --reason "Self-healing demo"
```

Keep refreshing the website. It stays up: the ALB stops sending traffic to the stopping task. Within about a minute the service starts a replacement. That's faster than EC2, because there is no server to boot. Screenshot the service's **Events** tab.

## 2. Scaling demo (10 min)
Install a load generator and hit the API for 5 minutes:

```bash
brew install hey
```

```bash
hey -z 5m -c 50 "$(terraform output -raw site_url)/api/books"
```

Watch the dashboard and the service's *Tasks* tab. If average CPU stays above 50%, the target-tracking policy adds tasks (up to 4). To see it happen faster, lower `target_value` in [`ecs.tf`](../terraform/modules/app/ecs.tf) to `20` just for the demo. Note: WAF rate limiting will block a single IP doing this. Set `enable_waf = false` for the test, or expect 403s, which is also a nice demo.

## 3. Bad-deploy demo: the circuit breaker (10 min)
Deploy an image tag that doesn't exist, exactly like a broken release:

```bash
../scripts/deploy-service.sh bookshelf-ecs-cluster bookshelf-ecs-api bookshelf-ecs-api "$(terraform output -raw ecr_repository_url):does-not-exist"
```

What you'll see:
1. New tasks fail with `CannotPullContainerError`. The old tasks keep serving: the site stays up.
2. After a few failed tasks, the **circuit breaker** marks the deployment *Failed* and rolls back to the last working revision.
3. The script waits, notices the rollback and exits with `Deployment failed: ECS rolled back to …`.

Screenshot the *Deployments* tab and the service *Events*. This is a great interview story: "a bad release could not take the site down".

## 4. Database failover demo (30 min, costs extra while on)
1. Set `db_multi_az = true` in `terraform.tfvars`, then run:

```bash
terraform apply
```

This takes about 15 minutes. The standby is created in the other AZ.

2. Force a failover:

```bash
aws rds reboot-db-instance --db-instance-identifier bookshelf-ecs-db --force-failover
```

3. Refresh the site. API calls fail for about 1–2 minutes, then recover on their own: the DB's DNS name now points to the old standby. Check RDS → *Logs & events* for the failover event.
4. Set `db_multi_az = false` again and apply, unless you're about to destroy.

## 5. Evidence for your README
Collect these into `docs/screenshots/`:
- [ ] VPC resource map (Phase 1)
- [ ] ECR repository with images tagged `v1` and commit SHAs, and a scan result
- [ ] ECS service with 2 running tasks in different AZs
- [ ] Target group with 2 healthy **IP** targets
- [ ] The website with a few books and covers
- [ ] CloudWatch dashboard with traffic
- [ ] Alarm email
- [ ] Green GitHub Actions run
- [ ] Circuit breaker rollback (Deployments tab)
- [ ] `AccessDenied` from inside the container (ECS Exec) when listing the bucket

Then fill in the "What I learned" section of the [root README](../README.md).

## 6. Tear down
From `terraform/`:

```bash
terraform destroy
```

This takes about 15 minutes; CloudFront is the slow part. The ECR repository is deleted together with its images (`force_delete = true`). Then, only if you're completely done with the project, delete the state bucket too:

```bash
cd bootstrap && terraform destroy
```

**Double-check nothing is left billing:**
- ECS: no `bookshelf-ecs-cluster`, no running tasks
- VPC console: no `bookshelf-ecs-vpc`, and no Elastic IPs under *Elastic IPs*
- RDS: no instances (and no manual snapshots)
- ECR: no `bookshelf-ecs/api` repository
- Billing → *Bills*: check again tomorrow

**To bring it all back later:** the new ECR repository starts empty, so keep the Phase 3 → Phase 4 order. With all modules uncommented:

```bash
terraform apply -target=module.registry
```

```bash
../scripts/push-image.sh "$(terraform output -raw ecr_repository_url)" v1
```

```bash
terraform apply
```

(`-target` is for exactly this kind of one-off ordering. Don't make it a habit.)
