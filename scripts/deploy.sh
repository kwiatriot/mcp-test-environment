#!/bin/bash
# Simplified deployment script

set -e

echo "🚀 Deploying Test Environment"

# Configuration
REGION="us-east-1"
ACCOUNT_ID=$(aws sts get-caller-identity --query Account --output text)

# Step 1: Deploy infrastructure with Terraform
echo "📦 Deploying infrastructure..."
cd terraform
terraform init
terraform apply -auto-approve
cd ..

# Step 2: Build and push Docker image
echo "🐳 Building Docker image..."
cd test-api
ECR_URL=$(cd ../terraform && terraform output -raw ecr_repository_url)

# Build image
docker build -t test-api .

# Login to ECR
aws ecr get-login-password --region $REGION | \
    docker login --username AWS --password-stdin ${ECR_URL}

# Tag and push
docker tag test-api:latest ${ECR_URL}:latest
docker push ${ECR_URL}:latest

# Step 3: Update ECS service
echo "🔄 Updating ECS service..."
CLUSTER_NAME=$(cd ../terraform && terraform output -raw ecs_cluster_name)
aws ecs update-service \
    --cluster $CLUSTER_NAME \
    --service test-api-service \
    --force-new-deployment \
    --region $REGION

echo "✅ Deployment complete!"
echo ""
echo "Next steps:"
echo "1. Configure Cloudflare DNS with ALB endpoint"
echo "2. Validate ACM certificate"
echo "3. Test API at https://$(cd terraform && terraform output -raw api_domain)/health"