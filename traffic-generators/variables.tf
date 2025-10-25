variable "api_endpoint" {
  description = "API endpoint URL (e.g., https://api.yourdomain.com)"
  type        = string
  validation {
    condition     = can(regex("^https://", var.api_endpoint))
    error_message = "API endpoint must be a valid HTTPS URL"
  }
}

variable "environment" {
  description = "Environment name"
  type        = string
  default     = "test"
}

variable "traffic_schedule" {
  description = "EventBridge schedule expression for traffic generation"
  type        = string
  default     = "rate(5 minutes)"
  validation {
    condition     = can(regex("^(rate|cron)\\(", var.traffic_schedule))
    error_message = "Must be a valid EventBridge schedule expression"
  }
}

variable "auth_header" {
  description = "Authorization header for api"
  type = string
  default = "test123"
}

variable "lambda_timeout" {
  description = "Lambda function timeout in seconds"
  type        = number
  default     = 300
  validation {
    condition     = var.lambda_timeout >= 60 && var.lambda_timeout <= 900
    error_message = "Timeout must be between 60 and 900 seconds"
  }
}

variable "lambda_memory" {
  description = "Lambda function memory in MB"
  type        = number
  default     = 256
  validation {
    condition     = var.lambda_memory >= 128 && var.lambda_memory <= 10240
    error_message = "Memory must be between 128 and 10240 MB"
  }
}

variable "enable_cloudwatch_metrics" {
  description = "Enable custom CloudWatch metrics"
  type        = bool
  default     = true
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention in days"
  type        = number
  default     = 7
  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1827, 3653], var.log_retention_days)
    error_message = "Must be a valid CloudWatch Logs retention period"
  }
}