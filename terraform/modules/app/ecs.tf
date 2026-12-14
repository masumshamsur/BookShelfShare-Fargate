# ECS on Fargate: AWS runs the containers, you never see or patch a server.
#
#   cluster          -> a named group of services (no machines in it with Fargate)
#   task definition  -> the recipe: image, CPU/memory, env vars, secrets, logs, roles
#   service          -> "always keep N copies of this recipe running behind the ALB"
#
# The EC2 version needed a launch template, user-data script and Auto Scaling Group
# for the same job.

resource "aws_cloudwatch_log_group" "api" {
  name              = "/ecs/${var.project}/api"
  retention_in_days = 7
}

resource "aws_ecs_cluster" "this" {
  name = "${var.project}-cluster"

  # Container Insights: per-task CPU, memory and network metrics (ECS/ContainerInsights).
  setting {
    name  = "containerInsights"
    value = var.enable_container_insights ? "enabled" : "disabled"
  }
}

# ---------- Task definition: the recipe ----------

resource "aws_ecs_task_definition" "api" {
  family                   = "${var.project}-api"
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc" # each task gets its own ENI + private IP (required on Fargate)
  cpu                      = var.task_cpu
  memory                   = var.task_memory

  execution_role_arn = aws_iam_role.execution.arn # used by ECS: pull, logs, secrets
  task_role_arn      = aws_iam_role.task.arn      # used by the app: S3 covers

  # Say exactly which CPU the image is built for. An image built on an Apple Silicon Mac
  # without --platform linux/amd64 fails here with "exec format error".
  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = var.cpu_architecture
  }

  container_definitions = jsonencode([{
    name      = "api"
    image     = "${var.ecr_repository_url}:${var.image_tag}"
    essential = true

    portMappings = [{ containerPort = 3000, protocol = "tcp" }]

    # Plain settings: fine to see in the console
    environment = [
      { name = "PORT", value = "3000" },
      { name = "AWS_REGION", value = data.aws_region.current.region },
      { name = "DB_HOST", value = var.db_host },
      { name = "DB_NAME", value = var.db_name },
      { name = "DB_CA_PATH", value = "/app/rds-ca.pem" }, # baked into the image (Dockerfile)
      { name = "COVERS_BUCKET", value = var.web_bucket_name },
    ]

    # Secrets: ECS reads them from Secrets Manager (execution role) when the task starts
    # and sets them as environment variables. Only the ARN is stored here, never the value.
    # "<secret-arn>:password::" means: the "password" key of that JSON secret.
    secrets = [
      { name = "DB_USER", valueFrom = "${var.db_secret_arn}:username::" },
      { name = "DB_PASSWORD", valueFrom = "${var.db_secret_arn}:password::" },
    ]

    # stdout/stderr -> CloudWatch Logs, one stream per task
    logConfiguration = {
      logDriver = "awslogs"
      options = {
        awslogs-group         = aws_cloudwatch_log_group.api.name
        awslogs-region        = data.aws_region.current.region
        awslogs-stream-prefix = "api"
      }
    }

    # Container-level check (ECS ignores the Dockerfile HEALTHCHECK). Busybox wget is in
    # the alpine image. The ALB runs its own check against the same endpoint.
    healthCheck = {
      command     = ["CMD-SHELL", "wget -qO- http://localhost:3000/api/health || exit 1"]
      interval    = 15
      timeout     = 5
      retries     = 3
      startPeriod = 30
    }
  }])
}

# ---------- Service: keep N tasks running ----------

resource "aws_ecs_service" "api" {
  name            = "${var.project}-api"
  cluster         = aws_ecs_cluster.this.id
  task_definition = aws_ecs_task_definition.api.arn
  desired_count   = var.service_desired

  # Regular Fargate capacity. (FARGATE_SPOT is cheaper but can be stopped with 2 minutes' notice.)
  launch_type = "FARGATE"

  # Tasks live in the private app subnets, spread across both AZs, with no public IP.
  # They reach ECR, CloudWatch and Secrets Manager through the NAT Gateway.
  network_configuration {
    subnets          = var.app_subnet_ids
    security_groups  = [var.app_sg_id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.api.arn
    container_name   = "api"
    container_port   = 3000
  }

  # Ignore ALB health checks for the first 60 s while Node starts and runs migrations.
  health_check_grace_period_seconds = 60

  # Rolling deployment: start new tasks first (up to 200%), never drop below 100% healthy.
  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200

  # If new tasks keep failing to start or failing health checks, stop the deployment
  # and roll back to the last working task definition automatically.
  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  enable_execute_command = var.enable_exec # "aws ecs execute-command" shell, see iam.tf
  propagate_tags         = "SERVICE"

  # The listener rule must exist before ECS registers tasks with the target group.
  depends_on = [aws_lb_listener_rule.from_cloudfront]

  lifecycle {
    # task_definition: after Phase 7, GitHub Actions registers new revisions with new
    #   image tags. Without this, the next "terraform apply" would roll back to var.image_tag.
    # desired_count: the auto scaling policy below owns this number.
    ignore_changes = [task_definition, desired_count]
  }
}

# ---------- Service auto scaling: 2 to 4 tasks on CPU ----------

resource "aws_appautoscaling_target" "api" {
  service_namespace  = "ecs"
  resource_id        = "service/${aws_ecs_cluster.this.name}/${aws_ecs_service.api.name}"
  scalable_dimension = "ecs:service:DesiredCount"
  min_capacity       = var.service_min
  max_capacity       = var.service_max
}

# Add tasks when average CPU across the service goes above 50%, remove them when it drops.
resource "aws_appautoscaling_policy" "cpu" {
  name               = "${var.project}-cpu-target"
  service_namespace  = aws_appautoscaling_target.api.service_namespace
  resource_id        = aws_appautoscaling_target.api.resource_id
  scalable_dimension = aws_appautoscaling_target.api.scalable_dimension
  policy_type        = "TargetTrackingScaling"

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }
    target_value       = 50
    scale_out_cooldown = 60  # react fast to load
    scale_in_cooldown  = 180 # remove tasks slowly
  }
}
