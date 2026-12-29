export KUBECONFIG="$HOME/minikube/config"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PARENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$PARENT_DIR/.env"

if [ -f "$ENV_FILE" ]; then
    set -a
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
else
    echo "Error: .env file not found at $ENV_FILE" >&2
    exit 1
fi

: "${VAULT_ROOT_TOKEN:?VAULT_ROOT_TOKEN must be set in $ENV_FILE}"
NETWORK_NAME="${NETWORK_NAME:-devops-net}"

VAULT_IP="$(docker inspect -f "{{with index .NetworkSettings.Networks \"$NETWORK_NAME\"}}{{.IPAddress}}{{end}}" vault)"

kubectl -n lab-local-dev create secret generic vault-dev-token \
  --from-literal=token="$VAULT_ROOT_TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f -

sed "s|<VAULT_IP>|${VAULT_IP}|g" secretstore-vault.yaml | kubectl apply -f -
kubectl apply -f externalsecret-mysql.yaml

kubectl -n lab-local-dev get secretstore vault-backend
kubectl -n lab-local-dev get externalsecret mysql-external-secret
kubectl -n lab-local-dev get secret mysql-vault-secret
