#!/bin/bash

# ========================================
# Traffic Generators Deployment Script
# Deploys Lambda-based traffic simulators to 4 AWS regions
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
TRAFFIC_GEN_DIR="$PROJECT_ROOT/traffic-generators"
REGIONS=("us-west-2" "eu-west-2" "eu-west-3" "ap-southeast-2")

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
    check_command "python3"
    check_command "pip3"
    check_command "zip"
    
    if ! aws sts get-caller-identity &> /dev/null; then
        log_error "AWS credentials not configured. Run 'aws configure' first."
        exit 1
    fi
    
    if [[ ! -f "$TRAFFIC_GEN_DIR/traffic_generator.py" ]]; then
        log_error "traffic_generator.py not found in $TRAFFIC_GEN_DIR"
        exit 1
    fi
    
    if [[ ! -f "$TRAFFIC_GEN_DIR/traffic-generators.tf" ]]; then
        log_error "traffic-generators.tf not found in $TRAFFIC_GEN_DIR"
        exit 1
    fi
    
    log_success "Pre-flight checks passed"
}

# ========================================
# Package Lambda Function
# ========================================

package_lambda() {
    log_info "Packaging Lambda function..."
    
    cd "$TRAFFIC_GEN_DIR"
    
    log_info "Creating deployment package (urllib3 is native to Lambda)..."
    zip traffic_generator.zip traffic_generator.py -q
    
    log_success "Lambda function packaged successfully"
}

# ========================================
# Terraform Operations
# ========================================

terraform_init() {
    log_info "Initializing Terraform..."
    
    cd "$TRAFFIC_GEN_DIR"
    
    if terraform init; then
        log_success "Terraform initialized"
    else
        log_error "Terraform initialization failed"
        exit 1
    fi
}

terraform_validate() {
    log_info "Validating Terraform configuration..."
    
    cd "$TRAFFIC_GEN_DIR"
    
    if terraform validate; then
        log_success "Terraform configuration is valid"
    else
        log_error "Terraform validation failed"
        exit 1
    fi
}

terraform_plan() {
    log_info "Creating Terraform plan..."
    
    cd "$TRAFFIC_GEN_DIR"
    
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
    
    cd "$TRAFFIC_GEN_DIR"
    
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
# Verification
# ========================================

verify_deployment() {
    log_info "Verifying deployment..."
    
    local all_success=true
    
    for region in "${REGIONS[@]}"; do
        log_info "Checking $region..."
        
        if aws lambda get-function \
            --function-name "test-traffic-gen-$region" \
            --region "$region" \
            &> /dev/null; then
            log_success "Lambda function exists in $region"
        else
            log_error "Lambda function not found in $region"
            all_success=false
        fi
        
        if aws events describe-rule \
            --name "test-traffic-gen-schedule-$region" \
            --region "$region" \
            &> /dev/null; then
            log_success "EventBridge rule configured in $region"
        else
            log_error "EventBridge rule not found in $region"
            all_success=false
        fi
    done
    
    if [[ "$all_success" == true ]]; then
        log_success "All deployments verified successfully"
        return 0
    else
        log_error "Some deployments failed verification"
        return 1
    fi
}

# ========================================
# Test Deployment
# ========================================

test_lambda() {
    log_info "Testing Lambda functions..."
    
    for region in "${REGIONS[@]}"; do
        log_info "Testing $region..."
        
        if aws lambda invoke \
            --function-name "test-traffic-gen-$region" \
            --region "$region" \
            /tmp/response_"$region".json \
            --log-type Tail \
            --query 'StatusCode' \
            &> /dev/null; then
            
            if grep -q '"statusCode": 200' /tmp/response_"$region".json; then
                log_success "Traffic generator in $region is working"
                
                total_requests=$(grep -o '"total_requests": [0-9]*' /tmp/response_"$region".json | grep -o '[0-9]*')
                successful=$(grep -o '"successful_requests": [0-9]*' /tmp/response_"$region".json | grep -o '[0-9]*')
                
                echo "  → Total requests: $total_requests, Successful: $successful"
            else
                log_warning "Traffic generator in $region returned non-200 status"
            fi
        else
            log_error "Failed to invoke Lambda in $region"
        fi
        
        rm -f /tmp/response_"$region".json
    done
}

# ========================================
# Display Summary
# ========================================

display_summary() {
    echo ""
    echo "=========================================="
    echo "  Deployment Summary"
    echo "=========================================="
    echo ""
    
    cd "$TRAFFIC_GEN_DIR"
    
    if terraform output -json > /dev/null 2>&1; then
        log_info "Deployed regions:"
        for region in "${REGIONS[@]}"; do
            echo "  • $region"
        done
        
        echo ""
        log_info "Monitoring Commands:"
        echo ""
        echo "  # View logs from all regions:"
        echo "  for region in ${REGIONS[@]}; do"
        echo "    aws logs tail /aws/lambda/test-traffic-gen-\$region --region \$region --follow"
        echo "  done"
        echo ""
        echo "  # Test a specific region:"
        echo "  aws lambda invoke \\"
        echo "    --function-name test-traffic-gen-us-west-2 \\"
        echo "    --region us-west-2 \\"
        echo "    response.json"
        echo ""
        log_info "Cleanup Command:"
        echo "  cd $TRAFFIC_GEN_DIR && terraform destroy"
        echo ""
    fi
}

# ========================================
# Main Execution
# ========================================

main() {
    echo ""
    echo "=========================================="
    echo "  Traffic Generators Deployment"
    echo "=========================================="
    echo ""
    
    preflight_checks
    echo ""
    
    read -p "$(echo -e ${YELLOW}Continue with deployment? [y/N]:${NC}) " -n 1 -r
    echo ""
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_warning "Deployment cancelled by user"
        exit 0
    fi
    
    echo ""
    
    package_lambda
    echo ""
    
    terraform_init
    echo ""
    
    terraform_validate
    echo ""
    
    terraform_plan
    echo ""
    
    read -p "$(echo -e ${YELLOW}Apply this plan? [y/N]:${NC}) " -n 1 -r
    echo ""
    
    if [[ ! $REPLY =~ ^[Yy]$ ]]; then
        log_warning "Deployment cancelled by user"
        cd "$TRAFFIC_GEN_DIR"
        rm -f tfplan
        exit 0
    fi
    
    echo ""
    
    terraform_apply
    echo ""
    
    verify_deployment
    echo ""
    
    log_info "Would you like to test the Lambda functions now?"
    read -p "$(echo -e ${YELLOW}Test Lambda functions? [y/N]:${NC}) " -r
    echo ""
    
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        test_lambda
        echo ""
    fi
    
    display_summary
    
    log_success "Deployment complete!"
    echo ""
}

# ========================================
# Run Script
# ========================================

trap 'log_error "Script interrupted"; exit 1' INT TERM

main "$@"