# Local Redis Setup for Docmost

This guide helps you set up a local Redis instance for Docmost development or deployment.

## Quick Start

### Option 1: Using the Setup Script (Recommended)

```bash
cd docker
chmod +x setup-local-redis.sh
./setup-local-redis.sh
```

The script will:
- Check if Docker is running
- Create and start a Redis container
- Optionally set a password
- Provide you with the connection URL

### Option 2: Using Docker Compose

```bash
cd docker
docker-compose -f redis-compose.yml up -d
```

This starts Redis on `localhost:6379` without a password.

### Option 3: Using Docker Directly

```bash
# Start Redis without password
docker run -d \
  --name docmost-redis \
  -p 6379:6379 \
  -v redis_data:/data \
  redis:7.2-alpine \
  redis-server --appendonly yes

# Or with password
docker run -d \
  --name docmost-redis \
  -p 6379:6379 \
  -v redis_data:/data \
  redis:7.2-alpine \
  redis-server --appendonly yes --requirepass yourpassword
```

## Connection URLs

- **Without password**: `redis://localhost:6379`
- **With password**: `redis://:yourpassword@localhost:6379`

## Management Commands

```bash
# Check if Redis is running
docker ps --filter name=docmost-redis

# View logs
docker logs -f docmost-redis

# Stop Redis
docker stop docmost-redis

# Start Redis
docker start docmost-redis

# Remove Redis (data will be preserved in volume)
docker stop docmost-redis
docker rm docmost-redis

# Connect to Redis CLI
docker exec -it docmost-redis redis-cli

# Connect to Redis CLI with password
docker exec -it docmost-redis redis-cli -a yourpassword
```

## Testing Redis Connection

```bash
# Test connection (no password)
docker exec docmost-redis redis-cli ping

# Test connection (with password)
docker exec docmost-redis redis-cli -a yourpassword ping

# Should return: PONG
```

## Using with GCP Deployment

For GCP deployments, you have two options:

### Option A: Use Local Redis (Development/Testing)

If you're deploying to GCP but want to use a local Redis instance, you'll need to:
1. Expose Redis to the internet (not recommended for production)
2. Use a VPN or Cloud VPN to connect GCP resources to your local network
3. Use a Redis cloud service that's accessible from both local and GCP

### Option B: Use GCP Memorystore (Production)

For production deployments, use GCP Memorystore:
```bash
cd gcp
./setup-redis.sh
```

## Data Persistence

Redis data is stored in a Docker volume named `redis_data`. To remove all data:

```bash
docker volume rm redis_data
```

## Configuration

The Redis container is configured with:
- **Persistence**: AOF (Append Only File) enabled
- **Port**: 6379 (default Redis port)
- **Image**: redis:7.2-alpine (lightweight Alpine-based image)

## Troubleshooting

### Redis won't start
- Check if port 6379 is already in use: `lsof -i :6379`
- Check Docker logs: `docker logs docmost-redis`

### Connection refused
- Ensure Redis container is running: `docker ps`
- Check if port is exposed: `docker port docmost-redis`

### Authentication failed
- Verify password is correct
- Check if password was set: `docker exec docmost-redis redis-cli CONFIG GET requirepass`

