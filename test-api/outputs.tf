# ========================================
# VPC OUTPUTS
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

# ========================================
# LOAD BALANCER OUTPUTS
# ========================================

output "alb_dns_name" {
  description = "ALB DNS name (use for Cloudflare CNAME)"
  value       = aws_lb.test_api.dns_name
}

output "alb_arn" {
  description = "ALB ARN"
  value       = aws_lb.test_api.arn
}

output "alb_zone_id" {
  description = "ALB Route53 Zone ID"
  value       = aws_lb.test_api.zone_id
}

output "target_group_arn" {
  description = "Target group ARN"
  value       = aws_lb_target_group.test_api.arn
}

# ========================================
# APPLICATION OUTPUTS
# ========================================

output "test_api_url" {
  description = "Test API URL"
  value       = "https://${var.api_domain}"
}

output "api_domain" {
  description = "API domain name"
  value       = var.api_domain
}

# ========================================
# ECR OUTPUTS
# ========================================

output "ecr_repository_url" {
  description = "ECR repository URL"
  value       = aws_ecr_repository.test_api.repository_url
}

output "ecr_repository_name" {
  description = "ECR repository name"
  value       = aws_ecr_repository.test_api.name
}

output "ecr_repository_arn" {
  description = "ECR repository ARN"
  value       = aws_ecr_repository.test_api.arn
}

# ========================================
# ECS OUTPUTS
# ========================================

output "ecs_cluster_name" {
  description = "ECS cluster name"
  value       = aws_ecs_cluster.test_api.name
}

output "ecs_cluster_arn" {
  description = "ECS cluster ARN"
  value       = aws_ecs_cluster.test_api.arn
}

output "ecs_service_name" {
  description = "ECS service name"
  value       = aws_ecs_service.test_api.name
}

output "ecs_service_arn" {
  description = "ECS service ARN"
  value       = aws_ecs_service.test_api.id
}

output "ecs_task_definition_arn" {
  description = "ECS task definition ARN"
  value       = aws_ecs_task_definition.test_api.arn
}

# ========================================
# SECURITY OUTPUTS
# ========================================

output "security_group_ids" {
  description = "Security group IDs"
  value = {
    alb       = aws_security_group.alb.id
    ecs_tasks = aws_security_group.ecs_tasks.id
  }
}

# ========================================
# CERTIFICATE OUTPUTS
# ========================================

output "certificate_arn" {
  description = "ACM certificate ARN"
  value       = aws_acm_certificate.test_api.arn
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

# ========================================
# CLOUDWATCH OUTPUTS
# ========================================

output "cloudwatch_log_group_name" {
  description = "CloudWatch Log Group name"
  value       = aws_cloudwatch_log_group.test_api.name
}

output "cloudwatch_log_group_arn" {
  description = "CloudWatch Log Group ARN"
  value       = aws_cloudwatch_log_group.test_api.arn
}
