# Application Load Balancer in the public subnets.
#
# Only CloudFront should reach it, so we use two locks:
#   1. Network: sg-alb only allows CloudFront's IP ranges (network module).
#   2. Header:  CloudFront adds a secret header; requests without it get 403.
#      (Lock 1 alone allows ANY CloudFront distribution, including someone else's.)

resource "random_password" "origin_secret" {
  length  = 32
  special = false
}

resource "aws_lb" "this" {
  name               = "${var.project}-alb"
  load_balancer_type = "application"
  internal           = false
  security_groups    = [var.alb_sg_id]
  subnets            = var.public_subnet_ids
}

# target_type = "ip": with awsvpc networking each Fargate task has its own private IP,
# and ECS registers/deregisters those IPs here as tasks start and stop.
# (The EC2 version used "instance". There is no instance to point at with Fargate.)
resource "aws_lb_target_group" "api" {
  name                 = "${var.project}-api"
  port                 = 3000
  protocol             = "HTTP"
  vpc_id               = var.vpc_id
  target_type          = "ip"
  deregistration_delay = 30 # seconds a stopping task keeps finishing its open requests

  health_check {
    path                = "/api/health"
    matcher             = "200"
    interval            = 15
    healthy_threshold   = 2
    unhealthy_threshold = 3
  }
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.this.arn
  port              = 80
  protocol          = "HTTP"

  # Anything that is not from our CloudFront distribution is refused.
  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "Forbidden"
      status_code  = "403"
    }
  }
}

resource "aws_lb_listener_rule" "from_cloudfront" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 10

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.api.arn
  }

  condition {
    http_header {
      http_header_name = "X-Origin-Verify"
      values           = [random_password.origin_secret.result]
    }
  }
}
