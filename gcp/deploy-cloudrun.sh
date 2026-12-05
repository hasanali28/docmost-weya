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
SERVICE_NAME="docmost"
IMAGE_NAME="gcr.io/${PROJECT_ID}/docmost"

# Load environment variables from .env.gcp file if it exists
if [ -f ".env.gcp" ]; then
    echo -e "${GREEN}Loading environment variables from .env.gcp${NC}"
    export $(cat .env.gcp | grep -v '^#' | xargs)
fi

# Check required environment variables
if [ -z "$DATABASE_URL" ]; then
    echo -e "${RED}Error: DATABASE_URL is not set${NC}"
    echo "Please set DATABASE_URL in .env.gcp or export it"
    exit 1
fi

if [ -z "$REDIS_URL" ]; then
    echo -e "${RED}Error: REDIS_URL is not set${NC}"
    echo "Please set REDIS_URL in .env.gcp or export it"
    exit 1
fi

if [ -z "$APP_SECRET" ]; then
    echo -e "${RED}Error: APP_SECRET is not set${NC}"
    echo "Please set APP_SECRET in .env.gcp or export it (minimum 32 characters)"
    exit 1
fi

if [ -z "$APP_URL" ]; then
    echo -e "${YELLOW}Warning: APP_URL is not set, using default${NC}"
    APP_URL="https://${SERVICE_NAME}-${PROJECT_ID}.a.run.app"
fi

# Set GCP project
echo -e "${GREEN}Setting GCP project to ${PROJECT_ID}${NC}"
gcloud config set project ${PROJECT_ID}

# Authenticate with service account if key file exists
if [ -f "test-kubernetes-cluster-469501-cea16e6a8434.json" ]; then
    echo -e "${GREEN}Authenticating with service account${NC}"
    gcloud auth activate-service-account --key-file=test-kubernetes-cluster-469501-cea16e6a8434.json
fi

# Enable required APIs
echo -e "${GREEN}Enabling required GCP APIs...${NC}"
gcloud services enable cloudbuild.googleapis.com
gcloud services enable run.googleapis.com
gcloud services enable containerregistry.googleapis.com

# Build and push Docker image
echo -e "${GREEN}Building Docker image...${NC}"
docker build -t ${IMAGE_NAME}:latest -f Dockerfile .

echo -e "${GREEN}Pushing Docker image to GCR...${NC}"
docker push ${IMAGE_NAME}:latest

# Deploy to Cloud Run
echo -e "${GREEN}Deploying to Cloud Run...${NC}"
gcloud run deploy ${SERVICE_NAME} \
    --image ${IMAGE_NAME}:latest \
    --platform managed \
    --region ${REGION} \
    --allow-unauthenticated \
    --port 3000 \
    --memory 2Gi \
    --cpu 2 \
    --min-instances 1 \
    --max-instances 10 \
    --set-env-vars "DATABASE_URL=${DATABASE_URL},REDIS_URL=${REDIS_URL},APP_URL=${APP_URL},APP_SECRET=${APP_SECRET}" \
    --timeout 300 \
    --concurrency 80

# Get the service URL
SERVICE_URL=$(gcloud run services describe ${SERVICE_NAME} --region ${REGION} --format 'value(status.url)')

echo -e "${GREEN}Deployment complete!${NC}"
echo -e "${GREEN}Service URL: ${SERVICE_URL}${NC}"


