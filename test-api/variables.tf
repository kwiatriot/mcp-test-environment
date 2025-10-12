# ========================================
# ENVIRONMENT CONFIGURATION
# ========================================

variable "environment" {
  description = "Environment name (dev, staging, prod)"
  type        = string
  default     = "mcp"
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
  default     = "us-west-2"
}

# ========================================
# NETWORKING CONFIGURATION
# ========================================

variable "vpc_cidr" {
  description = "CIDR block for VPC"
  type        = string
  default     = "10.0.0.0/16"
}

variable "public_subnet_cidrs" {
  description = "CIDR blocks for public subnets (minimum 2 for ALB)"
  type        = list(string)
  default     = ["10.0.10.0/24", "10.0.20.0/24"]

  validation {
    condition     = length(var.public_subnet_cidrs) >= 2
    error_message = "At least 2 public subnets required for ALB."
  }
}

variable "enable_vpc_flow_logs" {
  description = "Flag for vpc flowlog creation"
  type        = bool
  default     = false
}

variable "org_flow_logs_bucket" {
  description = "Organization flow log bucket"
  type        = string
  default     = null
}

# ========================================
# APPLICATION CONFIGURATION
# ========================================

variable "api_domain" {
  description = "Domain name for the Test API (e.g., api.example.com)"
  type        = string
}

# ========================================
# ECS CONFIGURATION
# ========================================

variable "ecs_task_cpu" {
  description = "CPU units for ECS task (1024 = 1 vCPU)"
  type        = number
  default     = 256

  validation {
    condition     = contains([256, 512, 1024, 2048, 4096], var.ecs_task_cpu)
    error_message = "ECS task CPU must be 256, 512, 1024, 2048, or 4096."
  }
}

variable "ecs_task_memory" {
  description = "Memory for ECS task in MB"
  type        = number
  default     = 512

  validation {
    condition     = contains([512, 1024, 2048, 3072, 4096, 8192, 16384], var.ecs_task_memory)
    error_message = "Invalid memory configuration for selected CPU."
  }
}

variable "ecs_desired_count" {
  description = "Desired number of ECS tasks"
  type        = number
  default     = 2

  validation {
    condition     = var.ecs_desired_count >= 1 && var.ecs_desired_count <= 10
    error_message = "Desired count must be between 1 and 10."
  }
}

# ========================================
# MONITORING CONFIGURATION
# ========================================

variable "log_retention_days" {
  description = "CloudWatch Logs retention in days"
  type        = number
  default     = 7

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.log_retention_days)
    error_message = "Invalid log retention period."
  }
}

variable "enable_flow_logs" {
  description = "Enable VPC Flow Logs to S3"
  type        = bool
  default     = true
}

# ========================================
# SECURITY CONFIGURATION
# ========================================

variable "enable_deletion_protection" {
  description = "Enable deletion protection for ALB"
  type        = bool
  default     = false
}

# ========================================
# TAGS
# ========================================

variable "additional_tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}