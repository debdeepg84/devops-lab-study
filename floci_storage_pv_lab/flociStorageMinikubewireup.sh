export KUBECONFIG="$HOME/minikube/config"

# 1. Enable Minikube's hostpath CSI driver addon and verify CSI objects
minikube addons enable csi-hostpath-driver
kubectl get storageclass
kubectl get csidrivers.storage.k8s.io
kubectl -n kube-system get pods -l app.kubernetes.io/instance=csi-hostpath-driver 2>/dev/null || kubectl get pods -A | grep -i csi

# 2. Create a bucket in floci-gcp via GCS JSON API (127.0.0.1 == lab.local)
curl -sS -X POST "http://lab.local:4588/storage/v1/b?project=lab-local-project" \
  -H "Content-Type: application/json" \
  -d '{"name":"lab-local-dev-objects"}'
