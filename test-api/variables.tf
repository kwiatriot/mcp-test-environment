# ========================================
# VARIABLES
# ========================================

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "test"
}

variable "aws_region" {
  description = "AWS region for deployment"
  type        = string
  default     = "us-west-2"
}

variable "vpc_cidr" {
  description = "CIDR block for VPC (e.g., 10.0.0.0/16)"
  type        = string
  validation {
    condition     = can(cidrhost(var.vpc_cidr, 0))
    error_message = "Must be a valid IPv4 CIDR block"
  }
}

variable "public_subnet_cidrs" {
  description = "List of CIDR blocks for public subnets (must be /24)"
  type        = list(string)
  default     = []
  validation {
    condition     = alltrue([for cidr in var.public_subnet_cidrs : can(regex("/24$", cidr))])
    error_message = "All public subnet CIDRs must be /24"
  }
}

variable "api_domain" {
  description = "Domain name for the API (configured in Cloudflare)"
  type        = string
}

variable "cloudflare_zone_id" {
  description = "Cloudflare Zone ID"
  type        = string
  sensitive   = true
}

variable "enable_vpc_flow_logs" {
  description = "Enable VPC Flow Logs"
  type        = bool
  default     = true
}

variable "flow_logs_role_arn" {
  description = "IAM role used for flowlogs"
  type        = string
}

variable "org_flow_logs_bucket" {
  description = "s3 Bucket used for org flowlogs"
  type        = string
}