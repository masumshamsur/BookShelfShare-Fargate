# ─────────────────────────────────────────────────────────────────────────────
# IAM for GitHub Actions. Read docs/iam-explained.md, section "Situation 3".
#
# GitHub is OUTSIDE AWS, so it cannot "be" an EC2 instance or an IAM user.
# Instead: GitHub gives each workflow run a signed token (OIDC). AWS checks the
# token against the trust policy below and hands back temporary credentials
# that expire after an hour. No access keys are stored in GitHub.
# ─────────────────────────────────────────────────────────────────────────────

# The OIDC provider tells AWS "trust tokens signed by GitHub". Only one per account,
# so reuse the existing one unless create_oidc_provider = true.
resource "aws_iam_openid_connect_provider" "github" {
  count          = var.create_oidc_provider ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

data "aws_iam_openid_connect_provider" "github" {
  count = var.create_oidc_provider ? 0 : 1
  url   = "https://token.actions.githubusercontent.com"
}

locals {
  oidc_provider_arn = var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : data.aws_iam_openid_connect_provider.github[0].arn
}

# 1. Trust policy: only workflow runs from YOUR repo's main branch may assume the role.
data "aws_iam_policy_document" "github_trust" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [local.oidc_provider_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      # GitHub sends the repo in one of two formats, so both are allowed:
      #   classic:   repo:owner/name:ref:refs/heads/main
      #   immutable: repo:owner@<owner-id>/name@<repo-id>:ref:refs/heads/main
      #   (newer repos; the IDs stay the same even if the repo is renamed)
      # Either way: only this repo's main branch.
      values = [
        "repo:${var.github_repo}:ref:refs/heads/main",
        "repo:${split("/", var.github_repo)[0]}@*/${split("/", var.github_repo)[1]}@*:ref:refs/heads/main",
      ]
    }
  }
}

resource "aws_iam_role" "github_deploy" {
  name               = "${var.project}-github-deploy"
  description        = "Assumed by GitHub Actions to deploy BookShelfShare (ECS Fargate)"
  assume_role_policy = data.aws_iam_policy_document.github_trust.json
}

# 2. Permission policy: exactly what the deploy pipeline does, nothing more.
#    Pipeline: push image to ECR -> register new task definition -> update ECS service
#              -> wait until stable -> sync frontend to S3 -> clear CloudFront cache
data "aws_iam_policy_document" "github_deploy" {
  # ---------- ECR: push the image ----------
  statement {
    sid       = "EcrLogin" # "docker login" token; this action has no resource-level control
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }

  statement {
    sid = "PushImage"
    actions = [
      "ecr:BatchCheckLayerAvailability",
      "ecr:InitiateLayerUpload",
      "ecr:UploadLayerPart",
      "ecr:CompleteLayerUpload",
      "ecr:PutImage",
      "ecr:BatchGetImage",
      "ecr:DescribeImages", # "is this commit already pushed?" (tags are immutable)
    ]
    resources = [var.ecr_repository_arn]
  }

  # ---------- ECS: roll out the new image ----------
  statement {
    sid = "NewTaskDefinitionRevision" # these two only work on resource "*"
    actions = [
      "ecs:DescribeTaskDefinition",
      "ecs:RegisterTaskDefinition",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "RollOutService"
    actions   = ["ecs:UpdateService", "ecs:DescribeServices"]
    resources = [var.ecs_service_arn]
  }

  # The new task definition revision says "run with the execution role and the task role".
  # Handing a role to an AWS service is called "passing" it, and needs iam:PassRole.
  # Without this check, anyone allowed to register task definitions could hand ECS
  # an admin role and run their own code with it. So: only these two roles, only to ECS.
  statement {
    sid       = "HandTheTwoTaskRolesToEcs"
    actions   = ["iam:PassRole"]
    resources = [var.execution_role_arn, var.task_role_arn]

    condition {
      test     = "StringEquals"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }

  # ---------- Frontend: S3 + CloudFront ----------
  statement {
    sid       = "SyncFrontendList"
    actions   = ["s3:ListBucket"]
    resources = [var.web_bucket_arn]
  }

  statement {
    sid       = "SyncFrontendFiles"
    actions   = ["s3:PutObject", "s3:DeleteObject"]
    resources = ["${var.web_bucket_arn}/*"]
  }

  statement {
    sid       = "ClearCdnCache"
    actions   = ["cloudfront:CreateInvalidation"]
    resources = [var.distribution_arn]
  }
}

resource "aws_iam_role_policy" "github_deploy" {
  name   = "deploy"
  role   = aws_iam_role.github_deploy.id
  policy = data.aws_iam_policy_document.github_deploy.json
}
