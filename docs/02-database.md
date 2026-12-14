# Phase 2: Database (data tier)

## 🎯 Goal
A PostgreSQL database in the isolated DB subnets that only the app tier can reach. Its master password is generated and stored by RDS in Secrets Manager, so no human ever types or sees it. Later, ECS hands it to each container at start-up.

## 📂 Read first
- [`terraform/modules/database/main.tf`](../terraform/modules/database/main.tf): look for `manage_master_user_password` and `publicly_accessible`

## 🛠 Build

1. In [`terraform/main.tf`](../terraform/main.tf), uncomment the **PHASE 2** `module "database"` block (select the lines, press `Cmd + /`).
2. In [`terraform/outputs.tf`](../terraform/outputs.tf), uncomment the **PHASE 2** outputs.
3. Run:

```bash
terraform init
```

`init` is needed because a new module appeared.

```bash
terraform plan
```

You should see 2 resources: a DB subnet group and the DB instance.

```bash
terraform apply
```

This takes **about 8–12 minutes**. A good time to read [iam-explained.md §3](iam-explained.md#3-reading-a-policy).

## ✅ Verify

**Console:** RDS → Databases → `bookshelf-ecs-db`:
- Status **Available**, *Publicly accessible: No*
- *Connectivity & security* tab: VPC security group `bookshelf-ecs-db`, subnets are the two `db` subnets

**Console:** Secrets Manager → you'll see a secret named like `rds!db-xxxxxxxx`. RDS created it, and it holds `username` and `password`.

**CLI:**

```bash
terraform output db_endpoint
```

Try to connect from your laptop? **You can't, and that's the point.** The DB has no public IP, its subnets have no internet route, and `sg-db` only accepts the app tier.

## 🔑 IAM moment
The password lives in Secrets Manager, and Secrets Manager is protected by IAM. In Phase 4 the **task execution role** gets exactly one permission for it: `secretsmanager:GetSecretValue` on **this secret's ARN only**. ECS uses it to read the password and inject it into the container as `DB_PASSWORD`. Your app code never calls Secrets Manager.

That's the bridge between "network can reach the DB" (security group) and "app knows the password" (IAM + Secrets Manager). See [iam-explained.md §5](iam-explained.md#5-what-is-not-iam-also-a-common-mix-up).

## 🧠 Check yourself
1. Why is the database in a *different* subnet layer from the Fargate tasks instead of the same private subnets?
2. What is the difference between Multi-AZ (`db_multi_az = true`) and a read replica?
3. Why is `manage_master_user_password = true` better than putting `password = "..."` in Terraform? (Hint: where would the password end up?)

## 💰 Cost
RDS db.t4g.micro is about $0.40/day (single-AZ). Leave `db_multi_az = false` until the failover demo in Phase 8.
