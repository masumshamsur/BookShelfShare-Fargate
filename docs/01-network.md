# Phase 1: Network

## 🎯 Goal
A VPC across 2 Availability Zones with three layers of subnets (public, app, db), internet access through an Internet Gateway and a NAT Gateway, and the security-group chain that later locks each tier to the one in front of it.

The network is the **same as the EC2 version**. Only what runs in the app subnets changes: Fargate tasks instead of EC2 servers.

## 📂 Read first
- [`terraform/bootstrap/main.tf`](../terraform/bootstrap/main.tf): the state bucket
- [`terraform/main.tf`](../terraform/main.tf): read the top comment; only `module "network"` is active
- [`terraform/modules/network/main.tf`](../terraform/modules/network/main.tf): VPC, subnets, gateways, route tables
- [`terraform/modules/network/security-groups.tf`](../terraform/modules/network/security-groups.tf): the SG chain

## 🛠 Build

### 1. Create the state bucket (once)

```bash
cd terraform/bootstrap
```

```bash
terraform init && terraform apply
```

Type `yes`. Copy the `state_bucket_name` output.

### 2. Point the main project at it
Open [`terraform/versions.tf`](../terraform/versions.tf) and replace `bookshelf-ecs-tfstate-ACCOUNT_ID` with the bucket name you copied.

This is a **different** bucket from the EC2 version (`bookshelfshare-tfstate-…`), so the two labs never share or overwrite each other's state.

### 3. Create your variables file

```bash
cd .. && cp terraform.tfvars.example terraform.tfvars
```

Leave the defaults for now. You'll fill in `alert_email` and `github_repo` in later phases.

### 4. Plan and apply

```bash
terraform init
```

```bash
terraform plan
```

Read the plan. You should see **about 28 resources to add**: 1 VPC, 6 subnets, IGW, EIP, NAT, 3 route tables, 6 associations, 1 S3 endpoint, 3 security groups and 5 rules.

```bash
terraform apply
```

Takes about 3 minutes, mostly the NAT Gateway.

## ✅ Verify

**Console:** VPC → *Your VPCs* → `bookshelf-ecs-vpc` → **Resource map** tab. You should see 6 subnets, 3 route tables, the IGW and the NAT. Click the `db-rt` route table: it has only the `local` route, so the database can never reach the internet.

**CLI:**

```bash
aws ec2 describe-subnets --filters Name=vpc-id,Values=$(terraform output -raw vpc_id) --query 'Subnets[].[Tags[?Key==`Name`]|[0].Value,CidrBlock,AvailabilityZone]' --output table
```

Take a screenshot of the resource map for your README.

**Why the S3 gateway endpoint matters more now:** ECR stores image layers in S3. When a task pulls its image, most of the bytes come from S3 through this free endpoint instead of the paid NAT Gateway.

## 🔑 IAM moment
None yet, and that's a lesson in itself: **security groups are not IAM.** They decide which IP can connect to which port. IAM decides which identity can call which AWS API. See [iam-explained.md §5](iam-explained.md#5-what-is-not-iam-also-a-common-mix-up).

## 🧠 Check yourself
1. What makes a subnet "public"? (Hint: it's not a setting on the subnet. Look at the route tables.)
2. Why do the Fargate tasks need a NAT Gateway? (Hint: where does the image come from?) Why is there only one, and what breaks if AZ *a* fails?
3. `sg-db` only allows port 5432 **from `sg-app`**, not from an IP range. Why is that even more important with Fargate, where every task gets a new IP each time it starts?

## 💰 Cost
The NAT Gateway starts billing now (about $1.10/day). If you won't continue within a day, run `terraform destroy` and re-apply later. It only takes a few minutes.
