#!/bin/bash

set -e

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

echo -e "${GREEN}Setting up local Redis for Docmost...${NC}"

# Check if Docker is running
if ! docker info > /dev/null 2>&1; then
    echo -e "${RED}Error: Docker is not running. Please start Docker and try again.${NC}"
    exit 1
fi

# Check if Redis container already exists
if docker ps -a --format '{{.Names}}' | grep -q "^docmost-redis$"; then
    echo -e "${YELLOW}Redis container already exists${NC}"
    read -p "Do you want to remove and recreate it? (y/n) " -n 1 -r
    echo
    if [[ $REPLY =~ ^[Yy]$ ]]; then
        echo -e "${GREEN}Stopping and removing existing Redis container...${NC}"
        docker stop docmost-redis 2>/dev/null || true
        docker rm docmost-redis 2>/dev/null || true
    else
        echo -e "${GREEN}Starting existing Redis container...${NC}"
        docker start docmost-redis
        docker ps --filter name=docmost-redis --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
        echo ""
        echo -e "${GREEN}Redis is running at: redis://localhost:6379${NC}"
        exit 0
    fi
fi

# Ask if user wants password protection
read -p "Do you want to set a password for Redis? (y/n) " -n 1 -r
echo
if [[ $REPLY =~ ^[Yy]$ ]]; then
    read -sp "Enter Redis password: " REDIS_PASSWORD
    echo
    export REDIS_PASSWORD
    REDIS_URL="redis://:${REDIS_PASSWORD}@localhost:6379"
else
    REDIS_URL="redis://localhost:6379"
    unset REDIS_PASSWORD
fi

# Start Redis container
echo -e "${GREEN}Starting Redis container...${NC}"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$SCRIPT_DIR"
docker-compose -f redis-compose.yml up -d

# Wait for Redis to be ready
echo -e "${GREEN}Waiting for Redis to be ready...${NC}"
timeout=30
counter=0
while ! docker exec docmost-redis redis-cli ping > /dev/null 2>&1; do
    if [ $counter -ge $timeout ]; then
        echo -e "${RED}Error: Redis failed to start within ${timeout} seconds${NC}"
        exit 1
    fi
    sleep 1
    counter=$((counter + 1))
done

echo -e "${GREEN}Redis is running successfully!${NC}"
echo ""
docker ps --filter name=docmost-redis --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
echo ""
echo -e "${GREEN}Connection details:${NC}"
echo -e "  Redis URL: ${REDIS_URL}"
echo ""
echo -e "${YELLOW}Add this to your .env.gcp file:${NC}"
echo "REDIS_URL=${REDIS_URL}"
echo ""
echo -e "${GREEN}To stop Redis: docker stop docmost-redis${NC}"
echo -e "${GREEN}To start Redis: docker start docmost-redis${NC}"
echo -e "${GREEN}To view logs: docker logs -f docmost-redis${NC}"

