#!/usr/bin/env bash
set -euo pipefail

AWS_REGION="${AWS_REGION:-us-east-1}"
EKS_CLUSTER_NAME="${EKS_CLUSTER_NAME:-tienda-perritos-eks}"
EKS_NAMESPACE="${EKS_NAMESPACE:-tienda}"

aws eks update-kubeconfig --region "$AWS_REGION" --name "$EKS_CLUSTER_NAME" >/dev/null

echo "== Nodos =="
kubectl get nodes -o wide

echo
echo "== Pods =="
kubectl get pods -n "$EKS_NAMESPACE" -o wide

echo
echo "== Servicios =="
kubectl get svc -n "$EKS_NAMESPACE"

echo
echo "== HPA =="
kubectl get hpa -n "$EKS_NAMESPACE" || true

echo
echo "== Rollouts =="
kubectl rollout status deployment/tienda-db -n "$EKS_NAMESPACE" --timeout=60s
kubectl rollout status deployment/tienda-backend -n "$EKS_NAMESPACE" --timeout=60s
kubectl rollout status deployment/tienda-frontend -n "$EKS_NAMESPACE" --timeout=60s

echo
echo "== Smoke test interno Front -> Back =="
kubectl run smoke-backend --rm -i --restart=Never \
  --image=curlimages/curl:8.10.1 \
  -n "$EKS_NAMESPACE" \
  --command -- curl -fsS http://tienda-backend:3001/api/health

echo
echo
echo "== Logs backend recientes =="
kubectl logs deployment/tienda-backend -n "$EKS_NAMESPACE" --tail=40

echo
echo "== URL publica frontend =="
kubectl get svc tienda-frontend -n "$EKS_NAMESPACE" -o jsonpath='http://{.status.loadBalancer.ingress[0].hostname}{"\n"}'
