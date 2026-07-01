# Tienda Perritos EKS - EP3 DevOps

Aplicacion de evaluacion EP3 para desplegar Frontend, Backend y MySQL en Amazon EKS usando imagenes en Amazon ECR, autoscaling con HPA y pipeline CI/CD con GitHub Actions.

## Arquitectura

- Frontend: Nginx sirve la interfaz web y redirige `/api` hacia el servicio interno `tienda-backend`.
- Backend: Node.js + Express expone CRUD de productos en `/api/productos`.
- Base de datos: MySQL inicializada con `db/init.sql`.
- Orquestacion: Amazon EKS, namespace `tienda`, Deployments, Services, probes y HPA.
- Networking: `tienda-frontend` usa Service `LoadBalancer` publico; `tienda-backend` y `tienda-db` quedan como servicios internos del cluster.
- Observabilidad: logs por `kubectl logs`, eventos de Kubernetes, metricas de HPA y logs del control plane en CloudWatch.

## Requisitos

- AWS CLI configurado con credenciales temporales de AWS Academy.
- Docker.
- kubectl.
- GitHub CLI si se actualizaran secrets desde terminal.
- Cluster EKS llamado `tienda-perritos-eks` en `us-east-1`.

## Secrets de GitHub Actions

Configurar en el repositorio:

- `AWS_ACCESS_KEY_ID`
- `AWS_SECRET_ACCESS_KEY`
- `AWS_SESSION_TOKEN`
- `AWS_REGION`: `us-east-1`
- `EKS_CLUSTER_NAME`: `tienda-perritos-eks`
- `EKS_NAMESPACE`: `tienda`

Las credenciales AWS no deben quedar escritas en el repositorio. El workflow las lee solo desde GitHub Secrets.

## Bootstrap AWS

El script crea o valida ECR, EKS, node group, tags de subredes y metrics-server:

```bash
chmod +x scripts/*.sh
./scripts/bootstrap-aws-ep3.sh
```

## Despliegue manual

Construye imagenes, las publica en ECR y aplica los manifests en EKS:

```bash
./scripts/build-push-deploy.sh
```

## Pipeline CI/CD

El archivo `.github/workflows/deploy-eks.yml` ejecuta:

1. Checkout.
2. Configuracion segura de credenciales AWS.
3. Creacion idempotente de repositorios ECR.
4. Build y push de `frontend`, `backend` y `db`.
5. `kubectl apply` de manifests.
6. `kubectl set image` para desplegar el tag del commit.
7. Validacion con rollout, HPA y smoke test interno.

El pipeline se dispara con push a `main` o manualmente desde `Actions`.

## Validacion para la presentacion

```bash
./scripts/validate-ep3.sh
```

Comandos utiles:

```bash
kubectl get pods -n tienda -o wide
kubectl get svc -n tienda
kubectl get hpa -n tienda
kubectl logs deployment/tienda-backend -n tienda --tail=50
kubectl rollout status deployment/tienda-frontend -n tienda
```

Para probar autoscaling del backend:

```bash
kubectl run load-backend --rm -it --restart=Never \
  --image=curlimages/curl:8.10.1 -n tienda \
  --command -- sh -c 'while true; do curl -s http://tienda-backend:3001/api/cpu?ms=300 >/dev/null; done'
```

En otra terminal:

```bash
kubectl get hpa -n tienda -w
```

## Evidencias sugeridas

- Cluster EKS activo y node group operativo.
- Repositorios ECR con imagenes `tienda-frontend`, `tienda-backend`, `tienda-db`.
- Pods `Running` en namespace `tienda`.
- Frontend accesible mediante DNS del LoadBalancer.
- Backend respondiendo `/api/health` y `/api/productos`.
- HPA mostrando metricas de CPU.
- Workflow de GitHub Actions en verde con tiempos por job.
- Logs de backend y eventos de rollout.
