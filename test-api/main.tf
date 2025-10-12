# ========================================
# TEST API INFRASTRUCTURE
# Consolidated Terraform configuration for Test API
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
      Project     = "MCP-Test-API"
      Component   = "TestAPI"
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
    Name = "${var.environment}-test-api-vpc"
  }
}

# Internet Gateway
resource "aws_internet_gateway" "test_env" {
  vpc_id = aws_vpc.test_env.id

  tags = {
    Name = "${var.environment}-test-api-igw"
  }
}

# Public Subnets (Multi-AZ)
resource "aws_subnet" "public" {
  count = length(var.public_subnet_cidrs)

  vpc_id                  = aws_vpc.test_env.id
  cidr_block              = var.public_subnet_cidrs[count.index]
  availability_zone       = data.aws_availability_zones.available.names[count.index]
  map_public_ip_on_launch = false # Security: explicit control

  tags = {
    Name = "${var.environment}-test-api-public-subnet-${count.index + 1}"
    Tier = "Public"
  }
}

# Public Route Table
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.test_env.id

  tags = {
    Name = "${var.environment}-test-api-public-rt"
  }
}

# Default route to Internet Gateway
resource "aws_route" "public_internet" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.test_env.id
}

# Associate public subnets with route table
resource "aws_route_table_association" "public" {
  count = length(aws_subnet.public)

  subnet_id      = aws_subnet.public[count.index].id
  route_table_id = aws_route_table.public.id
}

# ========================================
# SECURITY GROUPS
# ========================================

# ALB Security Group
resource "aws_security_group" "alb" {
  name_prefix = "${var.environment}-test-api-alb-"
  description = "Security group for Test API Application Load Balancer"
  vpc_id      = aws_vpc.test_env.id

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Name = "${var.environment}-test-api-alb-sg"
  }
}

# ALB Ingress: HTTPS from anywhere (Cloudflare)
resource "aws_security_group_rule" "alb_ingress_https" {
  type              = "ingress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTPS from Cloudflare"
  security_group_id = aws_security_group.alb.id
}

# ALB Egress: to ECS tasks
resource "aws_security_group_rule" "alb_egress_ecs" {
  type                     = "egress"
  from_port                = 8080
  to_port                  = 8080
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.ecs_tasks.id
  description              = "HTTP to ECS tasks"
  security_group_id        = aws_security_group.alb.id
}

# ECS Tasks Security Group
resource "aws_security_group" "ecs_tasks" {
  name_prefix = "${var.environment}-test-api-ecs-"
  description = "Security group for Test API ECS tasks"
  vpc_id      = aws_vpc.test_env.id

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Name = "${var.environment}-test-api-ecs-sg"
  }
}

# ECS Ingress: from ALB
resource "aws_security_group_rule" "ecs_ingress_alb" {
  type                     = "ingress"
  from_port                = 8080
  to_port                  = 8080
  protocol                 = "tcp"
  source_security_group_id = aws_security_group.alb.id
  description              = "HTTP from ALB"
  security_group_id        = aws_security_group.ecs_tasks.id
}

# ECS Egress: HTTPS for pulling images and logs
resource "aws_security_group_rule" "ecs_egress_https" {
  type              = "egress"
  from_port         = 443
  to_port           = 443
  protocol          = "tcp"
  cidr_blocks       = ["0.0.0.0/0"]
  description       = "HTTPS for ECR and CloudWatch"
  security_group_id = aws_security_group.ecs_tasks.id
}

# ========================================
# ACM CERTIFICATE
# ========================================

resource "aws_acm_certificate" "test_api" {
  domain_name       = var.api_domain
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }

  tags = {
    Name = "${var.environment}-test-api-cert"
  }
}


resource "aws_acm_certificate_validation" "test_api" {
  certificate_arn = aws_acm_certificate.test_api.arn
  timeouts {
    create = "45m"
  }
}

# ========================================
# APPLICATION LOAD BALANCER
# ========================================

resource "aws_lb" "test_api" {
  name               = "${var.environment}-test-api-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb.id]
  subnets            = aws_subnet.public[*].id

  enable_deletion_protection       = var.enable_deletion_protection
  enable_http2                     = true
  enable_cross_zone_load_balancing = true

  tags = {
    Name = "${var.environment}-test-api-alb"
  }
}

# Target Group
resource "aws_lb_target_group" "test_api" {
  name                 = "${var.environment}-test-api-tg"
  port                 = 8080
  protocol             = "HTTP"
  vpc_id               = aws_vpc.test_env.id
  target_type          = "ip"
  deregistration_delay = 30

  health_check {
    enabled             = true
    healthy_threshold   = 2
    interval            = 30
    matcher             = "200"
    path                = "/health"
    port                = "traffic-port"
    protocol            = "HTTP"
    timeout             = 5
    unhealthy_threshold = 3
  }

  tags = {
    Name = "${var.environment}-test-api-tg"
  }
}

# HTTPS Listener
resource "aws_lb_listener" "https" {
  load_balancer_arn = aws_lb.test_api.arn
  port              = 443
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
# ECR REPOSITORY
# ========================================

resource "aws_ecr_repository" "test_api" {
  name                 = "${var.environment}-test-api"
  image_tag_mutability = "MUTABLE"

  image_scanning_configuration {
    scan_on_push = true
  }

  encryption_configuration {
    encryption_type = "AES256"
  }

  tags = {
    Name = "${var.environment}-test-api-ecr"
  }
}

# ECR Lifecycle Policy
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
  name = "${var.environment}-test-api-cluster"

  setting {
    name  = "containerInsights"
    value = "enabled"
  }

  tags = {
    Name = "${var.environment}-test-api-cluster"
  }
}

# ========================================
# IAM ROLES
# ========================================

# ECS Task Execution Role
resource "aws_iam_role" "ecs_execution" {
  name = "${var.environment}-test-api-ecs-execution-role"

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
    Name = "${var.environment}-test-api-ecs-execution-role"
  }
}

# Attach managed policy for ECS execution
resource "aws_iam_role_policy_attachment" "ecs_execution" {
  role       = aws_iam_role.ecs_execution.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonECSTaskExecutionRolePolicy"
}

resource "aws_iam_role_policy" "ecs_logs" {
  name_prefix = "mcp-${var.environment}-api-log-policy"
  role        = aws_iam_role.ecs_execution.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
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

# ECS Task Role (for application permissions)
resource "aws_iam_role" "ecs_task" {
  name = "${var.environment}-test-api-ecs-task-role"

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
    Name = "${var.environment}-test-api-ecs-task-role"
  }
}

# ========================================
# CLOUDWATCH LOGS
# ========================================

resource "aws_cloudwatch_log_group" "test_api" {
  name              = "/ecs/${var.environment}-test-api"
  retention_in_days = var.log_retention_days

  tags = {
    Name = "${var.environment}-test-api-logs"
  }
}

# ========================================
# ECS TASK DEFINITION
# ========================================

resource "aws_ecs_task_definition" "test_api" {
  family                   = "${var.environment}-test-api"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.ecs_task_cpu
  memory                   = var.ecs_task_memory
  execution_role_arn       = aws_iam_role.ecs_execution.arn
  task_role_arn            = aws_iam_role.ecs_task.arn

  runtime_platform {
    operating_system_family = "LINUX"
    cpu_architecture        = "ARM64"
  }

  container_definitions = jsonencode([{
    name      = "test-api"
    image     = "${aws_ecr_repository.test_api.repository_url}:latest"
    essential = true

    portMappings = [{
      containerPort = 8080
      protocol      = "tcp"
    }]

    environment = [
      {
        name  = "ENVIRONMENT"
        value = var.environment
      },
      {
        name  = "AWS_REGION"
        value = var.aws_region
      }
    ]

    logConfiguration = {
      logDriver = "awslogs"
      options = {
        "awslogs-group"         = aws_cloudwatch_log_group.test_api.name
        "awslogs-region"        = var.aws_region
        "awslogs-stream-prefix" = "ecs"
      }
    }

    healthCheck = {
      command     = ["CMD-SHELL", "curl -f http://localhost:8080/health || exit 1"]
      interval    = 30
      timeout     = 5
      retries     = 3
      startPeriod = 60
    }
  }])

  tags = {
    Name = "${var.environment}-test-api-task"
  }
}

# ========================================
# ECS SERVICE
# ========================================

resource "aws_ecs_service" "test_api" {
  name            = "${var.environment}-test-api-service"
  cluster         = aws_ecs_cluster.test_api.id
  task_definition = aws_ecs_task_definition.test_api.arn
  desired_count   = var.ecs_desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = aws_subnet.public[*].id
    security_groups  = [aws_security_group.ecs_tasks.id]
    assign_public_ip = true # Required for pulling images from ECR
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.test_api.arn
    container_name   = "test-api"
    container_port   = 8080
  }

  deployment_circuit_breaker {
    enable   = true
    rollback = true
  }

  depends_on = [
    aws_lb_listener.https,
    aws_iam_role_policy_attachment.ecs_execution
  ]

  tags = {
    Name = "${var.environment}-test-api-service"
  }
}

# ========================================
# VPC FLOW LOGS (Optional)
# ========================================

resource "aws_flow_log" "test_api_vpc" {
  count                = var.enable_vpc_flow_logs ? 1 : 0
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
    Name = "${var.environment}-test-api-flow-logs"
  }
}