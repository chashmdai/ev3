#!/usr/bin/env bash
set -euo pipefail

AWS_REGION="${AWS_REGION:-us-east-1}"
CLUSTER_NAME="${EKS_CLUSTER_NAME:-tienda-perritos-eks}"
NODEGROUP_NAME="${EKS_NODEGROUP_NAME:-tienda-node-eks}"
REPOS=("tienda-frontend" "tienda-backend" "tienda-db")

log() { printf '[INFO] %s\n' "$*"; }
ok() { printf '[ OK ] %s\n' "$*"; }

require() {
  command -v "$1" >/dev/null 2>&1 || {
    printf '[FAIL] Falta dependencia: %s\n' "$1" >&2
    exit 1
  }
}

require aws
require kubectl

ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
CLUSTER_ROLE_ARN="$(aws iam list-roles --query "Roles[?contains(RoleName, 'LabEksClusterRole')].Arn | [0]" --output text)"
NODE_ROLE_ARN="$(aws iam list-roles --query "Roles[?contains(RoleName, 'LabEksNodeRole')].Arn | [0]" --output text)"

if [[ "$CLUSTER_ROLE_ARN" == "None" || "$NODE_ROLE_ARN" == "None" ]]; then
  printf '[FAIL] No se encontraron roles LabEksClusterRole/LabEksNodeRole.\n' >&2
  exit 1
fi

log "Cuenta AWS: $ACCOUNT_ID"
log "Region: $AWS_REGION"
log "Cluster: $CLUSTER_NAME"

log "Asegurando repositorios ECR..."
for repo in "${REPOS[@]}"; do
  aws ecr describe-repositories --repository-names "$repo" --region "$AWS_REGION" >/dev/null 2>&1 \
    || aws ecr create-repository --repository-name "$repo" --region "$AWS_REGION" >/dev/null
  ok "ECR $repo listo"
done

VPC_ID="$(aws ec2 describe-vpcs --filters Name=isDefault,Values=true --query 'Vpcs[0].VpcId' --output text --region "$AWS_REGION")"
SUPPORTED_AZS=("us-east-1a" "us-east-1b" "us-east-1c" "us-east-1d" "us-east-1f")
mapfile -t SUBNETS < <(aws ec2 describe-subnets \
  --filters "Name=vpc-id,Values=$VPC_ID" "Name=map-public-ip-on-launch,Values=true" "Name=availability-zone,Values=$(IFS=,; echo "${SUPPORTED_AZS[*]}")" \
  --query 'Subnets[].SubnetId' --output text --region "$AWS_REGION" | tr '\t' '\n')

if [[ "${#SUBNETS[@]}" -lt 2 ]]; then
  printf '[FAIL] Se requieren al menos 2 subredes publicas en la VPC default.\n' >&2
  exit 1
fi

log "Etiquetando subredes para LoadBalancer de Kubernetes..."
for subnet in "${SUBNETS[@]}"; do
  aws ec2 create-tags --resources "$subnet" --region "$AWS_REGION" --tags \
    "Key=kubernetes.io/cluster/$CLUSTER_NAME,Value=shared" \
    "Key=kubernetes.io/role/elb,Value=1"
done
ok "Subredes etiquetadas"

if ! aws eks describe-cluster --name "$CLUSTER_NAME" --region "$AWS_REGION" >/dev/null 2>&1; then
  log "Creando cluster EKS..."
  aws eks create-cluster \
    --name "$CLUSTER_NAME" \
    --region "$AWS_REGION" \
    --role-arn "$CLUSTER_ROLE_ARN" \
    --resources-vpc-config "subnetIds=$(IFS=,; echo "${SUBNETS[*]}"),endpointPublicAccess=true,endpointPrivateAccess=true" \
    --logging '{"clusterLogging":[{"types":["api","audit","authenticator","controllerManager","scheduler"],"enabled":true}]}' \
    >/dev/null
else
  ok "Cluster EKS ya existe"
fi

log "Esperando cluster ACTIVE..."
aws eks wait cluster-active --name "$CLUSTER_NAME" --region "$AWS_REGION"
ok "Cluster ACTIVE"

aws eks update-kubeconfig --name "$CLUSTER_NAME" --region "$AWS_REGION"

if ! aws eks describe-nodegroup --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NODEGROUP_NAME" --region "$AWS_REGION" >/dev/null 2>&1; then
  log "Creando node group administrado..."
  aws eks create-nodegroup \
    --cluster-name "$CLUSTER_NAME" \
    --nodegroup-name "$NODEGROUP_NAME" \
    --region "$AWS_REGION" \
    --node-role "$NODE_ROLE_ARN" \
    --subnets "${SUBNETS[@]}" \
    --capacity-type SPOT \
    --instance-types t3.large \
    --scaling-config minSize=1,maxSize=3,desiredSize=2 \
    >/dev/null
else
  ok "Node group ya existe"
fi

log "Esperando node group ACTIVE..."
aws eks wait nodegroup-active --cluster-name "$CLUSTER_NAME" --nodegroup-name "$NODEGROUP_NAME" --region "$AWS_REGION"
ok "Node group ACTIVE"

log "Instalando o validando metrics-server..."
if aws eks describe-addon-versions --addon-name metrics-server --region "$AWS_REGION" >/dev/null 2>&1; then
  aws eks describe-addon --cluster-name "$CLUSTER_NAME" --addon-name metrics-server --region "$AWS_REGION" >/dev/null 2>&1 \
    || aws eks create-addon --cluster-name "$CLUSTER_NAME" --addon-name metrics-server --region "$AWS_REGION" >/dev/null || true
else
  kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
fi

kubectl get nodes
ok "Bootstrap AWS EP3 listo"
