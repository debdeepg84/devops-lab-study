# Complete Kubernetes Lab Workflow & Command Reference

This document compiles the commands used during the lab session, from schema exploration via `explain` and help flags, to creating deployments, services, ingress routing, and troubleshooting.

## 1. Cluster & Node Inspection

```bash
kubectl config get-contexts
kubectl get nodes
kubectl get nodes --disable-compression=true --v=6
```

## 2. Learning & Schema Exploration (kubectl explain & help)

```bash
kubectl explain deploy
kubectl create -h
kubectl create deployment -h
kubectl explain deployment.spec.strategy.type
kubectl explain pods.spec
kubectl get events --help
kubectl create service clusterip -h
kubectl explain service.spec.ports.targetPort
kubectl create ingress -h
kubectl explain ingress.status
```

## 3. Namespace Setup & Inspection

```bash
kubectl create ns lab-local-dev
kubectl describe ns lab-local-dev
```

## 4. Deployment Management

Generate, dry-run, and create the deployment YAML:

```bash
kubectl create deployment labdemo --image=nginx --replicas=1 --port 80 --dry-run=client -o yaml > labdemo-deploy.yaml
kubectl apply -f labdemo-deploy.yaml -n lab-local-dev
```

Inspect and modify the deployment:

```bash
kubectl edit deployment labdemo -n lab-local-dev
kubectl get pods -n lab-local-dev
kubectl get pod <pod-name> -n lab-local-dev -o wide
kubectl describe pod <pod-name> -n lab-local-dev
```

Debug inside the container:

```bash
kubectl logs <pod-name> -n lab-local-dev
kubectl exec -it <pod-name> -n lab-local-dev -- ls -ltr
kubectl exec -it <pod-name> -n lab-local-dev -- date
kubectl exec -it <pod-name> -n lab-local-dev -- curl localhost
```

Check cluster events:

```bash
kubectl get events -n lab-local-dev -o wide
```

## 5. Service Configuration (ClusterIP)

Create and apply the ClusterIP service:

```bash
kubectl create svc clusterip lab-local-service -n lab-local-dev --dry-run=client --tcp=80:80 -o yaml > lab-local-svc.yaml
kubectl apply -f lab-local-svc.yaml -n lab-local-dev
```

Verify service selectors and endpoints matching:

```bash
kubectl get svc lab-local-service -o jsonpath='{.spec.selector}' -n lab-local-dev
kubectl get pods --show-labels -n lab-local-dev
kubectl get endpoints lab-local-service -n lab-local-dev
```

## 6. Ingress Routing Configuration

Create and apply the Ingress rule:

```bash
kubectl create ingress lab-local-ing -n lab-local-dev --rule="lab.local.server/=lab-local-service:80" --dry-run=client -o yaml > lab-local-ing.yaml
kubectl apply -f lab-local-ing.yaml -n lab-local-dev
```

Fine-tune Ingress parameters:

```bash
kubectl edit ingress lab-local-ing -n lab-local-dev
```

## 7. Testing & Verification

Run the network tunnel in a separate terminal:

```bash
minikube tunnel
```

Hit your local server endpoint:

```bash
curl -H "Host: lab.local.server" http://127.0.0.1
```
