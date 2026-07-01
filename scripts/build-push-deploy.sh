#!/usr/bin/env bash
set -euo pipefail

AWS_REGION="${AWS_REGION:-us-east-1}"
EKS_CLUSTER_NAME="${EKS_CLUSTER_NAME:-tienda-perritos-eks}"
EKS_NAMESPACE="${EKS_NAMESPACE:-tienda}"
IMAGE_TAG="${IMAGE_TAG:-eks-v1}"

REPO_FRONTEND="tienda-frontend"
REPO_BACKEND="tienda-backend"
REPO_DB="tienda-db"

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
ECR_REGISTRY="$ACCOUNT_ID.dkr.ecr.$AWS_REGION.amazonaws.com"

for repo in "$REPO_FRONTEND" "$REPO_BACKEND" "$REPO_DB"; do
  aws ecr describe-repositories --repository-names "$repo" --region "$AWS_REGION" >/dev/null 2>&1 \
    || aws ecr create-repository --repository-name "$repo" --region "$AWS_REGION" >/dev/null
done

aws ecr get-login-password --region "$AWS_REGION" \
  | docker login --username AWS --password-stdin "$ECR_REGISTRY"

docker build -t "$ECR_REGISTRY/$REPO_FRONTEND:$IMAGE_TAG" frontend
docker build -t "$ECR_REGISTRY/$REPO_BACKEND:$IMAGE_TAG" backend
docker build -t "$ECR_REGISTRY/$REPO_DB:$IMAGE_TAG" db

docker push "$ECR_REGISTRY/$REPO_FRONTEND:$IMAGE_TAG"
docker push "$ECR_REGISTRY/$REPO_BACKEND:$IMAGE_TAG"
docker push "$ECR_REGISTRY/$REPO_DB:$IMAGE_TAG"

aws eks update-kubeconfig --region "$AWS_REGION" --name "$EKS_CLUSTER_NAME"

kubectl apply -f k8s/namespace.yaml
kubectl apply -f k8s/mysql-secret.yaml
kubectl apply -f k8s/mysql-service.yaml
kubectl apply -f k8s/mysql-deployment.yaml
kubectl set image deployment/tienda-db mysql="$ECR_REGISTRY/$REPO_DB:$IMAGE_TAG" -n "$EKS_NAMESPACE"
kubectl rollout status deployment/tienda-db -n "$EKS_NAMESPACE" --timeout=5m

kubectl apply -f k8s/backend-service.yaml
kubectl apply -f k8s/backend-deployment.yaml
kubectl set image deployment/tienda-backend backend="$ECR_REGISTRY/$REPO_BACKEND:$IMAGE_TAG" -n "$EKS_NAMESPACE"
kubectl rollout status deployment/tienda-backend -n "$EKS_NAMESPACE" --timeout=5m

kubectl apply -f k8s/frontend-service.yaml
kubectl apply -f k8s/frontend-deployment.yaml
kubectl set image deployment/tienda-frontend frontend="$ECR_REGISTRY/$REPO_FRONTEND:$IMAGE_TAG" -n "$EKS_NAMESPACE"
kubectl rollout status deployment/tienda-frontend -n "$EKS_NAMESPACE" --timeout=5m

kubectl apply -f k8s/backend-hpa.yaml
kubectl apply -f k8s/frontend-hpa.yaml

kubectl get pods -n "$EKS_NAMESPACE" -o wide
kubectl get svc -n "$EKS_NAMESPACE"
kubectl get hpa -n "$EKS_NAMESPACE" || true
