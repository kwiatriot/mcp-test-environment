# Traffic Generators - Multi-Region Setup

## 🎯 Purpose

Deploy Lambda-based traffic generators across 4 AWS regions to simulate realistic API traffic for testing VPC Flow Logs and Cloudflare telemetry integration.

## 🌍 Deployed Regions

- 🇺🇸 **us-west-2** (Oregon) - West Coast US traffic
- 🇬🇧 **eu-west-2** (London) - UK/European traffic
- 🇫🇷 **eu-west-3** (Paris) - Continental European traffic
- 🇦🇺 **ap-southeast-2** (Sydney) - Asia-Pacific traffic

## 📁 File Structure

```
lambda/
├── README.md                      # This file
├── traffic-generators.tf          # Terraform configuration (all 4 regions)
├── terraform.tfvars               # Configuration values
├── traffic_generator.py           # Lambda function code
├── deploy-traffic-generators.sh   # Automated deployment script
└── traffic_generator.zip          # (Generated during deployment)
```

## ⚡ Quick Start

### Option 1: Automated Deployment (Recommended)

```bash
# Make the script executable
chmod +x deploy-traffic-generators.sh

# Run the deployment
./deploy-traffic-generators.sh
```

The script will:
1. ✅ Run pre-flight checks
2. 📦 Package the Lambda function with dependencies
3. 🔧 Initialize and validate Terraform
4. 📋 Show you the deployment plan
5. 🚀 Deploy to all 4 regions
6. ✔️ Verify the deployment
7. 🧪 Optionally test each Lambda function

### Option 2: Manual Deployment

```bash
# 1. Update configuration
nano terraform.tfvars  # Set your API endpoint

# 2. Package Lambda function
mkdir -p package && cd package
pip3 install requests -t .
cp ../traffic_generator.py .
zip -r ../traffic_generator.zip .
cd .. && rm -rf package

# 3. Initialize Terraform
terraform init

# 4. Review the plan
terraform plan

# 5. Deploy
terraform apply

# 6. Verify
terraform output
```

## 🔧 Configuration

### Required Settings

Edit `terraform.tfvars`:

```hcl
# REQUIRED: Update with your API endpoint
api_endpoint = "https://api.yourdomain.com"

# OPTIONAL: Customize these as needed
environment              = "test"
traffic_schedule         = "rate(5 minutes)"
lambda_timeout          = 300
lambda_memory           = 256
enable_cloudwatch_metrics = true
log_retention_days      = 7
```

### Environment Variables (Alternative)

Instead of modifying `terraform.tfvars`, use environment variables:

```bash
export TF_VAR_api_endpoint="https://api.yourdomain.com"
export TF_VAR_traffic_schedule="rate(10 minutes)"
terraform apply
```

## 🧪 Testing

### Test Individual Region

```bash
# Test us-west-2
aws lambda invoke \
  --function-name test-traffic-gen-us-west-2 \
  --region us-west-2 \
  response.json && cat response.json
```

### Test All Regions

```bash
for region in us-west-2 eu-west-2 eu-west-3 ap-southeast-2; do
  echo "Testing $region..."
  aws lambda invoke \
    --function-name test-traffic-gen-$region \
    --region $region \
    response.json
  cat response.json | jq .
  echo ""
done
```

### View Logs

```bash
# Follow logs for us-west-2
aws logs tail /aws/lambda/test-traffic-gen-us-west-2 \
  --region us-west-2 \
  --follow

# View last 10 minutes of logs from all regions
for region in us-west-2 eu-west-2 eu-west-3 ap-southeast-2; do
  echo "=== $region ==="
  aws logs tail /aws/lambda/test-traffic-gen-$region \
    --region $region \
    --since 10m
  echo ""
done
```

## 📊 Monitoring

### CloudWatch Metrics

View custom metrics:

```bash
# Total requests across all regions (last hour)
for region in us-west-2 eu-west-2 eu-west-3 ap-southeast-2; do
  aws cloudwatch get-metric-statistics \
    --namespace TrafficGenerator \
    --metric-name TotalRequests \
    --dimensions Name=Region,Value=$region \
    --start-time $(date -u -d '1 hour ago' +%Y-%m-%dT%H:%M:%S) \
    --end-time $(date -u +%Y-%m-%dT%H:%M:%S) \
    --period 300 \
    --statistics Sum \
    --region $region
done
```

### CloudWatch Insights Query

Run this in CloudWatch Logs Insights:

```
fields @timestamp, @message
| filter @message like /Traffic generation complete/
| parse @message /"region": "*"/ as region
| parse @message /"total_requests": *,/ as total_requests
| parse @message /"successful_requests": *,/ as successful_requests
| stats sum(total_requests) as total, sum(successful_requests) as successful by region
```

### X-Ray Traces

View distributed tracing:

```bash
# Get trace summaries for us-west-2
aws xray get-trace-summaries \
  --start-time $(date -u -d '1 hour ago' +%s) \
  --end-time $(date -u +%s) \
  --region us-west-2
```

## 🎛️ Traffic Profiles

The Lambda function supports different traffic patterns via the `TRAFFIC_PROFILE` environment variable:

### Available Profiles

1. **normal** - Simulates typical user browsing
   - Page visits with realistic delays
   - Sequential navigation patterns
   - Moderate request rate

2. **aggressive** - High-volume API testing
   - Rapid-fire requests
   - Minimal delays between calls
   - Tests rate limiting

3. **attack** - WAF testing patterns
   - SQL injection attempts
   - XSS payloads
   - Brute force patterns
   - Rate limit violations

4. **mixed** (default) - Combination of all patterns
   - Most realistic for testing
   - Includes all traffic types

### Customize Per Region

Edit `traffic-generators.tf` to set different profiles:

```hcl
# us-west-2: Mixed traffic
resource "aws_lambda_function" "traffic_gen_us_west_2" {
  environment {
    variables = {
      TRAFFIC_PROFILE = "mixed"
    }
  }
}

# eu-west-2: Normal browsing only
resource "aws_lambda_function" "traffic_gen_eu_west_2" {
  environment {
    variables = {
      TRAFFIC_PROFILE = "normal"
    }
  }
}

# eu-west-3: Attack patterns (WAF testing)
resource "aws_lambda_function" "traffic_gen_eu_west_3" {
  environment {
    variables = {
      TRAFFIC_PROFILE = "attack"
    }
  }
}

# ap-southeast-2: Aggressive API testing
resource "aws_lambda_function" "traffic_gen_ap_southeast_2" {
  environment {
    variables = {
      TRAFFIC_PROFILE = "aggressive"
    }
  }
}
```

Then apply: `terraform apply`

## 🔐 Security Features

### Implemented Controls

- ✅ **Least Privilege IAM**: Minimal permissions with specific resource ARNs
- ✅ **CloudWatch Namespace Restriction**: Metrics limited to `TrafficGenerator`
- ✅ **X-Ray Tracing**: Request tracing for debugging
- ✅ **Log Retention**: Configurable retention periods (default 7 days)

### Additional Hardening Options

#### Deploy in VPC

Add VPC configuration to Lambda functions:

```hcl
vpc_config {
  subnet_ids         = ["subnet-xxx", "subnet-yyy"]
  security_group_ids = ["sg-xxx"]
}
```

#### Add Resource Tags

All resources include tags for compliance:

```hcl
tags = {
  Name        = "traffic-gen-${region}"
  Environment = var.environment
  Region      = "${region}"
  Purpose     = "traffic-generation"
  CostCenter  = "Engineering"
}
```

## 💰 Cost Analysis

### Monthly Costs (per region)

| Service | Usage | Cost |
|---------|-------|------|
| Lambda Executions | 8,640 invocations | Free (within free tier) |
| Lambda Compute | 10.5 GB-seconds | ~$0.20 |
| CloudWatch Logs | 43 MB ingestion + storage | ~$0.50 |
| X-Ray | Traces | ~$0.30 |
| **Total per region** | | **~$1.00** |

### Total Monthly Cost: ~$4-8 for all 4 regions

### Cost Optimization Tips

1. **Reduce frequency**: Change to `rate(15 minutes)` → Save 67%
2. **Lower log retention**: Use 3 days instead of 7 → Save 50% on storage
3. **Disable X-Ray**: Remove tracing → Save $1.20/month
4. **Use shorter timeout**: Reduce to 60s → Save compute costs

```hcl
# Optimized for cost
traffic_schedule   = "rate(15 minutes)"  # Was 5 minutes
log_retention_days = 3                    # Was 7
lambda_timeout     = 60                   # Was 300
```

## 🔄 Updates and Maintenance

### Update Lambda Code

```bash
# 1. Modify traffic_generator.py
vi traffic_generator.py

# 2. Repackage
./deploy-traffic-generators.sh  # Automated
# OR
rm traffic_generator.zip
# ... manual packaging steps ...

# 3. Apply changes
terraform apply
```

### Change Schedule

```bash
# Edit terraform.tfvars
nano terraform.tfvars
# Change: traffic_schedule = "rate(10 minutes)"

# Apply
terraform apply
```

### Update Dependencies

```bash
# Update requests library
pip3 install --upgrade requests -t package/
cd package && zip -r ../traffic_generator.zip .
cd .. && terraform apply
```

## 🗑️ Cleanup

### Complete Removal

```bash
# Remove all infrastructure
terraform destroy

# Confirm by typing: yes
```

This removes:
- All 4 Lambda functions
- IAM roles and policies
- CloudWatch Log Groups
- EventBridge rules and targets

### Selective Removal

To remove a specific region, comment it out in `traffic-generators.tf` and run:

```bash
terraform apply
```

## 🐛 Troubleshooting

### Lambda Not Executing

**Problem**: EventBridge not triggering Lambda

```bash
# Check rule state
aws events describe-rule \
  --name test-traffic-gen-schedule-us-west-2 \
  --region us-west-2

# Ensure "State": "ENABLED"
```

**Solution**: Enable the rule if disabled:

```bash
aws events enable-rule \
  --name test-traffic-gen-schedule-us-west-2 \
  --region us-west-2
```

### API Connection Failures

**Problem**: Lambda can't reach API endpoint

```bash
# Check Lambda logs
aws logs tail /aws/lambda/test-traffic-gen-us-west-2 \
  --region us-west-2 \
  --follow
```

**Common causes**:
- Wrong API endpoint in terraform.tfvars
- API is down or blocking requests
- DNS resolution issues
- SSL/TLS certificate problems

**Solution**: Test API connectivity:

```bash
curl -v https://your-api-endpoint.com/health
```

### Permission Errors

**Problem**: Lambda lacks necessary permissions

```bash
# View Lambda role
aws iam get-role \
  --role-name test-traffic-gen-role-us-west-2 \
  --query 'Role.AssumeRolePolicyDocument'
```

**Solution**: Check IAM policy attachments:

```bash
aws iam list-attached-role-policies \
  --role-name test-traffic-gen-role-us-west-2
```

### Package Too Large

**Problem**: Deployment package exceeds Lambda limits

**Solution**: Use Lambda layers:

```bash
# Create layer with requests library
mkdir -p python
pip3 install requests -t python/
zip -r requests-layer.zip python/

# Upload as layer
aws lambda publish-layer-version \
  --layer-name requests-lib \
  --zip-file fileb://requests-layer.zip \
  --compatible-runtimes python3.11 \
  --region us-west-2
```

## 📚 Additional Resources

- [AWS Lambda Best Practices](https://docs.aws.amazon.com/lambda/latest/dg/best-practices.html)
- [EventBridge Scheduler](https://docs.aws.amazon.com/eventbridge/latest/userguide/eb-create-rule-schedule.html)
- [CloudWatch Logs Encryption](https://docs.aws.amazon.com/AmazonCloudWatch/latest/logs/encrypt-log-data-kms.html)
- [Terraform AWS Provider](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)

## 🤝 Contributing

To add more regions:

1. Copy one of the region blocks in `traffic-generators.tf`
2. Update provider alias and region name
3. Update all resource names with new region
4. Add region to `REGIONS` array in deploy script
5. Run `terraform apply`

## 📧 Support

For issues or questions:
1. Check troubleshooting section above
2. Review CloudWatch Logs for errors
3. Verify Terraform state: `terraform show`
4. Check AWS service health dashboard

---

**Last Updated**: 2025-10-11  
**Version**: 1.0.0  
**Regions**: 4 (us-west-2, eu-west-2, eu-west-3, ap-southeast-2)