# ========================================
# Traffic Generators - Multi-Region Deployment
# Deploys Lambda-based traffic simulators to 4 regions
# Regions: us-west-2, eu-west-2, eu-west-3, ap-southeast-2
# ========================================

terraform {
  required_version = ">= 1.6"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.15.0"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.4"
    }
  }
}


# ========================================
# Data Sources
# ========================================

data "aws_caller_identity" "current" {}

# ========================================
# Lambda Deployment Package
# ========================================

data "archive_file" "traffic_generator" {
  type        = "zip"
  source_file = "${path.module}/traffic_generator.py"
  output_path = "${path.module}/traffic_generator.zip"
}

# ========================================
# Region 1: US-WEST-2
# ========================================

provider "aws" {
  alias  = "us_west_2"
  region = "us-west-2"
}

resource "aws_iam_role" "lambda_role_us_west_2" {
  provider = aws.us_west_2
  name     = "${var.environment}-traffic-gen-role-us-west-2"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })

  tags = {
    Name        = "${var.environment}-traffic-gen-role-us-west-2"
    Environment = var.environment
    Region      = "us-west-2"
  }
}

resource "aws_iam_role_policy" "lambda_policy_us_west_2" {
  provider = aws.us_west_2
  name     = "${var.environment}-traffic-gen-policy-us-west-2"
  role     = aws_iam_role.lambda_role_us_west_2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:us-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${var.environment}-traffic-gen-us-west-2:*"
      },
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "cloudwatch:namespace" = "TrafficGenerator"
          }
        }
      }
    ]
  })
}

resource "aws_cloudwatch_log_group" "lambda_us_west_2" {
  provider          = aws.us_west_2
  name              = "/aws/lambda/${var.environment}-traffic-gen-us-west-2"
  retention_in_days = var.log_retention_days

  tags = {
    Name        = "${var.environment}-traffic-gen-logs-us-west-2"
    Environment = var.environment
    Region      = "us-west-2"
  }
}

resource "aws_lambda_function" "traffic_gen_us_west_2" {
  provider         = aws.us_west_2
  function_name    = "${var.environment}-traffic-gen-us-west-2"
  role             = aws_iam_role.lambda_role_us_west_2.arn
  handler          = "traffic_generator.lambda_handler"
  runtime          = "python3.11"
  timeout          = var.lambda_timeout
  memory_size      = var.lambda_memory
  filename         = data.archive_file.traffic_generator.output_path
  source_code_hash = data.archive_file.traffic_generator.output_base64sha256

  environment {
    variables = {
      API_ENDPOINT              = var.api_endpoint
      AUTH_HEADER = var.auth_header
      TRAFFIC_PROFILE           = "mixed"
      ENABLE_CLOUDWATCH_METRICS = var.enable_cloudwatch_metrics ? "true" : "false"
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda_us_west_2,
    aws_iam_role_policy.lambda_policy_us_west_2
  ]

  tags = {
    Name        = "${var.environment}-traffic-gen-us-west-2"
    Environment = var.environment
    Region      = "us-west-2"
  }
}

resource "aws_cloudwatch_event_rule" "trigger_us_west_2" {
  provider            = aws.us_west_2
  name                = "${var.environment}-traffic-gen-schedule-us-west-2"
  description         = "Trigger traffic generator in us-west-2"
  schedule_expression = var.traffic_schedule

  tags = {
    Name        = "${var.environment}-traffic-gen-schedule-us-west-2"
    Environment = var.environment
    Region      = "us-west-2"
  }
}

resource "aws_cloudwatch_event_target" "lambda_us_west_2" {
  provider  = aws.us_west_2
  rule      = aws_cloudwatch_event_rule.trigger_us_west_2.name
  target_id = "lambda"
  arn       = aws_lambda_function.traffic_gen_us_west_2.arn
}

resource "aws_lambda_permission" "eventbridge_us_west_2" {
  provider      = aws.us_west_2
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.traffic_gen_us_west_2.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.trigger_us_west_2.arn
}

# ========================================
# Region 2: EU-WEST-2 (London)
# ========================================

provider "aws" {
  alias  = "eu_west_2"
  region = "eu-west-2"
}

resource "aws_iam_role" "lambda_role_eu_west_2" {
  provider = aws.eu_west_2
  name     = "${var.environment}-traffic-gen-role-eu-west-2"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })

  tags = {
    Name        = "${var.environment}-traffic-gen-role-eu-west-2"
    Environment = var.environment
    Region      = "eu-west-2"
  }
}

resource "aws_iam_role_policy" "lambda_policy_eu_west_2" {
  provider = aws.eu_west_2
  name     = "${var.environment}-traffic-gen-policy-eu-west-2"
  role     = aws_iam_role.lambda_role_eu_west_2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:eu-west-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${var.environment}-traffic-gen-eu-west-2:*"
      },
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "cloudwatch:namespace" = "TrafficGenerator"
          }
        }
      }
    ]
  })
}

resource "aws_cloudwatch_log_group" "lambda_eu_west_2" {
  provider          = aws.eu_west_2
  name              = "/aws/lambda/${var.environment}-traffic-gen-eu-west-2"
  retention_in_days = var.log_retention_days

  tags = {
    Name        = "${var.environment}-traffic-gen-logs-eu-west-2"
    Environment = var.environment
    Region      = "eu-west-2"
  }
}

resource "aws_lambda_function" "traffic_gen_eu_west_2" {
  provider         = aws.eu_west_2
  function_name    = "${var.environment}-traffic-gen-eu-west-2"
  role             = aws_iam_role.lambda_role_eu_west_2.arn
  handler          = "traffic_generator.lambda_handler"
  runtime          = "python3.11"
  timeout          = var.lambda_timeout
  memory_size      = var.lambda_memory
  filename         = data.archive_file.traffic_generator.output_path
  source_code_hash = data.archive_file.traffic_generator.output_base64sha256

  environment {
    variables = {
      API_ENDPOINT              = var.api_endpoint
      AUTH_HEADER = var.auth_header
      TRAFFIC_PROFILE           = "normal"
      ENABLE_CLOUDWATCH_METRICS = var.enable_cloudwatch_metrics ? "true" : "false"
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda_eu_west_2,
    aws_iam_role_policy.lambda_policy_eu_west_2
  ]

  tags = {
    Name        = "${var.environment}-traffic-gen-eu-west-2"
    Environment = var.environment
    Region      = "eu-west-2"
  }
}

resource "aws_cloudwatch_event_rule" "trigger_eu_west_2" {
  provider            = aws.eu_west_2
  name                = "${var.environment}-traffic-gen-schedule-eu-west-2"
  description         = "Trigger traffic generator in eu-west-2"
  schedule_expression = var.traffic_schedule

  tags = {
    Name        = "${var.environment}-traffic-gen-schedule-eu-west-2"
    Environment = var.environment
    Region      = "eu-west-2"
  }
}

resource "aws_cloudwatch_event_target" "lambda_eu_west_2" {
  provider  = aws.eu_west_2
  rule      = aws_cloudwatch_event_rule.trigger_eu_west_2.name
  target_id = "lambda"
  arn       = aws_lambda_function.traffic_gen_eu_west_2.arn
}

resource "aws_lambda_permission" "eventbridge_eu_west_2" {
  provider      = aws.eu_west_2
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.traffic_gen_eu_west_2.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.trigger_eu_west_2.arn
}

# ========================================
# Region 3: EU-WEST-3 (Paris)
# ========================================

provider "aws" {
  alias  = "eu_west_3"
  region = "eu-west-3"
}

resource "aws_iam_role" "lambda_role_eu_west_3" {
  provider = aws.eu_west_3
  name     = "${var.environment}-traffic-gen-role-eu-west-3"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })

  tags = {
    Name        = "${var.environment}-traffic-gen-role-eu-west-3"
    Environment = var.environment
    Region      = "eu-west-3"
  }
}

resource "aws_iam_role_policy" "lambda_policy_eu_west_3" {
  provider = aws.eu_west_3
  name     = "${var.environment}-traffic-gen-policy-eu-west-3"
  role     = aws_iam_role.lambda_role_eu_west_3.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:eu-west-3:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${var.environment}-traffic-gen-eu-west-3:*"
      },
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "cloudwatch:namespace" = "TrafficGenerator"
          }
        }
      }
    ]
  })
}

resource "aws_cloudwatch_log_group" "lambda_eu_west_3" {
  provider          = aws.eu_west_3
  name              = "/aws/lambda/${var.environment}-traffic-gen-eu-west-3"
  retention_in_days = var.log_retention_days

  tags = {
    Name        = "${var.environment}-traffic-gen-logs-eu-west-3"
    Environment = var.environment
    Region      = "eu-west-3"
  }
}

resource "aws_lambda_function" "traffic_gen_eu_west_3" {
  provider         = aws.eu_west_3
  function_name    = "${var.environment}-traffic-gen-eu-west-3"
  role             = aws_iam_role.lambda_role_eu_west_3.arn
  handler          = "traffic_generator.lambda_handler"
  runtime          = "python3.11"
  timeout          = var.lambda_timeout
  memory_size      = var.lambda_memory
  filename         = data.archive_file.traffic_generator.output_path
  source_code_hash = data.archive_file.traffic_generator.output_base64sha256

  environment {
    variables = {
      API_ENDPOINT              = var.api_endpoint
      AUTH_HEADER = var.auth_header
      TRAFFIC_PROFILE           = "attack"
      ENABLE_CLOUDWATCH_METRICS = var.enable_cloudwatch_metrics ? "true" : "false"
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda_eu_west_3,
    aws_iam_role_policy.lambda_policy_eu_west_3
  ]

  tags = {
    Name        = "${var.environment}-traffic-gen-eu-west-3"
    Environment = var.environment
    Region      = "eu-west-3"
  }
}

resource "aws_cloudwatch_event_rule" "trigger_eu_west_3" {
  provider            = aws.eu_west_3
  name                = "${var.environment}-traffic-gen-schedule-eu-west-3"
  description         = "Trigger traffic generator in eu-west-3"
  schedule_expression = var.traffic_schedule

  tags = {
    Name        = "${var.environment}-traffic-gen-schedule-eu-west-3"
    Environment = var.environment
    Region      = "eu-west-3"
  }
}

resource "aws_cloudwatch_event_target" "lambda_eu_west_3" {
  provider  = aws.eu_west_3
  rule      = aws_cloudwatch_event_rule.trigger_eu_west_3.name
  target_id = "lambda"
  arn       = aws_lambda_function.traffic_gen_eu_west_3.arn
}

resource "aws_lambda_permission" "eventbridge_eu_west_3" {
  provider      = aws.eu_west_3
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.traffic_gen_eu_west_3.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.trigger_eu_west_3.arn
}

# ========================================
# Region 4: AP-SOUTHEAST-2 (Sydney)
# ========================================

provider "aws" {
  alias  = "ap_southeast_2"
  region = "ap-southeast-2"
}

resource "aws_iam_role" "lambda_role_ap_southeast_2" {
  provider = aws.ap_southeast_2
  name     = "${var.environment}-traffic-gen-role-ap-southeast-2"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })

  tags = {
    Name        = "${var.environment}-traffic-gen-role-ap-southeast-2"
    Environment = var.environment
    Region      = "ap-southeast-2"
  }
}

resource "aws_iam_role_policy" "lambda_policy_ap_southeast_2" {
  provider = aws.ap_southeast_2
  name     = "${var.environment}-traffic-gen-policy-ap-southeast-2"
  role     = aws_iam_role.lambda_role_ap_southeast_2.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Resource = "arn:aws:logs:ap-southeast-2:${data.aws_caller_identity.current.account_id}:log-group:/aws/lambda/${var.environment}-traffic-gen-ap-southeast-2:*"
      },
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:PutMetricData"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "cloudwatch:namespace" = "TrafficGenerator"
          }
        }
      }
    ]
  })
}

resource "aws_cloudwatch_log_group" "lambda_ap_southeast_2" {
  provider          = aws.ap_southeast_2
  name              = "/aws/lambda/${var.environment}-traffic-gen-ap-southeast-2"
  retention_in_days = var.log_retention_days

  tags = {
    Name        = "${var.environment}-traffic-gen-logs-ap-southeast-2"
    Environment = var.environment
    Region      = "ap-southeast-2"
  }
}

resource "aws_lambda_function" "traffic_gen_ap_southeast_2" {
  provider         = aws.ap_southeast_2
  function_name    = "${var.environment}-traffic-gen-ap-southeast-2"
  role             = aws_iam_role.lambda_role_ap_southeast_2.arn
  handler          = "traffic_generator.lambda_handler"
  runtime          = "python3.11"
  timeout          = var.lambda_timeout
  memory_size      = var.lambda_memory
  filename         = data.archive_file.traffic_generator.output_path
  source_code_hash = data.archive_file.traffic_generator.output_base64sha256

  environment {
    variables = {
      API_ENDPOINT              = var.api_endpoint
      AUTH_HEADER = var.auth_header
      TRAFFIC_PROFILE           = "mixed"
      ENABLE_CLOUDWATCH_METRICS = var.enable_cloudwatch_metrics ? "true" : "false"
    }
  }

  depends_on = [
    aws_cloudwatch_log_group.lambda_ap_southeast_2,
    aws_iam_role_policy.lambda_policy_ap_southeast_2
  ]

  tags = {
    Name        = "${var.environment}-traffic-gen-ap-southeast-2"
    Environment = var.environment
    Region      = "ap-southeast-2"
  }
}

resource "aws_cloudwatch_event_rule" "trigger_ap_southeast_2" {
  provider            = aws.ap_southeast_2
  name                = "${var.environment}-traffic-gen-schedule-ap-southeast-2"
  description         = "Trigger traffic generator in ap-southeast-2"
  schedule_expression = var.traffic_schedule

  tags = {
    Name        = "${var.environment}-traffic-gen-schedule-ap-southeast-2"
    Environment = var.environment
    Region      = "ap-southeast-2"
  }
}

resource "aws_cloudwatch_event_target" "lambda_ap_southeast_2" {
  provider  = aws.ap_southeast_2
  rule      = aws_cloudwatch_event_rule.trigger_ap_southeast_2.name
  target_id = "lambda"
  arn       = aws_lambda_function.traffic_gen_ap_southeast_2.arn
}

resource "aws_lambda_permission" "eventbridge_ap_southeast_2" {
  provider      = aws.ap_southeast_2
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.traffic_gen_ap_southeast_2.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.trigger_ap_southeast_2.arn
}