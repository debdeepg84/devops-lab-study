#!/bin/bash
set -euo pipefail

# Define path to the .env file (parallel to the script)
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PARENT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$PARENT_DIR/.env"

# 1. Load environment variables from .env if it exists
if [ -f "$ENV_FILE" ]; then
    echo "Loading environment variables from .env..."
    set -a
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
else
    echo "Error: .env file not found at $ENV_FILE (required at the repo root)." >&2
    exit 1
fi

# Defaults
NETWORK_NAME="${NETWORK_NAME:-devops-net}"
KUBE_CFG="$HOME/minikube/config"
MINIKUBE_LOG_DIR="$HOME/minikube-logs"
PROXY_PID_FILE="$MINIKUBE_LOG_DIR/kubectl-proxy.pid"
DASHBOARD_TIMEOUT_SEC="${DASHBOARD_TIMEOUT_SEC:-120}"

# Ensure host persistence directories exist
mkdir -p \
    "$HOME/floci/data" \
    "$HOME/gitlab/config" "$HOME/gitlab/logs" "$HOME/gitlab/data" \
    "$HOME/gitlab-runner/config" \
    "$HOME/jenkins/data" \
    "$HOME/prometheus/data" "$HOME/prometheus/config" \
    "$HOME/vault/data" "$HOME/vault/config" \
    "$MINIKUBE_LOG_DIR" \
    "$HOME/minikube"

# Reusable helper to safely clear any stale kubectl proxy or port 8001 listener
stop_proxy_8001() {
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

    local stale_pids=""
    if command -v fuser >/dev/null 2>&1; then
        stale_pids="$(fuser 8001/tcp 2>/dev/null || true)"
    elif command -v ss >/dev/null 2>&1; then
        stale_pids="$(ss -tlnp 2>/dev/null | grep -E '[:.]8001\b' | grep -oE 'pid=[0-9]+' | cut -d= -f2 || true)"
    fi
    stale_pids="${stale_pids} $(pgrep -f 'kubectl.*proxy.*8001' 2>/dev/null || true)"

    for pid in $(echo "$stale_pids" | tr ' ' '\n' | sort -u); do
        if [ -n "$pid" ] && [ "$pid" != "$$" ] && [ "$pid" != "$PPID" ] && kill -0 "$pid" 2>/dev/null; then
            echo "Stopping existing proxy/listener on port 8001 (PID: $pid)..."
            kill "$pid" 2>/dev/null || true
            sleep 1
            if kill -0 "$pid" 2>/dev/null; then
                kill -9 "$pid" 2>/dev/null || true
            fi
        fi
    done
}

start_network() {
    echo "Ensuring Docker network '$NETWORK_NAME' exists..."
    docker network inspect "$NETWORK_NAME" >/dev/null 2>&1 || docker network create "$NETWORK_NAME" >/dev/null
}

start_floci() {
    local net_name="${NETWORK_NAME:-devops-net}"
    local gcp_project="${FLOCI_GCP_PROJECT:-lab-local-project}"
    local gcp_hostname="${FLOCI_GCP_HOSTNAME:-lab.local}"
    local gcp_base_url="${FLOCI_GCP_BASE_URL:-http://lab.local:4588}"
    local gcp_version="${FLOCI_GCP_VERSION:-latest}"
    local storage_mode="${FLOCI_GCP_STORAGE_MODE:-hybrid}"
    local persistent_path="${FLOCI_GCP_STORAGE_PERSISTENT_PATH:-/app/data}"
    local data_dir="${FLOCI_DATA_DIR:-$HOME/floci/data}"
    local recreate="${RECREATE_FLOCI:-false}"

    echo "--- Starting Floci Stack (Persistent: ${storage_mode}) ---"
    mkdir -p "$data_dir"

    if [ "$recreate" = "true" ]; then
        docker rm -f floci-gcp floci-gcp-ui >/dev/null 2>&1 || true
    elif docker container inspect floci-gcp >/dev/null 2>&1; then
        local current_mode
        current_mode="$(docker inspect floci-gcp --format '{{range .Config.Env}}{{println .}}{{end}}' \
            | awk -F= '/^FLOCI_GCP_STORAGE_MODE=/{print $2}')"
        if [ "$current_mode" != "$storage_mode" ]; then
            echo "Recreating floci-gcp: storage mode '${current_mode:-unset}' -> '${storage_mode}'"
            docker rm -f floci-gcp >/dev/null 2>&1 || true
        fi
    fi

    echo "Starting Floci GCP Mock..."
    if docker container inspect floci-gcp >/dev/null 2>&1; then
        docker start floci-gcp >/dev/null
    else
        docker run -d \
          --name floci-gcp \
          --restart unless-stopped \
          --network "$net_name" \
          --add-host="lab.local:127.0.0.1" \
          -p 4588:4588 \
          -v "${data_dir}:${persistent_path}" \
          -e "FLOCI_GCP_PROJECT=${gcp_project}" \
          -e "FLOCI_GCP_HOSTNAME=${gcp_hostname}" \
          -e "FLOCI_GCP_BASE_URL=${gcp_base_url}" \
          -e "FLOCI_GCP_STORAGE_MODE=${storage_mode}" \
          -e "FLOCI_GCP_STORAGE_PERSISTENT_PATH=${persistent_path}" \
          "floci/floci-gcp:${gcp_version}" >/dev/null
    fi

    echo "Starting Floci UI (Port 4500)..."
    if docker container inspect floci-gcp-ui >/dev/null 2>&1; then
        docker start floci-gcp-ui >/dev/null
    else
        docker run -d \
          --name floci-gcp-ui \
          --restart unless-stopped \
          --network "$net_name" \
          --add-host="lab.local:127.0.0.1" \
          -p 4500:4500 \
          -e "FLOCI_GCP_ENDPOINT=http://floci-gcp:4588" \
          -e "FLOCI_GCP_PROJECT=${gcp_project}" \
          floci/floci-ui:latest >/dev/null
    fi
}

start_gitlab() {
    echo "--- Starting GitLab Stack ---"

    echo "Starting GitLab Server (Port 8087)..."
    if docker inspect gitlab >/dev/null 2>&1; then
        docker start gitlab >/dev/null
    else
        docker run -d \
          --hostname lab.local \
          --net "$NETWORK_NAME" \
          -p 8087:8087 \
          --name gitlab \
          --restart always \
          -e GITLAB_OMNIBUS_CONFIG="external_url 'http://lab.local:8087'; nginx['listen_port'] = 8087; nginx['listen_https'] = false;" \
          -v "$HOME/gitlab/config:/etc/gitlab" \
          -v "$HOME/gitlab/logs:/var/log/gitlab" \
          -v "$HOME/gitlab/data:/var/opt/gitlab" \
          gitlab/gitlab-ce:latest >/dev/null
    fi

    echo "Starting GitLab Runner..."
    if docker inspect gitlab-runner >/dev/null 2>&1; then
        docker start gitlab-runner >/dev/null
    else
        docker run -d \
          --name gitlab-runner \
          --net "$NETWORK_NAME" \
          --restart always \
          -v /var/run/docker.sock:/var/run/docker.sock \
          -v "$HOME/gitlab-runner/config:/etc/gitlab-runner" \
          gitlab/gitlab-runner:latest >/dev/null
    fi
}

start_jenkins() {
    echo "--- Starting Jenkins Stack ---"
    echo "Starting Jenkins (Port 8989 - avoiding Tomcat 8080)..."
    if docker inspect jenkins >/dev/null 2>&1; then
        docker start jenkins >/dev/null
    else
        docker run -d \
          --name jenkins \
          --net "$NETWORK_NAME" \
          --restart always \
          -p 8989:8080 -p 50000:50000 \
          -v "$HOME/jenkins/data:/var/jenkins_home" \
          -v /var/run/docker.sock:/var/run/docker.sock \
          jenkins/jenkins:lts >/dev/null
    fi
}

start_vault() {
    echo "--- Starting Vault Stack (Persistent File Backend) ---"
    local vault_data_dir="${VAULT_DATA_DIR:-$HOME/vault/data}"
    local vault_config_dir="${VAULT_CONFIG_DIR:-$HOME/vault/config}"
    local vault_hcl="${vault_config_dir}/vault.hcl"
    local recreate_vault="${RECREATE_VAULT:-false}"

    mkdir -p "$vault_data_dir" "$vault_config_dir"

    if [ ! -f "$vault_hcl" ]; then
        cat <<'EOF' > "$vault_hcl"
storage "file" {
  path = "/vault/file"
}

listener "tcp" {
  address     = "0.0.0.0:8200"
  tls_disable = 1
}

disable_mlock = true
ui = true
EOF
    fi

    if [ "$recreate_vault" = "true" ]; then
        docker rm -f vault >/dev/null 2>&1 || true
    fi

    if docker ps -a --format '{{.Names}}' | grep -qx "vault"; then
        if [ "$(docker inspect -f '{{.State.Running}}' vault 2>/dev/null)" = "true" ]; then
            echo "Vault container is already running."
        else
            echo "Starting existing Vault container..."
            docker start vault >/dev/null
        fi
    else
        echo "Creating HashiCorp Vault container (Port 8200, persistent storage)..."
        docker run -d \
          --name vault \
          --net "$NETWORK_NAME" \
          --restart always \
          -p 8200:8200 \
          -v "${vault_data_dir}:/vault/file" \
          -v "${vault_config_dir}:/vault/config" \
          -e "SKIP_SETCAP=1" \
          "${VAULT_IMAGE:-hashicorp/vault:latest}" server -config=/vault/config/vault.hcl >/dev/null
    fi

    echo "Checking Vault status at http://127.0.0.1:8200 ..."
    for _ in $(seq 1 20); do
        if curl -sf "http://127.0.0.1:8200/v1/sys/health" >/dev/null 2>&1; then
            break
        fi
        sleep 1
    done
    echo "Run 'VAULT_ADDR=http://127.0.0.1:8200 vault status' to check init/seal state."
}

start_prometheus() {
    echo "--- Starting Prometheus Stack ---"
    echo "Starting Prometheus (Port 9999 - avoiding Actuator 9090)..."

    PROM_DIR="$HOME/prometheus"
    PROM_DATA_DIR="$PROM_DIR/data"
    PROM_CONFIG_DIR="$PROM_DIR/config"

    mkdir -p "$PROM_DATA_DIR" "$PROM_CONFIG_DIR"

    if [ ! -f "$PROM_CONFIG_DIR/prometheus.yml" ]; then
        cat <<EOF > "$PROM_CONFIG_DIR/prometheus.yml"
global:
  scrape_interval: 15s

scrape_configs:
- job_name: 'prometheus'
    static_configs:
- targets: ['localhost:9090']
EOF
    fi

    if [ "$(stat -c '%u' "$PROM_DATA_DIR" 2>/dev/null || echo '')" != "65534" ]; then
        if sudo -n true 2>/dev/null; then
            sudo chown -R 65534:65534 "$PROM_DATA_DIR"
        else
            echo "Note: Run 'sudo chown -R 65534:65534 $PROM_DATA_DIR' if Prometheus logs permission errors."
        fi
    fi

    if docker ps -a --format '{{.Names}}' | grep -qx "prometheus"; then
        if [ "$(docker inspect -f '{{.State.Running}}' prometheus 2>/dev/null)" = "true" ]; then
            echo "Prometheus container is already running."
        else
            echo "Starting existing Prometheus container..."
            docker start prometheus >/dev/null
        fi
    else
        echo "Creating and starting a new Prometheus container..."
        docker run -d \
          --name prometheus \
          --net "$NETWORK_NAME" \
          --restart always \
          -p 9999:9090 \
          -v "$PROM_CONFIG_DIR/prometheus.yml:/etc/prometheus/prometheus.yml" \
          -v "$PROM_DATA_DIR:/prometheus" \
          prom/prometheus:latest >/dev/null
    fi

    echo "Access Prometheus at: http://localhost:9999"
}

start_minikube() {
    echo "--- Starting Minikube Cluster & Dashboard ---"
    if ! command -v minikube >/dev/null 2>&1; then
        echo "Error: minikube binary not found on PATH." >&2
        return 1
    fi

    export KUBECONFIG="$KUBE_CFG"
    mkdir -p "$(dirname "$KUBECONFIG")" "$MINIKUBE_LOG_DIR"

    local minikube_data_dir="${MINIKUBE_DATA_DIR:-$HOME/minikube/data}"
    local mount_spec="${minikube_data_dir}:/mnt/host-data"
    mkdir -p "$minikube_data_dir"

    # Preserve existing isolated kubeconfig if non-empty; bootstrap only if missing/empty
    if [ ! -s "$KUBECONFIG" ]; then
        if [ -s "$HOME/.kube/config" ]; then
            cp "$HOME/.kube/config" "$KUBECONFIG"
        else
            touch "$KUBECONFIG"
        fi
    fi

    # Detach custom bridge network BEFORE minikube start to prevent multi-IP StartHost failure
    if docker inspect minikube >/dev/null 2>&1; then
        docker network disconnect "$NETWORK_NAME" minikube >/dev/null 2>&1 || true
    fi

    # Resume existing cluster if present; start with --driver=docker only when absent
    if minikube status >/dev/null 2>&1 || docker ps -a --format '{{.Names}}' | grep -qx "minikube"; then
        if [ "$(docker inspect -f '{{.State.Running}}' minikube 2>/dev/null)" = "true" ] && minikube status >/dev/null 2>&1; then
            echo "Minikube cluster and container are already running."
        else
            echo "Resuming existing Minikube cluster (preserving cluster state, secrets, and PVCs)..."
            minikube start --mount --mount-string="$mount_spec" > "$MINIKUBE_LOG_DIR/minikube-start.log" 2>&1
            echo "Minikube control-plane resumed!"
        fi
    else
        echo "No existing Minikube cluster found. Creating initial cluster..."
        minikube start --driver=docker --mount --mount-string="$mount_spec" > "$MINIKUBE_LOG_DIR/minikube-start.log" 2>&1
        echo "Minikube cluster created!"
    fi

    # Reconnect to shared Docker network only AFTER minikube start succeeds
    if docker inspect minikube >/dev/null 2>&1 && \
       ! docker network inspect "$NETWORK_NAME" --format '{{range .Containers}}{{.Name}} {{end}}' 2>/dev/null | grep -qw "minikube"; then
        echo "Connecting Minikube to shared network: $NETWORK_NAME..."
        docker network connect "$NETWORK_NAME" minikube 2>/dev/null || true
    fi

    echo "Syncing Minikube context into $KUBECONFIG..."
    minikube update-context >/dev/null 2>&1 || true

    echo "Ensuring dashboard addon is enabled..."
    minikube addons enable dashboard >/dev/null 2>&1 || true

    echo "Waiting for dashboard pods to become healthy (timeout: ${DASHBOARD_TIMEOUT_SEC}s)..."
    local elapsed=0
    until kubectl --kubeconfig="$KUBECONFIG" get deployment kubernetes-dashboard \
        -n kubernetes-dashboard -o jsonpath='{.status.availableReplicas}' 2>/dev/null | grep -q "1"; do
        if [ "$elapsed" -ge "$DASHBOARD_TIMEOUT_SEC" ]; then
            echo ""
            echo "Warning: Dashboard did not become ready within ${DASHBOARD_TIMEOUT_SEC}s. Continuing..."
            break
        fi
        sleep 3
        elapsed=$((elapsed + 3))
        echo -n "."
    done
    echo ""

    # Actively clear any stale proxy or port 8001 listener before binding
    stop_proxy_8001

    echo "Launching Kubernetes proxy on port 8001..."
    nohup kubectl --kubeconfig="$KUBECONFIG" proxy --address='127.0.0.1' --port=8001 --accept-hosts='.*' \
        > "$MINIKUBE_LOG_DIR/kubectl-proxy.log" 2>&1 &
    local proxy_pid=$!
    echo "$proxy_pid" > "$PROXY_PID_FILE"

    sleep 1
    if kill -0 "$proxy_pid" 2>/dev/null; then
        echo "Kubernetes proxy running (PID: $proxy_pid) on 127.0.0.1:8001."
        echo "Dashboard URL: http://127.0.0.1:8001/api/v1/namespaces/kubernetes-dashboard/services/http:kubernetes-dashboard:/proxy/"
    else
        echo "Error: kubectl proxy failed to stay running. See $MINIKUBE_LOG_DIR/kubectl-proxy.log" >&2
        cat "$MINIKUBE_LOG_DIR/kubectl-proxy.log" >&2 || true
        return 1
    fi
}

# Ensure shared Docker network exists
start_network

# Handle arguments safely using an array
if [ $# -eq 0 ]; then
    TARGETS=("all")
else
    TARGETS=("$@")
fi

for arg in "${TARGETS[@]}"; do
    case "$arg" in
        floci)      start_floci ;;
        gitlab)     start_gitlab ;;
        jenkins)    start_jenkins ;;
        vault)      start_vault ;;
        prometheus) start_prometheus ;;
        minikube)   start_minikube ;;
        all)
            start_floci
            start_gitlab
            start_jenkins
            start_vault
            start_prometheus
            start_minikube
            ;;
        *)
            echo "Invalid component option: $arg" >&2
            echo "Usage: ./start_devops_servers.sh [all|floci|gitlab|jenkins|vault|prometheus|minikube]" >&2
            exit 1
            ;;
    esac
done

echo ""
echo "=== DevOps Lab Command Complete! ==="
docker ps --format "table {{.Names}}\t{{.Status}}\t{{.Ports}}"
