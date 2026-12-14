# IAM, explained plainly

> Read this once now, then again when a phase guide shows **🔑 IAM moment**.
> Each phase points back to one section here.

---

## 1. The one question

Every time anything talks to AWS (you, Terraform, ECS, your container, GitHub), AWS asks one question:

> **Is THIS principal allowed to do THIS action on THIS resource?**

That's all IAM is: the system that answers that question. If the answer is no, you get `AccessDenied`.

![IAM in one picture](iam/iam-basics.svg)

---

## 2. Five words you actually need

| Word | Plain meaning | In this project |
|---|---|---|
| **Principal** | *Who* is asking. A user, a role, an AWS service, or an outside identity like GitHub. | ECS, your container, GitHub Actions, CloudFront |
| **Policy** | A JSON document listing what is allowed or denied. On its own it does nothing until you attach it to something. | `app-access` policy in `modules/app/iam.tf` |
| **Role** | An identity with **no password and no permanent keys**. Someone trusted "puts it on" for a while and gets **temporary** keys. | `bookshelf-ecs-task-execution`, `bookshelf-ecs-task`, `bookshelf-ecs-github-deploy` |
| **Trust policy** | A policy attached to a role that says **who may put the role on**. | "ECS tasks may use this role", "only this GitHub repo may use this role" |
| **STS** | The AWS service that hands out the temporary keys when someone assumes a role. | used automatically by ECS and in GitHub Actions |

**The key idea:** a role is a **hotel key card**.
- The **trust policy** is the front-desk rule: *who may receive the card.*
- The **permission policy** is *which doors the card opens.*
- The card **expires** by itself, so it is much safer than a permanent badge (an IAM user's access keys).

### Policy vs role (the most common mix-up)
- A **policy** is a *list of rules* (a piece of paper).
- A **role** is an *identity* (a person-shaped slot) that you **attach** policies to.
- One role can have many policies. One policy can be attached to many roles.

### Three places a policy can live
| Policy type | Attached to | Answers | Has a `Principal` line? |
|---|---|---|---|
| **Identity-based** | a user or role | "What can **I** do?" | No: the WHO is whoever it's attached to |
| **Resource-based** | a resource (S3 bucket, secret, …) | "Who may touch **me**?" | Yes |
| **Trust policy** | a role (special resource-based policy) | "Who may **become** me?" | Yes |

And two flavours of identity-based policy:
- **AWS-managed**: written by AWS, reused by everyone (e.g. `AmazonECSTaskExecutionRolePolicy`). Convenient, often broader than you need.
- **Customer-managed or inline**: written by you, exactly scoped (e.g. the `start-tasks` policy on the execution role). Prefer this for your app's own permissions.

---

## 3. Reading a policy

![Reading a policy](iam/iam-policy-anatomy.svg)

Read every statement as one sentence:

> **Allow** `s3:PutObject` **on** `arn:aws:s3:::bookshelf-ecs-web-…/covers/*`

**How AWS decides:**
1. Everything starts **denied**.
2. If any matching statement says **Deny**, the answer is **deny**. Deny always wins.
3. Otherwise, if any matching statement says **Allow**, the answer is **allow**.

In Terraform you rarely write raw JSON. `data "aws_iam_policy_document"` blocks generate it:

```hcl
statement {
  actions   = ["s3:PutObject"]                     # Action
  resources = ["${var.web_bucket_arn}/covers/*"]   # Resource
}                                                  # Effect defaults to "Allow"
```

---

## 4. The four situations in this project

![Where BookShelfShare on Fargate needs IAM](iam/iam-bookshelf-ecs.svg)

### Two roles for one task (the big new idea)

On EC2 there was **one** role per server. Everything on the server (the boot script, the CloudWatch agent, the app) shared it.

On ECS, each task has **two** roles, because two different "people" need AWS access at two different moments:

![Task execution role vs task role](iam/iam-task-roles.svg)

| | **Task execution role** | **Task role** |
|---|---|---|
| Worn by | **ECS** (the Fargate agent) | **your app code** in the container |
| When | while starting the task, and for logs | the whole time the app runs |
| Does | pull the image from ECR, write logs, read the DB secret and inject it | sign S3 upload URLs for covers, ECS Exec shell |
| Your code can use its keys? | **No** | **Yes** (the AWS SDK finds them automatically) |
| In this project | `bookshelf-ecs-task-execution` | `bookshelf-ecs-task` |

**Hotel version:** the execution role is the **staff key** that lets housekeeping prepare the room (bring in your luggage, stock the minibar). The task role is the **guest key** you get once you're in. The guest key never opens the storeroom.

**Why split them?** If someone breaks into your app, they hold only the task role. They can upload covers. They **cannot** read the DB secret through AWS, pull other images or write fake logs.

**How to remember:** *"Does ECS need it to **start** my container? → execution role. Does my **code** call it? → task role."*

### Situation 1: ECS starts the task (task execution role)
**Phase 4.** **Need:** before your code runs, ECS must pull the image from ECR, set up the log stream, and fetch the DB password to inject as `DB_PASSWORD`.

**Why IAM:** those are AWS API calls made on your behalf, so ECS needs permission in **your** account, for **your** resources.

**How:**
1. Role `bookshelf-ecs-task-execution`, **trust policy**: `ecs-tasks.amazonaws.com` may assume it.
2. **Permission policy** (`start-tasks`): `ecr:GetAuthorizationToken` (must be `*`), pull actions on **our** repository only, `logs:CreateLogStream` / `PutLogEvents` on **our** log group only, `secretsmanager:GetSecretValue` on **the DB secret** only.
3. The task definition names it in `execution_role_arn`.

AWS's managed `AmazonECSTaskExecutionRolePolicy` would also work, but it allows pulling any image and writing any log group. We wrote a tighter one.

**Code:** [`terraform/modules/app/iam.tf`](../terraform/modules/app/iam.tf), section 1

### Situation 2: your code calls AWS (task role)
**Phase 4.** **Need:** the API signs short-lived S3 upload URLs for book covers.

**How:**
1. Role `bookshelf-ecs-task`, same trust policy (`ecs-tasks.amazonaws.com`).
2. **Permission policy** (`app-access`): `s3:PutObject` on `covers/*` only, plus `ssmmessages:*` so ECS Exec can open a shell.
3. The task definition names it in `task_role_arn`.
4. ECS serves the temporary keys at a local address inside the task (`169.254.170.2`). The AWS SDK finds them by itself. You never see them.

**Notice what is missing:** no Secrets Manager permission. The app never reads the secret itself. On EC2 it had to.

**Code:** [`terraform/modules/app/iam.tf`](../terraform/modules/app/iam.tf), section 2

### Situation 3: GitHub Actions deploys (Phase 7)
**Need:** the pipeline pushes a new image, registers a new task definition revision, updates the service, syncs the website and clears the CloudFront cache.

**Why IAM:** GitHub lives outside AWS. The old way was to create an IAM user and paste its access keys into GitHub secrets: permanent keys sitting in a third-party system.

**How (OIDC federation):**
1. AWS is told to trust tokens signed by GitHub (the **OIDC provider**, one per account).
2. Role `bookshelf-ecs-github-deploy` has a **trust policy**: only tokens for `repo:<you>/BookShelfShare-Fargate:ref:refs/heads/main` (newer repos send `repo:<you>@<id>/BookShelfShare-Fargate@<id>:ref:refs/heads/main`, so both forms are allowed).
3. On each run, GitHub gives the job a signed token. STS checks it against the trust policy and returns **1-hour keys**.
4. The **permission policy** allows exactly the deploy steps:
   - ECR: login token + push actions on **our** repository
   - ECS: `DescribeTaskDefinition`, `RegisterTaskDefinition`, and `UpdateService` / `DescribeServices` on **our** service
   - **`iam:PassRole`** on the two task roles, only to ECS
   - S3 sync and CloudFront invalidation, as before

#### What is `iam:PassRole`, and why is it needed?
A new task definition revision says *"ECS, run this with the execution role and the task role."* Giving a role to an AWS service like that is called **passing** the role.

AWS checks: *is the person who registers this task definition allowed to hand out these roles?* That's `iam:PassRole`.

**Why the check exists:** without it, anyone allowed to register task definitions could pass an **admin** role and run their own container with admin keys. That's a classic privilege escalation.

**Hotel version:** the front desk will program a guest card only for doors **you** are allowed to give away. You can't walk in and say "make me a master key".

So the deploy role may pass **exactly two roles**, and **only to `ecs-tasks.amazonaws.com`** (the `iam:PassedToService` condition). Remove one and the register step fails with `not authorized to perform: iam:PassRole`.

**Code:** [`terraform/modules/cicd/main.tf`](../terraform/modules/cicd/main.tf)

### Situation 4: CloudFront reads the private bucket (Phase 5)
**Need:** visitors get `index.html` and cover images, but the bucket must stay private.

**Why IAM:** S3 says no to everyone by default (and "Block Public Access" is on). Someone has to be explicitly let in.

**How (resource-based policy, no role):** the **bucket policy** says *"the CloudFront service may `s3:GetObject`, but only when the request comes from distribution X"* (`AWS:SourceArn` condition). CloudFront signs its requests (Origin Access Control) so S3 can check that.

**Code:** [`terraform/modules/edge/cloudfront.tf`](../terraform/modules/edge/cloudfront.tf)

---

## 5. What is NOT IAM (also a common mix-up)

| Question | Answered by |
|---|---|
| Can a task open a connection to RDS on port 5432? | **Security group** (network firewall) |
| May ECS call `secretsmanager:GetSecretValue` for the DB secret? | **IAM** (execution role) |
| May the app log in to PostgreSQL? | **PostgreSQL's own user/password** (the password just happens to be stored in Secrets Manager) |
| Can a task reach ECR to pull its image? | **Route table + NAT Gateway** (network) **and** the execution role (IAM). Both must say yes. |

When something fails, ask: *is this a network problem (timeout) or a permission problem (AccessDenied)?*
- **Timeout** usually means a security group, route table or NACL. For ECR: `CannotPullContainerError … i/o timeout`.
- **AccessDenied / not authorized** means IAM. For ECR: `CannotPullContainerError … AccessDenied`.

---

## 6. Try it yourself (best way to make it stick)

Do these in the phase where they appear. Breaking things on purpose is how IAM clicks.

| Experiment | Where | What you'll see |
|---|---|---|
| Run `aws sts get-caller-identity` on your laptop | Phase 0 | Your own identity: this is who Terraform acts as |
| Inside a container (ECS Exec), print the role ARN from the credentials endpoint | Phase 4 | `…:role/bookshelf-ecs-task`: the **task role**, not the execution role |
| Inside the container, list the web bucket | Phase 4 | `AccessDenied`: the task role has no `s3:ListBucket` |
| Open `https://<web-bucket>.s3.amazonaws.com/index.html` in a browser | Phase 5 | `AccessDenied`: only CloudFront is allowed by the bucket policy |
| Comment out `UploadBookCovers` (task role), `terraform apply`, upload a cover | Phase 5 | Upload fails with 403. Put it back and apply again. |
| Comment out `InjectDatabasePassword` (execution role), apply, stop one task | Phase 4 or later | The replacement task can't start: `ResourceInitializationError: unable to retrieve secret`. The other task keeps the site up. Put it back. |
| Remove the task role ARN from `HandTheTwoTaskRolesToEcs`, apply, re-run the pipeline | Phase 7 | `not authorized to perform: iam:PassRole`. Put it back. |
| In the IAM console, open the GitHub role → **Trust relationships** | Phase 7 | The repo + branch condition. Change the branch to `dev` and the deploy fails. |

---

## 7. Cheat sheet

- **Who am I right now?** `aws sts get-caller-identity`
- **Why was I denied?** The error message names the principal, the action and often the resource. Find which of the three is missing from the policy.
- **ECS task can't start?** Think *execution role* (pull, logs, secrets). **App gets AccessDenied while running?** Think *task role*.
- **"not authorized to perform iam:PassRole"?** The caller may not hand that role to the service. Add `iam:PassRole` on that exact role ARN, with an `iam:PassedToService` condition.
- **Check a policy before applying it:** IAM console → Policies → *Policy simulator*, or IAM Access Analyzer's policy validation.
- **People** sign in as themselves. **Code on AWS** uses roles. **Things outside AWS** use OIDC roles. **Long-lived access keys** are a last resort.
- Start with **no permissions** and add exactly what the error tells you is missing, scoped to exact ARNs.
