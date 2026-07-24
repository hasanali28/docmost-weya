#!/bin/bash

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Configuration
PROJECT_ID="test-kubernetes-cluster-469501"
REGION="us-central1"
INSTANCE_NAME="docmost-redis"
TIER="BASIC"  # BASIC or STANDARD_HA
SIZE="1"      # Size in GB

# Set GCP project
echo -e "${GREEN}Setting GCP project to ${PROJECT_ID}${NC}"
gcloud config set project ${PROJECT_ID}

# Authenticate with service account if key file exists
if [ -f "../test-kubernetes-cluster-469501-cea16e6a8434.json" ]; then
    echo -e "${GREEN}Authenticating with service account${NC}"
    gcloud auth activate-service-account --key-file=../test-kubernetes-cluster-469501-cea16e6a8434.json
fi

# Enable required APIs
echo -e "${GREEN}Enabling Memorystore API...${NC}"
gcloud services enable redis.googleapis.com

# Check if instance already exists
if gcloud redis instances describe ${INSTANCE_NAME} --region=${REGION} --quiet 2>/dev/null; then
    echo -e "${YELLOW}Redis instance ${INSTANCE_NAME} already exists${NC}"
    echo -e "${GREEN}Getting connection details...${NC}"
else
    echo -e "${GREEN}Creating Redis instance...${NC}"
    gcloud redis instances create ${INSTANCE_NAME} \
        --size=${SIZE} \
        --region=${REGION} \
        --tier=${TIER} \
        --redis-version=redis_7_0
fi

# Get connection details
echo -e "${GREEN}Retrieving Redis connection details...${NC}"
REDIS_HOST=$(gcloud redis instances describe ${INSTANCE_NAME} --region=${REGION} --format='value(host)')
REDIS_PORT=$(gcloud redis instances describe ${INSTANCE_NAME} --region=${REGION} --format='value(port)')

echo -e "${GREEN}Redis instance created successfully!${NC}"
echo -e "${GREEN}Connection details:${NC}"
echo -e "  Host: ${REDIS_HOST}"
echo -e "  Port: ${REDIS_PORT}"
echo -e "  Redis URL: redis://${REDIS_HOST}:${REDIS_PORT}"
echo ""
echo -e "${YELLOW}Add this to your .env.gcp file:${NC}"
echo "REDIS_URL=redis://${REDIS_HOST}:${REDIS_PORT}"
echo ""
echo -e "${YELLOW}Note: This is an internal IP. For Cloud Run, you'll need a VPC connector.${NC}"
echo -e "${YELLOW}For GKE, ensure your cluster is in the same VPC network.${NC}"


