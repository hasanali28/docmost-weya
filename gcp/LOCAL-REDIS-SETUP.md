# Using Local Redis with GCP Deployment

Since you want to use a local Redis instance instead of GCP Memorystore, here are your options:

## Option 1: Deploy Redis to GCP Compute Engine (Recommended)

Deploy Redis as a separate service on GCP that your Cloud Run or GKE can access.

### Step 1: Create a Redis VM Instance

```bash
# Create a small VM for Redis
gcloud compute instances create docmost-redis-vm \
    --zone=us-central1-a \
    --machine-type=e2-small \
    --image-family=ubuntu-2204-lts \
    --image-project=ubuntu-os-cloud \
    --tags=redis-server

# Allow Redis traffic
gcloud compute firewall-rules create allow-redis \
    --allow tcp:6379 \
    --source-ranges 0.0.0.0/0 \
    --target-tags redis-server
```

### Step 2: Install and Configure Redis on VM

```bash
# SSH into the VM
gcloud compute ssh docmost-redis-vm --zone=us-central1-a

# Install Redis
sudo apt-get update
sudo apt-get install -y redis-server

# Configure Redis
sudo nano /etc/redis/redis.conf
# Set: bind 0.0.0.0 (to allow external connections)
# Set: requirepass yourpassword (optional but recommended)

# Start Redis
sudo systemctl enable redis-server
sudo systemctl start redis-server

# Get the VM's external IP
exit
gcloud compute instances describe docmost-redis-vm --zone=us-central1-a --format='get(networkInterfaces[0].accessConfigs[0].natIP)'
```

### Step 3: Update Environment Variables

Use the VM's external IP:
```
REDIS_URL=redis://external-ip:6379
# Or with password:
REDIS_URL=redis://:password@external-ip:6379
```

## Option 2: Use Redis Cloud or Other Managed Service

Use a managed Redis service that's accessible from GCP:

1. **Redis Cloud** (https://redis.com/cloud)
2. **Upstash Redis** (https://upstash.com)
3. **Aiven Redis** (https://aiven.io)

These services provide connection strings that work from anywhere.

## Option 3: Use Docker on GCP Compute Engine

Run Redis in Docker on a GCP VM:

```bash
# Create VM
gcloud compute instances create docmost-redis-docker \
    --zone=us-central1-a \
    --machine-type=e2-small \
    --image-family=cos-stable \
    --image-project=cos-cloud \
    --tags=redis-server

# Install Docker (if using Ubuntu image)
gcloud compute ssh docmost-redis-docker --zone=us-central1-a
sudo apt-get update
sudo apt-get install -y docker.io
sudo systemctl start docker
sudo systemctl enable docker

# Run Redis container
sudo docker run -d \
  --name redis \
  --restart unless-stopped \
  -p 6379:6379 \
  redis:7.2-alpine \
  redis-server --appendonly yes --requirepass yourpassword
```

## Option 4: Local Development Only

If you're only developing locally and want to test the full stack:

1. Run Redis locally using the setup script:
   ```bash
   cd docker
   ./setup-local-redis.sh
   ```

2. Use `redis://localhost:6379` for local development

3. For GCP deployment, you'll still need one of the options above

## Recommended Approach

For production, I recommend **Option 1** (Redis on GCP Compute Engine) or using **GCP Memorystore** (managed service). 

For development/testing, use the local Redis setup script.

## Security Notes

⚠️ **Important**: If exposing Redis to the internet:
- Always use a strong password
- Consider using Redis AUTH
- Use firewall rules to restrict access
- Consider using VPC and private IPs only
- Enable TLS if possible (rediss://)

## Quick Setup Script for GCP VM Redis

I can create an automated script to set up Redis on a GCP VM. Would you like me to create that?

