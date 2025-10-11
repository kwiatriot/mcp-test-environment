# ========================================
# ENHANCED TEST ENVIRONMENT WITH COMPLETE VPC SETUP
# File: terraform/main.tf
# ========================================

terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.15.0"
    }
  }
}


# ========================================
# PROVIDER CONFIGURATION
# ========================================

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Environment = var.environment
      ManagedBy   = "Terraform"
      Project     = "MCP-Test-Environment"
    }
  }
}

# ========================================
# DATA SOURCES
# ========================================

data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_availability_zones" "available" {
  state = "available"
}

# ========================================
# VPC INFRASTRUCTURE
# ========================================

resource "aws_vpc" "test_env" {
  cidr_block           = var.vpc_cidr
  enable_dns_hostnames = true
  enable_dns_support   = true

  tags = {
    Name = "mcp-${var.environment}-api-vpc"
  }
}

# Internet Gateway for public subnet egress
resource "aws_internet_gateway" "test_env" {
  vpc_id = aws_vpc.test_env.id

  tags = {
    Name = "mcp-${var.environment}-api-igw"
  }
}

# Public Subnets (2x /24 subnets in different AZs)
resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.test_env.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = false # Security best practice: explicit control

  tags = {
    Name = "mcp-${var.environment}-api-public-subnet-${count.index + 1}"
    Tier = "Public"
  }
}

# Public Route Table
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.test_env.id

  tags = {
    Name = "mcp-${var.environment}-api-public-rt"
  }
}

# Default route to Internet Gateway
resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.test_env.id
}

# Associate public subnets with public route table
resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ========================================
# SECURITY GROUPS
# ========================================

# Security Group for Application Load Balancer
resource "aws_security_group" "alb" {
  name_prefix = "mcp-${var.environment}-api-alb-"
  description = "Security group for Application Load Balancer"
  vpc_id      = aws_vpc.test_env.id

  # HTTPS from anywhere (Cloudflare in production should use Cloudflare IP ranges)
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTPS inbound"
  }

  # HTTP redirect to HTTPS
  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTP inbound (redirect to HTTPS)"
  }

  # Egress to ECS tasks
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.vpc_cidr]
    description = "Allow outbound to VPC"
  }

  tags = {
    Name = "${var.environment}-alb-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# Security Group for ECS Tasks
resource "aws_security_group" "ecs_tasks" {
  name_prefix = "mcp-${var.environment}-api-ecs-tasks-"
  description = "Security group for ECS tasks running test API"
  vpc_id      = aws_vpc.test_env.id

  # Allow traffic from ALB only
  ingress {
    from_port       = 8080
    to_port         = 8080
    protocol        = "tcp"
    security_groups = [aws_security_group.alb.id]
    description     = "Allow traffic from ALB"
  }

  # Egress for external API calls, package downloads, etc.
  egress {
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "HTTPS outbound"
  }

  # DNS resolution
  egress {
    from_port   = 53
    to_port     = 53
    protocol    = "udp"
    cidr_blocks = ["0.0.0.0/0"]
    description = "DNS outbound"
  }

  tags = {
    Name = "mcp-${var.environment}-api-ecs-tasks-sg"
  }

  lifecycle {
    create_before_destroy = true
  }
}

# ========================================
# VPC FLOW LOGS
# ========================================

# Enable VPC Flow Logs
resource "aws_flow_log" "vpc" {
  count = var.enable_vpc_flow_logs ? 1 : 0

  log_destination      = var.org_flow_logs_bucket
  log_destination_type = "s3"
  traffic_type         = "ALL"
  vpc_id               = aws_vpc.test_env.id

  destination_options {
    file_format                = "parquet"
    per_hour_partition         = true
    hive_compatible_partitions = true
  }

  tags = {
    Name = "mcp-${var.environment}-api-vpc-flow-logs"
  }
}

# ========================================
# ECR REPOSITORY
# ========================================

resource "aws_ecr_repository" "test_api" {
  name                 = "mcp-${var.environment}-api"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = "mcp-${var.environment}-api-ecr"
  }
}

resource "aws_ecr_lifecycle_policy" "test_api" {
  repository = aws_ecr_repository.test_api.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "Keep last 10 images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = {
        type = "expire"
      }
    }]
  })
}

# ========================================
# ECS CLUSTER
# ========================================

resource "aws_ecs_cluster" "test_api" {
  name = "mcp-${var.environment}-api-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = {
    Name = "mcp-${var.environment}-api-cluster"
  }
}

# ========================================
# APPLICATION LOAD BALANCER
# ========================================

resource "aws_lb" "test_api" {
  name               = "mcp-${var.environment}-api-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  enable_deletion_protection = false
  enable_http2               = true
  drop_invalid_header_fields = true

  tags = {
    Name = "mcp-${var.environment}-api-alb"
  }
}

# Target Group
resource "aws_lb_target_group" "test_api" {
  name        = "mcp-${var.environment}-api-tg"
  port        = 8080
  protocol    = "HTTP"
  vpc_id      = aws_vpc.test_env.id
  target_type = "ip"

  health_check {
    enabled             = true
    healthy_threshold   = 2
    unhealthy_threshold = 3
    timeout             = 5
    interval            = 30
    path                = "/health"
    matcher             = "200"
  }

  deregistration_delay = 30

  tags = {
    Name = "mcp-${var.environment}-api-tg"
  }
}

# ACM Certificate
resource "aws_acm_certificate" "test_api" {
  domain_name       = var.api_domain
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Name = "mcp-${var.environment}-api-certificate"
  }
}

resource "aws_acm_certificate_validation" "test_api" {
  certificate_arn = aws_acm_certificate.test_api.arn

  timeouts {
    create = "45m"
  }
}

# HTTPS Listener
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.test_api.arn
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.test_api.arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.test_api.arn
  }
}

# HTTP Listener (redirect to HTTPS)
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.test_api.arn
  port              = "80"
  protocol          = "HTTP"

  default_action {
    type = "redirect"

    redirect {
      port        = "443"
      protocol    = "HTTPS"
      status_code = "HTTP_301"
    }
  }
}

# ========================================
# IAM ROLES FOR ECS
# ========================================

# ECS Task Execution Role
resource "aws_iam_role" "ecs_execution" {
  name = "mcp-${var.environment}-api-ecs-execution-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ecs-tasks.amazonaws.com"
      }
    }]
  })

  tags = {
    Name = "mcp-${var.environment}-api-ecs-execution-role"
  }
}

resource "aws_iam_role_policy" "ecs_logs" {
  name_prefix = "mcp-${var.environment}-api-log-policy"
  role = aws_iam_role.ecs_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement= [
      {
        Sid    = "CloudWatchLogs"
        Effect = "Allow"
        Action = [
          "logs:*"
        ]
        Resource = "*"
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "ecs_execution" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

# ECS Task Role (for application permissions)
resource "aws_iam_role" "ecs_task" {
  name = "mcp-${var.environment}-api-ecs-task-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "ecs-tasks.amazonaws.com"
      }
    }]
  })

  tags = {
    Name = "mcp-${var.environment}-api-ecs-task-role"
  }
}

# ========================================
# ECS TASK DEFINITION & SERVICE
# ========================================

resource "aws_ecs_task_definition" "test_api" {
  family                   = "mcp-${var.environment}-api"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = "256"
  memory                   = "512"
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([{
    name  = "mcp-test-api"
    image = "${aws_ecr_repository.test_api.repository_url}:latest"

    portMappings = [{
      containerPort = 8080
      protocol      = "tcp"
    }]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = "/ecs/mcp-${var.environment}-api"
        "awslogs-region"        = data.aws_region.current.id
        "awslogs-stream-prefix" = "ecs"
        "awslogs-create-group"  = "true"
      }
    }

    healthCheck = {
      command     = ["CMD-SHELL", "curl -f http://localhost:8080/health || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 60
    }

    environment = [
      {
        name  = "ENVIRONMENT"
        value = var.environment
      }
    ]
  }])

  tags = {
    Name = "mcp-${var.environment}-api-task-def"
  }
}

resource "aws_ecs_service" "test_api" {
  name            = "mcp-${var.environment}-api-service"
  cluster         = aws_ecs_cluster.test_api.id
  task_definition = aws_ecs_task_definition.test_api.arn
  desired_count   = 2
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.public[*].id
    security_groups  = [aws_security_group.ecs_tasks.id]
    assign_public_ip = true # Required for Fargate in public subnets
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.test_api.arn
    container_name   = "mcp-test-api"
    container_port   = 8080
  }

  depends_on = [
    aws_lb_listener.https,
    aws_iam_role_policy_attachment.ecs_execution
  ]

  tags = {
    Name = "mcp-${var.environment}-api-service"
  }
}

# ========================================
# OUTPUTS
# ========================================

output "vpc_id" {
  description = "VPC ID"
  value       = aws_vpc.test_env.id
}

output "vpc_cidr" {
  description = "VPC CIDR block"
  value       = aws_vpc.test_env.cidr_block
}

output "public_subnet_ids" {
  description = "Public subnet IDs"
  value       = aws_subnet.public[*].id
}

output "public_subnet_cidrs" {
  description = "Public subnet CIDR blocks"
  value       = aws_subnet.public[*].cidr_block
}

output "internet_gateway_id" {
  description = "Internet Gateway ID"
  value       = aws_internet_gateway.test_env.id
}

output "alb_dns_name" {
  description = "ALB DNS name (use for Cloudflare CNAME)"
  value       = aws_lb.test_api.dns_name
}

output "alb_arn" {
  description = "ALB ARN"
  value       = aws_lb.test_api.arn
}

output "test_api_url" {
  description = "Test API URL"
  value       = "https://${var.api_domain}"
}

output "ecr_repository_url" {
  description = "ECR repository URL"
  value       = aws_ecr_repository.test_api.repository_url
}

output "ecs_cluster_name" {
  description = "ECS cluster name"
  value       = aws_ecs_cluster.test_api.name
}

output "certificate_validation_records" {
  description = "ACM certificate DNS validation records (add to Cloudflare)"
  value = [
    for dvo in aws_acm_certificate.test_api.domain_validation_options : {
      name  = dvo.resource_record_name
      type  = dvo.resource_record_type
      value = dvo.resource_record_value
    }
  ]
}

output "security_group_ids" {
  description = "Security group IDs"
  value = {
    alb       = aws_security_group.alb.id
    ecs_tasks = aws_security_group.ecs_tasks.id
  }
}