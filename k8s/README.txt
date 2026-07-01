Despliegue tienda-perritos en EKS (namespace tienda)

1) Configurar kubectl contra el cluster:
   aws eks update-kubeconfig --region us-east-1 --name tienda-perritos-eks

2) Crear o validar infraestructura AWS:
   ../scripts/bootstrap-aws-ep3.sh

3) Construir imagenes, publicar en ECR y desplegar:
   ../scripts/build-push-deploy.sh

4) Verificar:
   kubectl get pods -n tienda
   kubectl get svc tienda-frontend -n tienda
   kubectl get hpa -n tienda

5) Abrir el DNS del LoadBalancer del servicio tienda-frontend.
   El frontend debe cargar productos llamando al backend interno por /api.
