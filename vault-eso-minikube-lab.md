# WSL2 DevOps Lab: Vault → External Secrets Operator → Minikube (`lab-local-dev`)

## 1. Lab Root Folder Structure

Whatever the root lab directory is named, `.env` sits at the root (one level above each lab subfolder):

```text
<lab-root>/
├── .env
├── memory.md
├── startup_scripts/
├── minikube-lab/
├── helm-charts-lab/
├── vault-demo/
│   └── addCredsToVault.sh
├── helm_eso_crd/
│   └── addESOCrdMinikube.sh
└── external_secrets_minikube_lab/
    ├── createMySqlSecretsFromVault.sh
    ├── secretstore-vault.yaml
    └── externalsecret-mysql.yaml
```

> **Execution convention:** Every step below assumes you `cd` directly into that step's folder and run scripts by direct filename (e.g., `./addCredsToVault.sh`), resolving `.env` via `PARENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"`.

---

## 2. Step 1: Seed MySQL Credentials in Vault (`vault-demo`)

From `<lab-root>/vault-demo`, run `addCredsToVault.sh` to load `<lab-root>/.env`, write the MariaDB credentials into Vault KV v2 at `secret/lab-local-dev/mysql`, and verify the read-back.

### `vault-demo/addCredsToVault.sh`

```bash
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
else
    echo "Error: .env file not found at $ENV_FILE" >&2
    exit 1
fi

: "${VAULT_ROOT_TOKEN:?VAULT_ROOT_TOKEN must be set in $ENV_FILE}"
: "${MYSQL_ROOT_PW:?MYSQL_ROOT_PW must be set in $ENV_FILE}"
: "${MYSQL_SVC_PW:?MYSQL_SVC_PW must be set in $ENV_FILE}"
: "${MYSQL_SVC_USER:?MYSQL_SVC_USER must be set in $ENV_FILE}"
: "${MYSQL_DB_NAME:?MYSQL_DB_NAME must be set in $ENV_FILE}"

export VAULT_ADDR="${VAULT_ADDR:-http://lab.local:8200}"
export VAULT_TOKEN="$VAULT_ROOT_TOKEN"

vault secrets enable -path=secret kv-v2 2>/dev/null || true

vault kv put secret/lab-local-dev/mysql \
  root_password="$MYSQL_ROOT_PW" \
  svc_password="$MYSQL_SVC_PW" \
  username="$MYSQL_SVC_USER" \
  database="$MYSQL_DB_NAME"

vault kv get secret/lab-local-dev/mysql
```

### Run Step 1

```bash
cd ../vault-demo
chmod +x addCredsToVault.sh
./addCredsToVault.sh
```

**Verification:** `vault kv get secret/lab-local-dev/mysql` prints `root_password`, `svc_password`, `username`, and `database`.

---

## 3. Step 2: Check & Install External Secrets Operator CRDs (`helm_eso_crd`)

Before applying `SecretStore` or `ExternalSecret` manifests, check if the ESO CRDs exist. If not, run `addESOCrdMinikube.sh` from `<lab-root>/helm_eso_crd`.

### Check CRDs First

```bash
export KUBECONFIG="$HOME/minikube/config"
kubectl get crd externalsecrets.external-secrets.io secretstores.external-secrets.io 2>/dev/null || echo "ESO CRDs not installed yet"
```

### `helm_eso_crd/addESOCrdMinikube.sh`

```bash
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

helm repo add external-secrets https://charts.external-secrets.io
helm repo update

helm upgrade --install external-secrets external-secrets/external-secrets \
  -n external-secrets \
  --create-namespace \
  --wait --timeout 5m

kubectl get crd externalsecrets.external-secrets.io secretstores.external-secrets.io
kubectl -n external-secrets get pods
```

### Run Step 2

```bash
cd ../helm_eso_crd
chmod +x addESOCrdMinikube.sh
./addESOCrdMinikube.sh
```

**Verification:** Both `externalsecrets.external-secrets.io` and `secretstores.external-secrets.io` CRDs appear, and all `external-secrets` pods are `Running` and `Ready`.

---

## 4. Step 3: Sync Vault Secrets into `lab-local-dev` (`external_secrets_minikube_lab`)

From `<lab-root>/external_secrets_minikube_lab`, use `secretstore-vault.yaml`, `externalsecret-mysql.yaml`, and `createMySqlSecretsFromVault.sh` to create `vault-dev-token`, apply the `SecretStore` and `ExternalSecret`, and materialize `mysql-vault-secret` in `lab-local-dev`.

### `external_secrets_minikube_lab/secretstore-vault.yaml`

```yaml
apiVersion: external-secrets.io/v1
kind: SecretStore
metadata:
  name: vault-backend
  namespace: lab-local-dev
spec:
  provider:
    vault:
      server: "http://<VAULT_IP>:8200"
      path: "secret"
      version: "v2"
      auth:
        tokenSecretRef:
          name: vault-dev-token
          key: token
```

### `external_secrets_minikube_lab/externalsecret-mysql.yaml`

```yaml
apiVersion: external-secrets.io/v1
kind: ExternalSecret
metadata:
  name: mysql-external-secret
  namespace: lab-local-dev
spec:
  refreshInterval: "30s"
  secretStoreRef:
    name: vault-backend
    kind: SecretStore
  target:
    name: mysql-vault-secret
    creationPolicy: Owner
  data:
    - secretKey: MYSQL_ROOT_PASSWORD
      remoteRef:
        key: lab-local-dev/mysql
        property: root_password
    - secretKey: MYSQL_PASSWORD
      remoteRef:
        key: lab-local-dev/mysql
        property: svc_password
    - secretKey: MYSQL_USER
      remoteRef:
        key: lab-local-dev/mysql
        property: username
    - secretKey: MYSQL_DATABASE
      remoteRef:
        key: lab-local-dev/mysql
        property: database
```

### `external_secrets_minikube_lab/createMySqlSecretsFromVault.sh`

```bash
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
else
    echo "Error: .env file not found at $ENV_FILE" >&2
    exit 1
fi

: "${VAULT_ROOT_TOKEN:?VAULT_ROOT_TOKEN must be set in $ENV_FILE}"
NETWORK_NAME="${NETWORK_NAME:-devops-net}"
export KUBECONFIG="${KUBECONFIG:-$HOME/minikube/config}"

kubectl create namespace lab-local-dev --dry-run=client -o yaml | kubectl apply -f -

VAULT_IP="$(docker inspect -f "{{with index .NetworkSettings.Networks \"$NETWORK_NAME\"}}{{.IPAddress}}{{end}}" vault)"
if [ -z "$VAULT_IP" ]; then
    echo "Error: Could not resolve Vault IP on network '$NETWORK_NAME'." >&2
    exit 1
fi

kubectl -n lab-local-dev create secret generic vault-dev-token \
  --from-literal=token="$VAULT_ROOT_TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f -

sed "s|<VAULT_IP>|${VAULT_IP}|g" secretstore-vault.yaml | kubectl apply -f -
kubectl apply -f externalsecret-mysql.yaml

kubectl -n lab-local-dev get secretstore vault-backend
kubectl -n lab-local-dev get externalsecret mysql-external-secret
kubectl -n lab-local-dev get secret mysql-vault-secret
```

### Run Step 3

```bash
cd ../external_secrets_minikube_lab
chmod +x createMySqlSecretsFromVault.sh
./createMySqlSecretsFromVault.sh
```

**Verification:**
* `kubectl -n lab-local-dev get secretstore vault-backend` shows `READY: True`.
* `kubectl -n lab-local-dev get externalsecret mysql-external-secret` shows `SecretSynced`.
* `kubectl -n lab-local-dev get secret mysql-vault-secret` exists in `lab-local-dev` with all four mapped keys.

![alt text](image.png)
---

## 5. Troubleshooting Steps

### 1. CRD API Version Mismatch (`no matches for kind "SecretStore" in version "external-secrets.io/v1beta1"`)
* **Symptom:** Applying `secretstore-vault.yaml` or `externalsecret-mysql.yaml` fails with `no matches for kind "SecretStore" in version "external-secrets.io/v1beta1" ensure CRDs are installed first`.
* **Cause:** The installed External Secrets Operator release serves `SecretStore` and `ExternalSecret` on `external-secrets.io/v1` rather than `v1beta1`.
* **Fix:**
  1. Check the served API version on the cluster:
     ```bash
     export KUBECONFIG="$HOME/minikube/config"
     kubectl api-resources --api-group=external-secrets.io
     ```
  2. Update `apiVersion` in both `secretstore-vault.yaml` and `externalsecret-mysql.yaml` to match the served version (`external-secrets.io/v1`).
  3. Re-run `./createMySqlSecretsFromVault.sh`.

### 2. `kubectl get` Target Name Mistake
* **Symptom:** `Error from server (NotFound): secretstores.external-secrets.io "mysql-vault-secret" not found` when running `kubectl -n lab-local-dev get secretstore,externalsecret,secret mysql-vault-secret`.
* **Cause:** Passing a single name after a comma-separated resource list applies `mysql-vault-secret` to every resource type in the list, whereas the custom resources are named `vault-backend` and `mysql-external-secret` (`mysql-vault-secret` is the target `Secret`).
* **Fix:** Query them separately or by their actual names:
  ```bash
  kubectl -n lab-local-dev get secretstore vault-backend
  kubectl -n lab-local-dev get externalsecret mysql-external-secret
  kubectl -n lab-local-dev get secret mysql-vault-secret
  ```

### 3. Vault CLI Not Found or `.env` Not Found
* **Symptom:** `vault: command not found` or `.env file not found`.
* **Cause:** Either the `vault` CLI binary is not installed in WSL2 or the script was invoked from a path where `../.env` does not exist.
* **Fix:** Confirm `<lab-root>/.env` is at the parent of `vault-demo`, `helm_eso_crd`, and `external_secrets_minikube_lab`, and install the `vault` CLI in WSL2 if needed.
