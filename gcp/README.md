# Docmost GCP Deployment

Quick start guide for deploying Docmost to Google Cloud Platform.

## Quick Start

### 1. Set Up Redis (Memorystore)

```bash
cd gcp
chmod +x setup-redis.sh
./setup-redis.sh
```

This will create a Redis instance and provide you with the connection URL.

### 2. Configure Environment Variables

```bash
cp .env.gcp.template .env.gcp
# Edit .env.gcp with your PostgreSQL and Redis credentials
```

Required variables:
- `DATABASE_URL` - Your PostgreSQL connection string
- `REDIS_URL` - Redis URL from step 1
- `APP_SECRET` - Generate with: `openssl rand -base64 32`
- `APP_URL` - Your application URL (will be provided after deployment)

### 3. Deploy

#### Option A: Cloud Run (Recommended)

```bash
chmod +x deploy-cloudrun.sh
./deploy-cloudrun.sh
```

#### Option B: Google Kubernetes Engine

```bash
cd k8s
chmod +x deploy-gke.sh
./deploy-gke.sh
```

## Files Overview

- `DEPLOYMENT.md` - Detailed deployment guide
- `deploy-cloudrun.sh` - Cloud Run deployment script
- `setup-redis.sh` - Redis Memorystore setup script
- `.env.gcp.template` - Environment variables template
- `k8s/` - Kubernetes deployment files
  - `deployment.yaml` - Kubernetes deployment and service
  - `configmap.yaml` - Non-sensitive configuration
  - `secrets.yaml.template` - Secrets template (copy to secrets.yaml)
  - `deploy-gke.sh` - GKE deployment script

## Next Steps

See [DEPLOYMENT.md](./DEPLOYMENT.md) for detailed instructions and troubleshooting.


