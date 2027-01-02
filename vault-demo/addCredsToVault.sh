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

: "${MYSQL_ROOT_PW:?MYSQL_ROOT_PW must be set in $ENV_FILE}"
: "${MYSQL_SVC_PW:?MYSQL_SVC_PW must be set in $ENV_FILE}"
: "${MYSQL_SVC_USER:?MYSQL_SVC_USER must be set in $ENV_FILE}"
: "${MYSQL_DB_NAME:?MYSQL_DB_NAME must be set in $ENV_FILE}"

export VAULT_ADDR="${VAULT_ADDR:-http://lab.local:8200}"
export VAULT_TOKEN="$VAULT_ROOT_TOKEN"

# Fail early if Vault is sealed or unreachable
vault status >/dev/null

# Enable KV v2 at 'secret' if not already mounted
if ! vault secrets list -format=json | grep -q '"secret/"'; then
    vault secrets enable -path=secret kv-v2
fi

vault kv put secret/lab-local-dev/mysql \
  root_password="${MYSQL_ROOT_PW}" \
  svc_password="${MYSQL_SVC_PW}" \
  username="${MYSQL_SVC_USER}" \
  database="${MYSQL_DB_NAME}"

vault kv get secret/lab-local-dev/mysql
