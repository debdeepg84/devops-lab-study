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

# Enable KV v2 secrets engine if not already enabled
vault secrets enable -path=secret kv-v2 2>/dev/null || true

# Store MariaDB root and service credentials at a dedicated lab path
vault kv put secret/lab-local-dev/mysql \
  root_password="${MYSQL_ROOT_PW}" \
  svc_password="${MYSQL_SVC_PW}" \
  username="${MYSQL_SVC_USER}"\
  database="${MYSQL_DB_NAME}"

# Verify read back
vault kv get secret/lab-local-dev/mysql
