# Test API

FastAPI-based test application for generating VPC Flow Logs traffic and testing Cloudflare MCP integration.

## 📁 Directory Structure

```
test-api/
├── app.py                    # FastAPI application
├── requirements.txt          # Python dependencies
├── Dockerfile               # Container build configuration
├── main.tf                  # Terraform infrastructure
├── variables.tf             # Terraform variables
├── outputs.tf               # Terraform outputs
├── terraform.tfvars.example # Example configuration
├── terraform.tfvars         # Your configuration (gitignored)
└── README.md               # This file
```

## 🚀 Quick Start

### Prerequisites

- AWS CLI configured with valid credentials
- Terraform >= 1.6
- Docker installed and running
- Domain configured in Cloudflare

### Step 1: Configure Variables

```bash
# Copy example configuration
cp terraform.tfvars.example terraform.tfvars

# Edit with your values
nano terraform.tfvars
```

**Required configuration:**
- `api_domain` - Your domain (e.g., `api.example.com`)
- `aws_region` - AWS region (default: `us-west-2`)
- `environment` - Environment name (default: `mcp`)

### Step 2: Deploy

```bash
# From project root
./scripts/deploy-api.sh
```

The deployment script will:
1. Run pre-flight checks
2. Initialize and plan Terraform
3. Deploy infrastructure (VPC, ALB, ECS, ECR)
4. Build Docker image
5. Push to ECR
6. Update ECS service
7. Wait for deployment to stabilize

### Step 3: Configure Cloudflare

After deployment, configure Cloudflare DNS:

```bash
# Get ALB DNS name
cd test-api
terraform output alb_dns_name

# Get certificate validation records
terraform output certificate_validation_records
```

**In Cloudflare:**
1. Add CNAME record: `api.example.com` → ALB DNS name
2. Enable Cloudflare proxy (orange cloud)
3. Add ACM validation records from output above

### Step 4: Verify

```bash
# Health check
curl https://api.example.com/health

# API documentation
open https://api.example.com/docs
```

## 🔧 Configuration Options

### ECS Sizing

Adjust task resources in `terraform.tfvars`:

```hcl
ecs_task_cpu      = 256   # 0.25 vCPU (256, 512, 1024, 2048, 4096)
ecs_task_memory   = 512   # MB (must match CPU configuration)
ecs_desired_count = 2     # Number of tasks
```

### Monitoring

```hcl
log_retention_days = 7      # CloudWatch Logs retention
enable_flow_logs   = true   # Enable VPC Flow Logs to S3
```

### Security

```hcl
enable_deletion_protection = false  # Set true for production
```

## 📊 Monitoring

### CloudWatch Logs

```bash
# View live logs
aws logs tail /ecs/test-test-api --follow

# Filter by error
aws logs tail /ecs/test-test-api --filter-pattern "ERROR" --follow
```

### ECS Service Status

```bash
# Check service
aws ecs describe-services \
  --cluster test-test-api-cluster \
  --services test-test-api-service

# Check tasks
aws ecs list-tasks \
  --cluster test-test-api-cluster \
  --service test-test-api-service
```

### ALB Health

```bash
# Check target health
aws elbv2 describe-target-health \
  --target-group-arn $(terraform output -raw target_group_arn)
```

## 🔄 Updates

### Update Application Code

```bash
# Build and deploy new image
./scripts/deploy-api.sh --skip-terraform

# Or manually
cd test-api
docker build -t test-api:latest .
# ... push to ECR and update service
```

### Update Infrastructure

```bash
# Full redeployment
./scripts/deploy-api.sh

# Or manually
cd test-api
terraform plan
terraform apply
```

## 🧹 Cleanup

```bash
# Destroy all resources
cd test-api
terraform destroy

# Clean up Docker images
docker rmi test-api:latest
```

## 🔐 Security Features

- **Non-root container** - Runs as user `appuser` (UID 1000)
- **Minimal attack surface** - Slim base image
- **Encrypted storage** - ECR and S3 encryption enabled
- **Security groups** - Least-privilege network access
- **HTTPS only** - TLS 1.3 via Cloudflare and ALB
- **Image scanning** - ECR scan on push enabled
- **VPC Flow Logs** - Network monitoring enabled

## 📝 API Endpoints

- `GET /` - HTML landing page
- `GET /health` - Health check
- `GET /docs` - Interactive API documentation
- `GET /api/v1/data` - Sample data endpoint
- `POST /api/v1/process` - Data processing endpoint
- `POST /api/v1/search` - Search endpoint
- `GET /api/v1/download/{file_id}` - File download
- `POST /api/v1/login` - Authentication test
- `GET /api/v1/rate-limit-test` - Rate limiting test

## 🐛 Troubleshooting

### Tasks not starting

```bash
# Check task logs
aws ecs describe-tasks \
  --cluster test-test-api-cluster \
  --tasks $(aws ecs list-tasks --cluster test-test-api-cluster --query 'taskArns[0]' --output text)

# Check stopped tasks
aws ecs describe-tasks \
  --cluster test-test-api-cluster \
  --tasks $(aws ecs list-tasks --cluster test-test-api-cluster --desired-status STOPPED --query 'taskArns[0]' --output text)
```

### No healthy targets

```bash
# Wait 2-3 minutes for health checks
# Check container logs
aws logs tail /ecs/test-test-api --follow

# Verify security groups allow ALB → ECS on port 8080
```

### Certificate validation pending

```bash
# Get validation records
terraform output certificate_validation_records

# Add to Cloudflare DNS
# Wait up to 30 minutes for validation
```

## 💡 Tips

1. **Start small** - Use default resource sizing, scale up if needed
2. **Monitor costs** - ECS Fargate charges for vCPU and memory
3. **Use ALB access logs** - Enable for debugging traffic issues
4. **Test locally first** - Run Docker image locally before deploying
5. **Tag deployments** - Use timestamped ECR tags for rollbacks

## 🔗 Related

- [Traffic Generators](../traffic-generators/) - Lambda-based load testing
- [Deployment Script](../scripts/deploy-api.sh) - Automated deployment
- [Main Project README](../README.md) - Full project documentation