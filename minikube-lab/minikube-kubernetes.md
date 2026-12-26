# Complete Kubernetes Lab Workflow & Command Reference

This document compiles all the commands used during today's lab session—from exploring schema definitions via `explain` and help flags, to creating deployments, services, ingress routing, and troubleshooting.

## 1. Cluster & Node Inspection
```bash
kubectl config get-contexts
kubectl get nodes
kubectl get nodes --disable-compression=true --v=6
2. Learning & Schema Exploration (kubectl explain & help)
Instead of guessing flags, use these commands to inspect resource schemas and options:

Bash
kubectl explain deploy
kubectl create -h
kubectl create deployment -h
kubectl explain deployment.spec.strategy.type
kubectl explain pods.spec
kubectl get events --help
kubectl create service clusterip -h
kubectl explain service.spec.ports.targetPort
kubectl create ingress --help
kubectl explain ingress.status
3. Namespace Setup & Inspection
Bash
kubectl create ns lab-local-dev
kubectl describe ns lab-local-dev
4. Deployment Management
Generate, dry-run, and create the deployment YAML:

Bash
kubectl create deployment labdemo --image=nginx --replicas=1 --port 80 --dry-run=client -o yaml > labdemo-deploy.yaml
kubectl apply -f labdemo-deploy.yaml -n lab-local-dev
Inspect and modify the deployment:

Bash
kubectl edit deployment labdemo -n lab-local-dev
kubectl get pods -n lab-local-dev
kubectl get pod <pod-name> -n lab-local-dev -o wide
kubectl describe pod <pod-name> -n lab-local-dev
Debug inside the container:

Bash
kubectl logs <pod-name> -n lab-local-dev
kubectl exec -it <pod-name> -n lab-local-dev -- ls -ltr
kubectl exec -it <pod-name> -n lab-local-dev -- date
kubectl exec -it <pod-name> -n lab-local-dev -- curl localhost
Check cluster events:

Bash
kubectl get events -n lab-local-dev -o wide
5. Service Configuration (ClusterIP)
Create and apply the ClusterIP service:

Bash
kubectl create svc clusterip lab-local-service -n lab-local-dev --dry-run=client --tcp=80:80 -o yaml > lab-local-svc.yaml
kubectl apply -f lab-local-svc.yaml -n lab-local-dev
Verify service selectors and endpoints matching:

Bash
kubectl get svc lab-local-service -o jsonpath='{.spec.selector}' -n lab-local-dev
kubectl get pods --show-labels -n lab-local-dev
kubectl get endpoints lab-local-service -n lab-local-dev
6. Ingress Routing Configuration
Create and apply the Ingress rule:

Bash
kubectl create ingress lab-local-ing -n lab-local-dev --rule="lab.local.server/=lab-local-service:80" --dry-run=client -o yaml > lab-local-ing.yaml
kubectl apply -f lab-local-ing.yaml -n lab-local-dev
Fine-tune Ingress parameters:

Bash
kubectl edit ingress lab-local-ing -n lab-local-dev
7. Testing & Verification
Run the network tunnel in a separate terminal:

Bash
minikube tunnel
Hit your local server endpoint:

Bash
curl -H "Host: lab.local.server" [http://127.0.0.1](http://127.0.0.1)