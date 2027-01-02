#!/bin/bash
set -euo pipefail

# Define path to the .env file (parallel to the script)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PARENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$PARENT_DIR/.env"

if [ -f "$ENV_FILE" ]; then
    set -a
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
else
    echo "Error: .env file not found at $ENV_FILE (required at the repo root)." >&2
    exit 1
fi

NETWORK_NAME="${NETWORK_NAME:-devops-net}"
KUBE_CFG="$HOME/minikube/config"
MINIKUBE_LOG_DIR="$HOME/minikube-logs"
PROXY_PID_FILE="$MINIKUBE_LOG_DIR/kubectl-proxy.pid"

echo "=== Stopping DevOps Lab Environment ==="

stop_proxy_8001() {
    # 1. Stop tracked kubectl proxy via PID file if present
    if [ -f "$PROXY_PID_FILE" ]; then
        local tracked_pid
        tracked_pid="$(cat "$PROXY_PID_FILE")"
        if [ -n "$tracked_pid" ] && kill -0 "$tracked_pid" 2>/dev/null; then
            echo "Stopping tracked proxy (PID: $tracked_pid)..."
            kill "$tracked_pid" 2>/dev/null || true
            sleep 1
            if kill -0 "$tracked_pid" 2>/dev/null; then
                kill -9 "$tracked_pid" 2>/dev/null || true
            fi
        fi
        rm -f "$PROXY_PID_FILE"
    fi

    # 2. Catch any lingering listener on port 8001 (fuser, ss, or kubectl proxy cmdline)
    local stale_pids=""
    if command -v fuser >/dev/null 2>&1; then
        stale_pids="$(fuser 8001/tcp 2>/dev/null || true)"
    elif command -v ss >/dev/null 2>&1; then
        stale_pids="$(ss -tlnp 2>/dev/null | grep -E '[:.]8001\b' | grep -oE 'pid=[0-9]+' | cut -d= -f2 || true)"
    fi
    stale_pids="${stale_pids} $(pgrep -f '[k]ubectl.*proxy.*8001' 2>/dev/null || true)"

    for pid in $(echo "$stale_pids" | tr ' ' '\n' | sort -u); do
        if [ -n "$pid" ] && [ "$pid" != "$$" ] && [ "$pid" != "$PPID" ] && kill -0 "$pid" 2>/dev/null; then
            echo "Stopping process holding port 8001 (PID: $pid)..."
            kill "$pid" 2>/dev/null || true
            sleep 1
            if kill -0 "$pid" 2>/dev/null; then
                kill -9 "$pid" 2>/dev/null || true
            fi
        fi
    done
}

stop_proxy_8001

# 3. Detach custom bridge network from minikube BEFORE minikube stop
if command -v docker >/dev/null 2>&1 && docker inspect minikube >/dev/null 2>&1; then
    docker network disconnect "$NETWORK_NAME" minikube >/dev/null 2>&1 || true
fi

# 4. Gracefully stop Minikube cluster even if KUBE_CFG is empty
if command -v minikube >/dev/null 2>&1; then
    [ -s "$KUBE_CFG" ] && export KUBECONFIG="$KUBE_CFG"
    if minikube status >/dev/null 2>&1 || [ "$(docker inspect -f '{{.State.Running}}' minikube 2>/dev/null)" = "true" ]; then
        echo "Stopping Minikube cluster cleanly..."
        minikube stop >/dev/null 2>&1 || true
    fi
fi

# 5. Stop known lab containers (gitlab-runner before gitlab; tolerate individual stop failures)
containers=(
    "gitlab-runner"
    "gitlab"
    "jenkins"
    "vault"
    "prometheus"
    "floci-gcp"
    "floci-gcp-ui"
    "minikube"
)

if command -v docker >/dev/null 2>&1; then
    for container in "${containers[@]}"; do
        if docker ps -a --format '{{.Names}}' | grep -qx "${container}"; then
            if [ "$(docker inspect -f '{{.State.Running}}' "${container}" 2>/dev/null)" = "true" ]; then
                echo "Stopping container: ${container}..."
                docker stop "${container}" >/dev/null 2>&1 || echo "Warning: could not cleanly stop ${container}" >&2
            fi
        fi
    done
fi

echo "=== Lab Environment Stopped Successfully! ==="
echo "Network '$NETWORK_NAME', kubeconfig '$KUBE_CFG', and all data volumes remain intact."
