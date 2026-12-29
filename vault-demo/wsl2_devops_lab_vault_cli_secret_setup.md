# WSL2 DevOps Lab: HashiCorp Vault CLI & Secret Setup

This guide covers installing the **HashiCorp Vault CLI** on Ubuntu WSL2, verifying connectivity to your running `vault` Docker container (started via your lab startup script), and seeding the MariaDB credentials for `lab-local-dev`.

---

## 1. Prerequisites

* Your Vault container is already running (started by your startup script on `devops-net`, exposed on port `8200`).
* Your parent `.env` file (`../.env` relative to the script directory) defines:

```env
VAULT_ROOT_TOKEN=<your-dev-root-token>
MYSQL_ROOT_PW=<your-mysql-root-password>
MYSQL_SVC_PW=<your-mysql-service-password>
MYSQL_SVC_USER=svc_user
MYSQL_DB_NAME=service_db
```

* `lab.local` resolves to your local Docker/WSL2 host in `/etc/hosts` (or use `http://127.0.0.1:8200` if `lab.local` is not mapped).

---

## 2. Install Vault CLI on Ubuntu WSL2

You only need the **Vault CLI** on WSL2—do not run a separate Vault server service on the host since Vault is already running in Docker.

```bash
# 1. Install prerequisites and add HashiCorp's GPG key
sudo apt-get update && sudo apt-get install -y --no-install-recommends gnupg curl ca-certificates
curl -fsSL https://apt.releases.hashicorp.com/gpg | sudo gpg --dearmor -o /usr/share/keyrings/hashicorp-archive-keyring.gpg

# 2. Register the official HashiCorp APT repository
echo "deb [arch=$(dpkg --print-architecture) signed-by=/usr/share/keyrings/hashicorp-archive-keyring.gpg] https://apt.releases.hashicorp.com $(grep -oP '(?<=UBUNTU_CODENAME=).*' /etc/os-release || lsb_release -cs) main" \
  | sudo tee /etc/apt/sources.list.d/hashicorp.list

# 3. Install Vault CLI and verify
sudo apt-get update && sudo apt-get install -y vault
vault version
```

### Verify Connectivity to the Running Vault Container

```bash
set -a
source ../.env
set +a

export VAULT_ADDR="http://lab.local:8200"
export VAULT_TOKEN="$VAULT_ROOT_TOKEN"

vault status
```

Expected output: `Initialized: true` and `Sealed: false`.

---

## 3. Vault Secret Seeding Script (`seed_vault_mysql.sh`)

Save this script inside your scripts subdirectory (one level below `.env`):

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

if [ -z "${VAULT_ROOT_TOKEN:-}" ]; then
    echo "Error: VAULT_ROOT_TOKEN is not set in $ENV_FILE" >&2
    exit 1
fi

export VAULT_ADDR="http://lab.local:8200"
export VAULT_TOKEN="$VAULT_ROOT_TOKEN"

# Enable KV v2 secrets engine if not already enabled
vault secrets enable -path=secret kv-v2 2>/dev/null || true

# Store MariaDB root and service credentials at a dedicated lab path
vault kv put secret/lab-local-dev/mysql \
  root_password="${MYSQL_ROOT_PW}" \
  svc_password="${MYSQL_SVC_PW}" \
  username="${MYSQL_SVC_USER}" \
  database="${MYSQL_DB_NAME}"

# Verify read back
vault kv get secret/lab-local-dev/mysql
```

Run the script:

```bash
chmod +x seed_vault_mysql.sh
./seed_vault_mysql.sh
```

> **Note:** In dev mode (`hashicorp/vault` with `VAULT_DEV_ROOT_TOKEN_ID`), Vault keeps secrets in memory. If the `vault` container is recreated or restarted cleanly in dev mode, re-run `./seed_vault_mysql.sh` to re-populate `secret/lab-local-dev/mysql`.

---

## 4. Vault UI Verification & Screenshots

Open the Vault UI in your browser:

* **URL:** `http://lab.local:8200/ui` (or `http://127.0.0.1:8200/ui`)
* **Method:** `Token`
* **Token:** value of `VAULT_ROOT_TOKEN` from your `.env`
* **Path to inspect:** `secret/` → `lab-local-dev/` → `mysql`

### Screenshot 1: Secrets Engine (`secret/lab-local-dev/mysql`)
![alt text](image.png)

