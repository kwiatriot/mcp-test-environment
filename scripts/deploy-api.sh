#!/bin/bash

# ========================================
# Test API Deployment Script
# Deploys Test API infrastructure and application
# ========================================

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

# Configuration
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
TEST_API_DIR="$PROJECT_ROOT/test-api"
AWS_REGION="${AWS_REGION:-us-west-2}"

# ========================================
# Helper Functions
# ========================================

log_info() {
    echo -e "${BLUE}ℹ${NC} $1"
}

log_success() {
    echo -e "${GREEN}✅${NC} $1"
}

log_warning() {
    echo -e "${YELLOW}⚠${NC} $1"
}

log_error() {
    echo -e "${RED}❌${NC} $1"
}

check_command() {
    if ! command -v "$1" &> /dev/null; then
        log_error "$1 is not installed. Please install it first."
        exit 1
    fi
}

# ========================================
# Pre-flight Checks
# ========================================

preflight_checks() {
    log_info "Running pre-flight checks..."
    
    check_command "aws"
    check_command "terraform"
    check_command "docker"
    check_command "jq"
    
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS credentials not configured. Run 'aws configure' first."
        exit 1
    fi
    
    if [[ ! -f "$TEST_API_DIR/app.py" ]]; then
        log_error "app.py not found in $TEST_API_DIR"
        exit 1
    fi
    
    if [[ ! -f "$TEST_API_DIR/Dockerfile" ]]; then
        log_error "Dockerfile not found in $TEST_API_DIR"
        exit 1
    fi
    
    if [[ ! -f "$TEST_API_DIR/main.tf" ]]; then
        log_error "main.tf not found in $TEST_API_DIR"
        exit 1
    fi
    
    if [[ ! -f "$TEST_API_DIR/terraform.tfvars.json" ]]; then
        log_error "terraform.tfvars.json not found in $TEST_API_DIR"
        log_error "Copy terraform.tfvars.example to terraform.tfvars.json and configure it"
        exit 1
    fi
    
    # Verify Docker daemon is running
    if ! docker info &> /dev/null; then
        log_error "Docker daemon is not running. Please start Docker."
        exit 1
    fi

    # Check if buildx is available
    if ! docker buildx version &> /dev/null; then
        log_error "docker buildx is not available. Please enable it in Docker Desktop."
        exit 1
    fi
    
    log_success "Pre-flight checks passed"
}

# ========================================
# Terraform Operations
# ========================================

terraform_init() {
    log_info "Initializing Terraform..."
    
    cd "$TEST_API_DIR"
    
    if terraform init; then
        log_success "Terraform initialized"
    else
        log_error "Terraform initialization failed"
        exit 1
    fi
}

terraform_validate() {
    log_info "Validating Terraform configuration..."
    
    cd "$TEST_API_DIR"
    
    if terraform validate; then
        log_success "Terraform configuration is valid"
    else
        log_error "Terraform validation failed"
        exit 1
    fi
}

terraform_plan() {
    log_info "Creating Terraform plan..."
    
    cd "$TEST_API_DIR"
    
    if terraform plan -out=tfplan; then
        log_success "Terraform plan created"
        echo ""
        log_warning "Review the plan above carefully before proceeding"
        echo ""
    else
        log_error "Terraform plan failed"
        exit 1
    fi
}

terraform_apply() {
    log_info "Applying Terraform configuration..."
    
    cd "$TEST_API_DIR"
    
    if terraform apply tfplan; then
        log_success "Infrastructure deployed successfully"
        rm -f tfplan
    else
        log_error "Terraform apply failed"
        rm -f tfplan
        exit 1
    fi
}

# ========================================
# Docker Operations
# ========================================

build_docker_image() {
    log_info "Building Docker image..."
    
    cd "$TEST_API_DIR"
    
    if docker buildx build --platform linux/arm64 -t test-api:latest . --load ; then
        log_success "Docker image built successfully"
    else
        log_error "Docker build failed"
        exit 1
    fi
    
    # Get image size
    IMAGE_SIZE=$(docker images test-api:latest --format "{{.Size}}")
    log_info "Image size: $IMAGE_SIZE"
}

scan_docker_image() {
    log_info "Scanning Docker image for vulnerabilities (optional)..."
    
    if command -v trivy &> /dev/null; then
        if trivy image --severity HIGH,CRITICAL test-api:latest; then
            log_success "Image scan completed"
        else
            log_warning "Vulnerabilities found in image"
            read -p "$(echo -e ${YELLOW}Continue anyway? [y/N]:${NC}) " -r
            echo ""
            if [[ ! $REPLY =~ ^[Yy]$ ]]; then
                log_error "Deployment cancelled"
                exit 1
            fi
        fi
    else
        log_warning "Trivy not installed, skipping vulnerability scan"
        log_info "Install trivy for security scanning: https://github.com/aquasecurity/trivy"
    fi
}

push_to_ecr() {
    log_info "Pushing Docker image to ECR..."
    
    cd "$TEST_API_DIR"
    
    # Get ECR repository URL from Terraform output
    ECR_URL=$(terraform output -raw ecr_repository_url 2>/dev/null)
    AWS_REGION=$(echo "$ECR_URL" | cut -d'.' -f4)
    
    if [[ -z "$ECR_URL" ]]; then
        log_error "Failed to get ECR repository URL from Terraform"
        exit 1
    fi
    
    log_info "ECR Repository: $ECR_URL"
    
    # Login to ECR
    log_info "Logging in to ECR..."
    if aws ecr get-login-password --region "$AWS_REGION" | \
        docker login --username AWS --password-stdin "$ECR_URL"; then
        log_success "Logged in to ECR"
    else
        log_error "ECR login failed"
        exit 1
    fi
    
    # Tag image
    log_info "Tagging image..."
    docker tag test-api:latest "${ECR_URL}:latest"
    docker tag test-api:latest "${ECR_URL}:$(date +%Y%m%d-%H%M%S)"
    
    # Push image
    log_info "Pushing image to ECR..."
    if docker push "${ECR_URL}:latest"; then
        log_success "Image pushed successfully"
    else
        log_error "Failed to push image to ECR"
        exit 1
    fi
    
    # Push timestamped tag
    docker push "${ECR_URL}:$(date +%Y%m%d-%H%M%S)" &> /dev/null
}

# ========================================
# ECS Operations
# ========================================

update_ecs_service() {
    log_info "Updating ECS service..."
    
    cd "$TEST_API_DIR"
    
    # Get cluster and service names from Terraform
    CLUSTER_NAME=$(terraform output -raw ecs_cluster_name 2>/dev/null)
    SERVICE_NAME=$(terraform output -raw ecs_service_name 2>/dev/null)
    
    if [[ -z "$CLUSTER_NAME" ]] || [[ -z "$SERVICE_NAME" ]]; then
        log_error "Failed to get ECS cluster/service names from Terraform"
        exit 1
    fi
    
    log_info "Cluster: $CLUSTER_NAME"
    log_info "Service: $SERVICE_NAME"
    
    # Force new deployment
    if aws ecs update-service \
        --cluster "$CLUSTER_NAME" \
        --service "$SERVICE_NAME" \
        --force-new-deployment \
        --region "$AWS_REGION" \
        --output json > /dev/null; then
        log_success "ECS service update initiated"
    else
        log_error "Failed to update ECS service"
        exit 1
    fi
}

wait_for_deployment() {
    log_info "Waiting for ECS service to stabilize..."
    
    cd "$TEST_API_DIR"
    
    CLUSTER_NAME=$(terraform output -raw ecs_cluster_name 2>/dev/null)
    SERVICE_NAME=$(terraform output -raw ecs_service_name 2>/dev/null)
    
    log_info "This may take 2-3 minutes..."
    
    if aws ecs wait services-stable \
        --cluster "$CLUSTER_NAME" \
        --services "$SERVICE_NAME" \
        --region "$AWS_REGION"; then
        log_success "ECS service is stable"
    else
        log_warning "Service stabilization wait timed out or failed"
        log_warning "Check ECS console for task status"
    fi
}

# ========================================
# Verification
# ========================================

verify_deployment() {
    log_info "Verifying deployment..."
    
    cd "$TEST_API_DIR"
    
    # Get outputs
    API_URL=$(terraform output -raw test_api_url 2>/dev/null)
    ALB_DNS=$(terraform output -raw alb_dns_name 2>/dev/null)
    CLUSTER_NAME=$(terraform output -raw ecs_cluster_name 2>/dev/null)
    SERVICE_NAME=$(terraform output -raw ecs_service_name 2>/dev/null)
    
    # Check ECS service
    log_info "Checking ECS service status..."
    RUNNING_TASKS=$(aws ecs describe-services \
        --cluster "$CLUSTER_NAME" \
        --services "$SERVICE_NAME" \
        --region "$AWS_REGION" \
        --query 'services[0].runningCount' \
        --output text)
    
    DESIRED_TASKS=$(aws ecs describe-services \
        --cluster "$CLUSTER_NAME" \
        --services "$SERVICE_NAME" \
        --region "$AWS_REGION" \
        --query 'services[0].desiredCount' \
        --output text)
    
    if [[ "$RUNNING_TASKS" == "$DESIRED_TASKS" ]]; then
        log_success "ECS tasks: $RUNNING_TASKS/$DESIRED_TASKS running"
    else
        log_warning "ECS tasks: $RUNNING_TASKS/$DESIRED_TASKS running"
    fi
    
    # Check target health
    log_info "Checking ALB target health..."
    TARGET_GROUP_ARN=$(terraform output -raw target_group_arn 2>/dev/null)
    
    HEALTHY_TARGETS=$(aws elbv2 describe-target-health \
        --target-group-arn "$TARGET_GROUP_ARN" \
        --region "$AWS_REGION" \
        --query 'length(TargetHealthDescriptions[?TargetHealth.State==`healthy`])' \
        --output text)
    
    if [[ "$HEALTHY_TARGETS" -gt 0 ]]; then
        log_success "Healthy targets: $HEALTHY_TARGETS"
    else
        log_warning "No healthy targets yet (may take a few minutes)"
    fi
    
    log_success "Deployment verification complete"
}

# ========================================
# Display Summary
# ========================================

display_summary() {
    cd "$TEST_API_DIR"
    
    API_URL=$(terraform output -raw test_api_url 2>/dev/null)
    ALB_DNS=$(terraform output -raw alb_dns_name 2>/dev/null)
    ECR_URL=$(terraform output -raw ecr_repository_url 2>/dev/null)
    CLUSTER_NAME=$(terraform output -raw ecs_cluster_name 2>/dev/null)
    SERVICE_NAME=$(terraform output -raw ecs_service_name 2>/dev/null)
    
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo -e "${GREEN}✅ Test API Deployment Complete!${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    echo -e "${BLUE}📋 Deployment Information:${NC}"
    echo ""
    echo "  API URL:        $API_URL"
    echo "  ALB DNS:        $ALB_DNS"
    echo "  ECR Repository: $ECR_URL"
    echo "  ECS Cluster:    $CLUSTER_NAME"
    echo "  ECS Service:    $SERVICE_NAME"
    echo ""
    echo -e "${YELLOW}📝 Next Steps:${NC}"
    echo ""
    echo "  1. Configure Cloudflare DNS:"
    echo "     - Add CNAME record pointing to: $ALB_DNS"
    echo "     - Enable Cloudflare proxy (orange cloud)"
    echo ""
    echo "  2. Validate ACM Certificate:"
    echo "     - Add DNS validation records to Cloudflare"
    echo "     - Run: terraform output certificate_validation_records"
    echo ""
    echo "  3. Test the API:"
    echo "     - Health check: curl https://$API_URL/health"
    echo "     - API docs: https://$API_URL/docs"
    echo ""
    echo "  4. Monitor deployment:"
    echo "     - ECS Console: https://console.aws.amazon.com/ecs"
    echo "     - CloudWatch Logs: https://console.aws.amazon.com/cloudwatch"
    echo ""
    echo -e "${BLUE}🔍 Useful Commands:${NC}"
    echo ""
    echo "  Check service status:"
    echo "    aws ecs describe-services --cluster $CLUSTER_NAME --services $SERVICE_NAME"
    echo ""
    echo "  View logs:"
    echo "    aws logs tail /ecs/test-test-api --follow"
    echo ""
    echo "  Force redeploy:"
    echo "    ./scripts/deploy-api.sh --skip-terraform"
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
}

# ========================================
# Main Execution
# ========================================

main() {
    local SKIP_TERRAFORM=false
    local SKIP_DOCKER=false
    local SKIP_SCAN=false
    
    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case $1 in
            --skip-terraform)
                SKIP_TERRAFORM=true
                shift
                ;;
            --skip-docker)
                SKIP_DOCKER=true
                shift
                ;;
            --skip-scan)
                SKIP_SCAN=true
                shift
                ;;
            --help)
                echo "Usage: $0 [OPTIONS]"
                echo ""
                echo "Options:"
                echo "  --skip-terraform    Skip Terraform deployment (only update Docker/ECS)"
                echo "  --skip-docker       Skip Docker build/push (only update infrastructure)"
                echo "  --skip-scan         Skip Docker image vulnerability scanning"
                echo "  --help              Show this help message"
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                echo "Run '$0 --help' for usage information"
                exit 1
                ;;
        esac
    done
    
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo -e "${GREEN}🚀 Test API Deployment${NC}"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    
    preflight_checks
    echo ""
    
    if [[ "$SKIP_TERRAFORM" == false ]]; then
        terraform_init
        echo ""
        
        terraform_validate
        echo ""
        
        terraform_plan
        
        read -p "$(echo -e ${YELLOW}Apply Terraform plan? [y/N]:${NC}) " -r
        echo ""
        
        if [[ ! $REPLY =~ ^[Yy]$ ]]; then
            log_warning "Deployment cancelled by user"
            cd "$TEST_API_DIR"
            rm -f tfplan
            exit 0
        fi
        
        terraform_apply
        echo ""
    else
        log_info "Skipping Terraform deployment"
        echo ""
    fi
    
    if [[ "$SKIP_DOCKER" == false ]]; then
        build_docker_image
        echo ""
        
        if [[ "$SKIP_SCAN" == false ]]; then
            scan_docker_image
            echo ""
        fi
        
        push_to_ecr
        echo ""
        
        update_ecs_service
        echo ""
        
        wait_for_deployment
        echo ""
    else
        log_info "Skipping Docker build and push"
        echo ""
    fi
    
    verify_deployment
    echo ""
    
    display_summary
    
    log_success "Deployment script completed successfully! 🎉"
    echo ""
}

# ========================================
# Run Script
# ========================================

trap 'log_error "Script interrupted"; exit 1' INT TERM

main "$@"