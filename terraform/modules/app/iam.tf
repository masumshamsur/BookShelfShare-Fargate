# ─────────────────────────────────────────────────────────────────────────────
# IAM for the Fargate tasks. Read docs/iam-explained.md, Situations 1 and 2.
#
# ECS uses TWO roles per task. They are easy to mix up, so remember who wears each one:
#
#   1. Task EXECUTION role -> worn by ECS itself (the Fargate agent), BEFORE and AROUND
#      your container: pull the image from ECR, write logs to CloudWatch, read the DB
#      password from Secrets Manager and inject it as an environment variable.
#
#   2. Task role           -> worn by YOUR APP CODE inside the container. The AWS SDK
#      finds its temporary keys automatically. Here: sign S3 upload URLs for covers.
#
# Both trust the same service, ecs-tasks.amazonaws.com. What differs is who uses the keys.
# If the app is ever compromised, it holds only the task role: it cannot read the DB
# secret through AWS or pull other images.
# ─────────────────────────────────────────────────────────────────────────────

data "aws_region" "current" {}

# Trust policy shared by both roles: "ECS tasks may assume this role"

# This block writes the trust policy text: "only ECS tasks may assume this role". It doesn't create anything in AWS by itself. The policy only takes effect when a role uses it through assume_role_policy = ...json.
data "aws_iam_policy_document" "ecs_tasks_trust" {
  statement {
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["ecs-tasks.amazonaws.com"]
    }
  }
}

# ═════════════════════════ 1. Task EXECUTION role ═════════════════════════════
#This block creates the role (bookshelf-ecs-task-execution) and attaches the trust policy to it.
resource "aws_iam_role" "execution" {
  name               = "${var.project}-task-execution"
  description        = "Used by ECS to start BookShelfShare tasks: ECR pull, logs, secrets"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

# AWS offers a managed policy for this (AmazonECSTaskExecutionRolePolicy), but it allows
# pulling from ANY repository and writing to ANY log group. This one is scoped to ours.

#Define the actual permissions
#They're policy blocks. More exactly, data "aws_iam_policy_document" only writes the permission policy text. It isn't a role, and it doesn't create anything in AWS.
data "aws_iam_policy_document" "execution" {
  statement {
    sid       = "EcrLogin" # returns the registry login token; cannot be limited to one repo
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "PullOurImage"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:GetDownloadUrlForLayer",
      "ecr:BatchGetImage",
    ]
    resources = [var.ecr_repository_arn]
  }

  statement {
    sid       = "WriteContainerLogs" # the awslogs log driver
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents"]
    resources = ["${aws_cloudwatch_log_group.api.arn}:*"]
  }

  statement {
    sid       = "InjectDatabasePassword" # the "secrets" block of the task definition
    actions   = ["secretsmanager:GetSecretValue"]
    resources = [var.db_secret_arn]
  }
}

#This block gives the execution role its permissions: what ECS may do when it starts a task.
#Attach the permission policy to the IAM role
resource "aws_iam_role_policy" "execution" {
  name   = "start-tasks"
  role   = aws_iam_role.execution.id
  policy = data.aws_iam_policy_document.execution.json
}

#aws_iam_role creates the role, with its trust policy (who may use it).
#aws_iam_role_policy creates the permission policy and puts it inside that role (what it may do).
# ═════════════════════════════ 2. Task role ═══════════════════════════════════

resource "aws_iam_role" "task" {
  name               = "${var.project}-task"
  description        = "Used by the BookShelfShare API code running inside the container"
  assume_role_policy = data.aws_iam_policy_document.ecs_tasks_trust.json
}

data "aws_iam_policy_document" "task" {
  statement {
    sid       = "UploadBookCovers" # the API signs upload URLs; S3 checks THIS permission
    actions   = ["s3:PutObject"]
    resources = ["${var.web_bucket_arn}/covers/*"]
  }

  # ECS Exec ("aws ecs execute-command"): a shell inside a running container, the Fargate
  # version of Session Manager on EC2. The SSM agent that ECS adds to the task uses the
  # TASK role (not the execution role) to open its channels. No resource-level control exists.
  dynamic "statement" {
    for_each = var.enable_exec ? [1] : []

    content {
      sid = "EcsExecShell"
      actions = [
        "ssmmessages:CreateControlChannel",
        "ssmmessages:CreateDataChannel",
        "ssmmessages:OpenControlChannel",
        "ssmmessages:OpenDataChannel",
      ]
      resources = ["*"]
    }
  }
}

resource "aws_iam_role_policy" "task" {
  name   = "app-access"
  role   = aws_iam_role.task.id
  policy = data.aws_iam_policy_document.task.json
}
