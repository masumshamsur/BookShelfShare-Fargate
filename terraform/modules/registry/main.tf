# Amazon ECR: a private Docker registry for the API image.
#
#   your laptop / GitHub Actions --docker push--> ECR --image pull--> ECS Fargate tasks
#
# Each image is tagged once (v1 for your first manual push, then the git commit SHA from CI)
# and that tag can never be overwritten. So "which code is running?" always has one answer.

resource "aws_ecr_repository" "api" {
  name = "${var.project}/api"

  # IMMUTABLE: pushing an existing tag again fails. No silent "latest" surprises,
  # and a rollback to an old SHA really gets the old code.
  image_tag_mutability = "IMMUTABLE"

  # Free basic scan for known vulnerabilities (CVEs) after every push.
  # Results: ECR console -> repository -> image -> Vulnerabilities.
  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  # Lab only: lets "terraform destroy" delete the repository even when it holds images.
  force_delete = true
}

# Storage costs $0.10/GB-month, so keep only the 10 newest images.
resource "aws_ecr_lifecycle_policy" "api" {
  repository = aws_ecr_repository.api.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep the last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
