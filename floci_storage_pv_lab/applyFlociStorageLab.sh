#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PARENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$PARENT_DIR/.env"

if [ -f "$ENV_FILE" ]; then
    set -a
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
fi

export KUBECONFIG="${KUBECONFIG:-$HOME/minikube/config}"

kubectl apply -f "$SCRIPT_DIR/pvc-csi-staging.yaml"
kubectl apply -f "$SCRIPT_DIR/floci-sidecar-pod.yaml"

kubectl -n lab-local-dev wait --for=condition=Ready pod/floci-storage-demo --timeout=120s
kubectl -n lab-local-dev get pvc,pod
