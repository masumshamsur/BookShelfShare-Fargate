# Phase 4: App tier (ECS Fargate)

## 🎯 Goal
Two (up to four) Fargate tasks in the private app subnets run the API container behind an Application Load Balancer. If a task dies, the ECS service starts a new one. ECS pulls the image, writes the logs and injects the DB password with the **task execution role**. Your code uploads covers with the **task role**. No servers, no keys.

## 📂 Read first
- [`terraform/modules/app/iam.tf`](../terraform/modules/app/iam.tf): **read every comment**. The two roles are IAM Situations 1 and 2.
- [`terraform/modules/app/ecs.tf`](../terraform/modules/app/ecs.tf): cluster, task definition (the recipe), service, auto scaling
- [`terraform/modules/app/alb.tf`](../terraform/modules/app/alb.tf): the load balancer, `target_type = "ip"` and the "secret header" lock

### EC2 version vs this one, in one table

| Job | EC2 version | Fargate version |
|---|---|---|
| What runs the code | Launch template + Auto Scaling Group | Task definition + ECS service |
| How code arrives | user-data downloads a zip from S3 | ECS pulls the image from ECR |
| Config + password | user-data writes an env file; app calls Secrets Manager | `environment` + `secrets` in the task definition |
| Logs | CloudWatch agent on the server | `awslogs` log driver, no agent |
| Shell access | Session Manager | ECS Exec |
| ALB targets | instance IDs | task IPs (`target_type = "ip"`) |
| Bad deploy | instance refresh (no auto rollback set up) | circuit breaker rolls back by itself |
| Scaling | ASG target tracking | Application Auto Scaling on the service |

## 🛠 Build

Phase 3 must be done: image `v1` is in ECR.

1. Uncomment `module "app"` in `main.tf`, and the PHASE 4 outputs in `outputs.tf`.
2. Run:

```bash
terraform init
```

```bash
terraform plan
```

Look for: 2 IAM roles + 2 policies, the log group, cluster, task definition, service, ALB, target group, listener, listener rule, and the auto scaling target + policy.

```bash
terraform apply
```

3. Wait **2–4 minutes**. Each task goes `PROVISIONING → PENDING → RUNNING`, runs the DB migration, then must pass 2 ALB health checks.

Watch it happen:

```bash
aws ecs describe-services --cluster bookshelf-ecs-cluster --services bookshelf-ecs-api --query 'services[0].{running:runningCount,desired:desiredCount,rollout:deployments[0].rolloutState,events:events[0:3].message}'
```

`rollout` should end as `COMPLETED`.

## ✅ Verify

**Target health:** EC2 → Target Groups → `bookshelf-ecs-api` → *Targets* tab. Two **IP addresses** (one in each app subnet), both **healthy**. Or:

```bash
aws elbv2 describe-target-health --target-group-arn $(aws elbv2 describe-target-groups --names bookshelf-ecs-api --query 'TargetGroups[0].TargetGroupArn' --output text) --query 'TargetHealthDescriptions[].[Target.Id,Target.AvailabilityZone,TargetHealth.State]' --output table
```

**Logs:** every line the app prints goes to CloudWatch through the `awslogs` driver:

```bash
aws logs tail "$(terraform output -raw log_group)" --since 10m
```

You should see `BookShelfShare API listening on port 3000` once per task.

**Try the ALB from your laptop:**

```bash
curl -m 5 http://$(terraform output -raw alb_dns_name)/api/health
```

It **times out**. That's correct: `sg-alb` only lets CloudFront's IP ranges in. Lock #1 works. (CloudFront arrives in Phase 5.)

**Console tour:** ECS → Clusters → `bookshelf-ecs-cluster` → *Services* → `bookshelf-ecs-api`:
- *Tasks* tab: 2 tasks, each in a different AZ
- *Deployments* tab: the circuit breaker is **on**, with rollback
- Click a task → *Configuration*: task role, execution role, private IP, and the image digest

## 🔑 IAM moment: Situations 1 and 2
Read [iam-explained.md §4, Situations 1 and 2](iam-explained.md#situation-1-ecs-starts-the-task-task-execution-role). Then open a shell **inside a running container** with ECS Exec (no SSH, no open port).

Get a task ID:

```bash
TASK=$(aws ecs list-tasks --cluster bookshelf-ecs-cluster --service-name bookshelf-ecs-api --query 'taskArns[0]' --output text) && echo "$TASK"
```

Open the shell (needs the Session Manager plugin from Phase 0):

```bash
aws ecs execute-command --cluster bookshelf-ecs-cluster --task "$TASK" --container api --interactive --command "/bin/sh"
```

Now, **inside the container**:

```bash
wget -qO- localhost:3000/api/health/db
```

**Who am I?** The AWS SDK gets the task role's temporary keys from a local endpoint that ECS provides. Print only the role name, not the keys:

```bash
node -e "fetch('http://169.254.170.2'+process.env.AWS_CONTAINER_CREDENTIALS_RELATIVE_URI).then(r=>r.json()).then(c=>console.log(c.RoleArn, 'expires', c.Expiration))"
```

You'll see `…:role/bookshelf-ecs-task`. **The container is wearing the task role.** Compare it with your laptop identity from Phase 0.

**Did ECS inject the password?** (Prints a message, not the password.)

```bash
printenv DB_USER && test -n "$DB_PASSWORD" && echo "DB_PASSWORD was injected by ECS"
```

The execution role read the secret, not your code. The task role has **no** Secrets Manager permission at all.

**Test the limits of the task role:**

```bash
node -e "const {S3Client,ListObjectsV2Command}=require('@aws-sdk/client-s3');new S3Client({}).send(new ListObjectsV2Command({Bucket:process.env.COVERS_BUCKET})).then(()=>console.log('allowed'),e=>console.log(e.name))"
```

❌ `AccessDenied`: the task role has no `s3:ListBucket`. Least privilege in action. The app only needs to *put* covers.

Type `exit` to leave. Notice that **ECS Exec itself works because of IAM**: the `EcsExecShell` statement (`ssmmessages:*`) is on the **task role**, because the small agent ECS adds to your task uses it.

## 🧠 Check yourself
1. Walk through what happens, in order, from "service wants 2 tasks" to "target is healthy". Which steps use the execution role, and which use the task role?
2. Why does the target group use `target_type = "ip"`? What would break with `"instance"`?
3. The circuit breaker is on. What exactly happens if you deploy an image whose app crashes on start?

## 💰 Cost
ALB about $0.60/day. 2 Fargate tasks (0.25 vCPU, 0.5 GB each) about $0.60/day. Fargate has no free tier.
