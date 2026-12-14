# VPC with three layers of subnets, one of each per Availability Zone:
#   public  10.0.1.0/24, 10.0.2.0/24   -> ALB, NAT Gateway    (route to Internet Gateway)
#   app     10.0.11.0/24, 10.0.12.0/24 -> ECS Fargate tasks   (route to NAT Gateway)
#   db      10.0.21.0/24, 10.0.22.0/24 -> RDS                 (no route to the internet at all)

data "aws_region" "current" {}

locals {
  public_cidrs = [for i in [1, 2] : cidrsubnet(var.vpc_cidr, 8, i)]
  app_cidrs    = [for i in [11, 12] : cidrsubnet(var.vpc_cidr, 8, i)]
  db_cidrs     = [for i in [21, 22] : cidrsubnet(var.vpc_cidr, 8, i)]
  az_letters   = [for az in var.azs : substr(az, -1, 1)] # "us-east-1a" -> "a"
}

resource "aws_vpc" "this" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true # needed so RDS and VPC endpoints get DNS names

  tags = { Name = "${var.project}-vpc" }
}

# ---------- Subnets ----------

resource "aws_subnet" "public" {
  count             = 2
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.public_cidrs[count.index]
  availability_zone = var.azs[count.index]

  tags = { Name = "${var.project}-public-${local.az_letters[count.index]}", Tier = "public" }
}

resource "aws_subnet" "app" {
  count             = 2
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.app_cidrs[count.index]
  availability_zone = var.azs[count.index]

  tags = { Name = "${var.project}-app-${local.az_letters[count.index]}", Tier = "app" }
}

resource "aws_subnet" "db" {
  count             = 2
  vpc_id            = aws_vpc.this.id
  cidr_block        = local.db_cidrs[count.index]
  availability_zone = var.azs[count.index]

  tags = { Name = "${var.project}-db-${local.az_letters[count.index]}", Tier = "db" }
}

# ---------- Internet access ----------

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.project}-igw" }
}

# One NAT Gateway (in AZ a) to save money. Production would use one per AZ,
# so that losing AZ a does not cut the other AZ's tasks off from the internet (and from ECR).
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${var.project}-nat-eip" }
}

resource "aws_nat_gateway" "this" {
  allocation_id = aws_eip.nat.id
  subnet_id     = aws_subnet.public[0].id
  tags          = { Name = "${var.project}-nat" }

  depends_on = [aws_internet_gateway.this]
}

# ---------- Route tables ----------

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.project}-public-rt" }

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }
}

resource "aws_route_table" "app" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.project}-app-rt" }

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this.id
  }
}

# No routes besides the built-in "local" one: the database can only talk inside the VPC.
resource "aws_route_table" "db" {
  vpc_id = aws_vpc.this.id
  tags   = { Name = "${var.project}-db-rt" }
}

resource "aws_route_table_association" "public" {
  count          = 2
  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "app" {
  count          = 2
  subnet_id      = aws_subnet.app[count.index].id
  route_table_id = aws_route_table.app.id
}

resource "aws_route_table_association" "db" {
  count          = 2
  subnet_id      = aws_subnet.db[count.index].id
  route_table_id = aws_route_table.db.id
}

# Free "shortcut" to S3: tasks reach S3 without going through the (paid) NAT Gateway.
# Bonus for containers: ECR stores image layers in S3, so most of every image pull
# also takes this free path instead of the NAT Gateway.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [aws_route_table.app.id]

  tags = { Name = "${var.project}-s3-endpoint" }
}
