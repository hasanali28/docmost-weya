# Docmost GCP Deployment Guide

This guide will help you deploy Docmost to Google Cloud Platform using either Cloud Run or Google Kubernetes Engine (GKE).

## Prerequisites

1. ✅ GCP account authenticated (you've already done this)
2. ✅ PostgreSQL database credentials (you mentioned you have these)
3. ✅ Service account key file: `test-kubernetes-cluster-469501-cea16e6a8434.json`

## Step 1: Set Up Redis

You have several options for Redis:

### Option A: Local Redis (Development)

For local development, use the local Redis setup:

```bash
cd docker
./setup-local-redis.sh
```

This will start Redis on `localhost:6379`. See [docker/README-redis.md](../docker/README-redis.md) for details.

### Option B: GCP Memorystore (Production - Recommended)

Since you want to use Redis, we'll set up Google Cloud Memorystore for Redis:

#### Using Google Cloud Console

1. Go to [Memorystore for Redis](https://console.cloud.google.com/memorystore/redis/instances)
2. Click **"Create Instance"**
3. Configure:
   - **Instance ID**: `docmost-redis`
   - **Region**: `us-central1` (or your preferred region)
   - **Tier**: Basic (for development) or Standard (for production)
   - **Capacity**: 1 GB (minimum, adjust as needed)
   - **Version**: Latest Redis version
4. Click **"Create"**
5. Once created, note the **Internal IP address** (e.g., `10.x.x.x`)

#### Using gcloud CLI

```bash
gcloud redis instances create docmost-redis \
    --size=1 \
    --region=us-central1 \
    --redis-version=redis_7_0
```

### Get Redis Connection Details

```bash
gcloud redis instances describe docmost-redis --region=us-central1
```

Note the `host` (internal IP) - you'll use this in the format: `redis://10.x.x.x:6379`

### Option C: Redis on GCP Compute Engine

See [LOCAL-REDIS-SETUP.md](./LOCAL-REDIS-SETUP.md) for instructions on deploying Redis to a GCP VM.

## Step 2: Configure Environment Variables

1. Copy the environment template:
   ```bash
   cp gcp/.env.gcp.template gcp/.env.gcp
   ```

2. Edit `gcp/.env.gcp` with your actual values:
   ```bash
   # Database URL from your PostgreSQL credentials
   DATABASE_URL=postgresql://USER:PASSWORD@HOST:5432/DBNAME?sslmode=require
   
   # Redis URL
   # For local Redis: redis://localhost:6379
   # For Memorystore: redis://10.x.x.x:6379 (internal IP)
   # For GCP VM: redis://external-ip:6379
   REDIS_URL=redis://localhost:6379
   
   # Your application URL (will be set after deployment)
   APP_URL=https://docmost-xxxxx.run.app
   
   # Generate a secure secret (minimum 32 characters)
   APP_SECRET=$(openssl rand -base64 32)
   ```

## Step 3: Choose Deployment Method

### Option A: Cloud Run (Recommended - Simpler)

Cloud Run is a serverless platform that's easier to set up and manage.

#### Build and Deploy

1. Make the deployment script executable:
   ```bash
   chmod +x gcp/deploy-cloudrun.sh
   ```

2. Navigate to the project root and run:
   ```bash
   ./gcp/deploy-cloudrun.sh
   ```

The script will:
- Build the Docker image
- Push it to Google Container Registry
- Deploy to Cloud Run
- Provide you with the service URL

#### Manual Cloud Run Deployment

If you prefer manual steps:

```bash
# Set your project
gcloud config set project test-kubernetes-cluster-469501

# Authenticate
gcloud auth activate-service-account --key-file=test-kubernetes-cluster-469501-cea16e6a8434.json

# Build and push image
docker build -t gcr.io/test-kubernetes-cluster-469501/docmost:latest .
docker push gcr.io/test-kubernetes-cluster-469501/docmost:latest

# Deploy to Cloud Run
gcloud run deploy docmost \
    --image gcr.io/test-kubernetes-cluster-469501/docmost:latest \
    --platform managed \
    --region us-central1 \
    --allow-unauthenticated \
    --port 3000 \
    --memory 2Gi \
    --cpu 2 \
    --set-env-vars "DATABASE_URL=${DATABASE_URL},REDIS_URL=${REDIS_URL},APP_URL=${APP_URL},APP_SECRET=${APP_SECRET}" \
    --vpc-connector docmost-vpc-connector \
    --vpc-egress private-ranges-only
```

**Note**: For Cloud Run to access Memorystore Redis, you need a VPC connector. See Step 4.

### Option B: Google Kubernetes Engine (GKE)

GKE provides more control and is better for production workloads.

#### Prerequisites

1. Create secrets from template:
   ```bash
   cd gcp/k8s
   cp secrets.yaml.template secrets.yaml
   # Edit secrets.yaml with your actual values
   ```

2. Update `configmap.yaml` with your domain:
   ```yaml
   app-url: "https://your-domain.com"
   ```

#### Deploy to GKE

1. Make the deployment script executable:
   ```bash
   chmod +x gcp/k8s/deploy-gke.sh
   ```

2. Run the deployment:
   ```bash
   ./gcp/k8s/deploy-gke.sh
   ```

The script will:
- Create a GKE cluster (if it doesn't exist)
- Build and push the Docker image
- Deploy to Kubernetes
- Set up load balancer

#### Manual GKE Deployment

```bash
# Create cluster
gcloud container clusters create docmost-cluster \
    --region us-central1 \
    --num-nodes 2 \
    --machine-type e2-standard-4

# Get credentials
gcloud container clusters get-credentials docmost-cluster --region us-central1

# Create secrets
kubectl create secret generic docmost-secrets \
    --from-literal=database-url='your-database-url' \
    --from-literal=redis-url='your-redis-url' \
    --from-literal=app-secret='your-app-secret'

# Apply configurations
kubectl apply -f gcp/k8s/configmap.yaml
kubectl apply -f gcp/k8s/deployment.yaml

# Check status
kubectl get pods
kubectl get service
```

## Step 4: Set Up VPC Connector (For Cloud Run + Memorystore)

If using Cloud Run with Memorystore Redis, you need a VPC connector to access the Redis instance:

```bash
# Create VPC connector
gcloud compute networks vpc-access connectors create docmost-vpc-connector \
    --region=us-central1 \
    --subnet-project=test-kubernetes-cluster-469501 \
    --subnet=default \
    --min-instances=2 \
    --max-instances=3 \
    --machine-type=e2-micro
```

Then add `--vpc-connector docmost-vpc-connector` to your Cloud Run deployment.

## Step 5: Configure PostgreSQL Connection

### For Cloud SQL

If your PostgreSQL is on Cloud SQL, use the Cloud SQL proxy connection:

```bash
DATABASE_URL=postgresql://user:password@/dbname?host=/cloudsql/PROJECT_ID:REGION:INSTANCE_NAME
```

### For External PostgreSQL

If your PostgreSQL is external, ensure:
1. Your GCP resources can reach it (firewall rules, VPC peering, etc.)
2. Use the standard connection string:
   ```bash
   DATABASE_URL=postgresql://user:password@external-host:5432/dbname
   ```

## Step 6: Verify Deployment

1. **Check Cloud Run service**:
   ```bash
   gcloud run services describe docmost --region us-central1
   ```

2. **Check GKE pods**:
   ```bash
   kubectl get pods
   kubectl logs -f deployment/docmost
   ```

3. **Access the application**:
   - Cloud Run: Use the service URL provided after deployment
   - GKE: Use the external IP from `kubectl get service`

## Step 7: Set Up Custom Domain (Optional)

### Cloud Run

```bash
gcloud run domain-mappings create \
    --service docmost \
    --domain your-domain.com \
    --region us-central1
```

### GKE

Use an Ingress resource or configure your load balancer with your domain.

## Troubleshooting

### Connection Issues

1. **Redis connection fails**:
   - Ensure VPC connector is set up (for Cloud Run)
   - Check firewall rules allow traffic
   - Verify Redis internal IP is correct

2. **Database connection fails**:
   - Verify credentials
   - Check network connectivity
   - For Cloud SQL, ensure Cloud SQL proxy is configured

### View Logs

**Cloud Run**:
```bash
gcloud run services logs read docmost --region us-central1
```

**GKE**:
```bash
kubectl logs -f deployment/docmost
```

## Next Steps

1. ✅ Set up Redis (Memorystore)
2. ✅ Configure environment variables
3. ✅ Deploy to Cloud Run or GKE
4. ✅ Set up VPC connector (if using Cloud Run)
5. ✅ Configure custom domain
6. ✅ Set up monitoring and alerts

## Additional Resources

- [Docmost Self-Hosting Docs](https://docmost.com/docs/category/self-hosting)
- [Cloud Run Documentation](https://cloud.google.com/run/docs)
- [GKE Documentation](https://cloud.google.com/kubernetes-engine/docs)
- [Memorystore for Redis](https://cloud.google.com/memorystore/docs/redis)


