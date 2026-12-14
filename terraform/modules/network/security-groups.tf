# The security group chain. Each tier only accepts traffic from the tier in front of it:
#
#   CloudFront --80--> sg-alb --3000--> sg-app --5432--> sg-db
#
# Security groups are NETWORK firewalls (which IP/port can connect).
# They are not IAM: IAM decides which AWS API calls are allowed. See docs/iam-explained.md.

# AWS keeps this list of CloudFront's IP ranges up to date for us.
data "aws_ec2_managed_prefix_list" "cloudfront" {
  name = "com.amazonaws.global.cloudfront.origin-facing"
}

# ---------- ALB ----------

resource "aws_security_group" "alb" {
  name        = "${var.project}-alb"
  description = "ALB: HTTP from CloudFront only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.project}-alb-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "alb_from_cloudfront" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from CloudFront edge locations"
  prefix_list_id    = data.aws_ec2_managed_prefix_list.cloudfront.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Forward requests to the API tasks"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 3000
  to_port                      = 3000
}

# ---------- App (ECS Fargate tasks) ----------
# With awsvpc networking every task gets its own network interface (ENI) and private IP,
# so this security group is attached to each task, the same way it would be attached to an EC2 server.

resource "aws_security_group" "app" {
  name        = "${var.project}-app"
  description = "API tasks: port 3000 from the ALB only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.project}-app-sg" }
}

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "API traffic from the load balancer"
  referenced_security_group_id = aws_security_group.alb.id
  ip_protocol                  = "tcp"
  from_port                    = 3000
  to_port                      = 3000
}

# Outbound: database, ECR image pulls (via NAT + S3 endpoint), and AWS APIs (S3, CloudWatch, ECS Exec).
resource "aws_vpc_security_group_egress_rule" "app_all_out" {
  security_group_id = aws_security_group.app.id
  description       = "All outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ---------- Database ----------

resource "aws_security_group" "db" {
  name        = "${var.project}-db"
  description = "PostgreSQL from the API tasks only"
  vpc_id      = aws_vpc.this.id
  tags        = { Name = "${var.project}-db-sg" }
  # No egress rules on purpose: Terraform removes AWS's default "allow all outbound".
}

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from the app tier"
  referenced_security_group_id = aws_security_group.app.id
  ip_protocol                  = "tcp"
  from_port                    = 5432
  to_port                      = 5432
}
