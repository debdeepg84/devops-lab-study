# DevOps Lab Runbook: Persistent GCS Storage (`floci-gcp`) & CSI Sidecar Wiring on WSL2 / Minikube

## 1. Environment & Lab Topology

* **Host Environment:** Ubuntu on WSL2 (example home path: `/home/debg`), `/etc/hosts` entry `127.0.0.1 lab.local`.
* **Container Engine & Network:** Docker bridge network `devops-net`; `floci-gcp` — image `floci/floci-gcp`, tag from `FLOCI_GCP_VERSION` (default `latest`), Quarkus native binary — reachable on the `devops-net` bridge at the container IP (e.g. `172.18.0.7:4588` in this lab run; find it with `docker network inspect devops-net`); UI container `floci-gcp-ui` on port `4500`.
* **GCP Emulator Identity:** Default project `lab-local-project`, GCS bucket `lab-local-dev-objects`, test object `probe.txt`.
* **Persistence & CSI:** Host directory `$HOME/floci/data` mounted into `floci-gcp` at `/app/data`; Minikube hostpath CSI storage class `csi-hostpath-sc` in namespace `lab-local-dev`.
* **Upcoming Stack Integration:** Combining Vault + External Secrets Operator (`mysql-vault-secret`), MariaDB (`mysql-0`), and `floci-gcp` with a Spring Boot microservice.

### Lab Directory (`floci_storage_pv_lab`)
* `applyFlociStorageLab.sh` — Orchestrates applying the PVC, sidecar pod manifest, and lab setup steps in `lab-local-dev`.
* `pvc-csi-staging.yaml` — Defines the staging `PersistentVolumeClaim` bound through Minikube's hostpath CSI driver (`csi-hostpath-sc`).
* `floci-sidecar-pod.yaml` — Defines pod `floci-storage-demo` containing `app-worker` and `floci-sync-sidecar` sharing staging storage and uploading `probe.txt` to `floci-gcp`.
* `flociStorageMinikubewireup.sh` — Wires endpoint/network reachability and bucket/probe checks between Minikube (`lab-local-dev`) and `floci-gcp` on Docker network `devops-net`.
* `flociStorageDemo.yaml` — Alternate demo pod (`floci-storage-demo-1`) with `demo-worker` and `floci-sync-sidecar-1` sharing an `emptyDir` staging volume; the worker writes `/staging/note.txt` and the sidecar creates the bucket and uploads `note.txt` to `floci-gcp`.
* `image.png` … `image-4.png` — Screenshots referenced at the bottom of this runbook.

---

## 2. Step-by-Step Discovery, CSI Investigation & Root-Cause Fixes

### Phase 1: Discovering CSI Drivers & StorageClasses in Minikube
Before binding `pvc-csi-staging.yaml`, inspect what CSI drivers and StorageClasses exist in Minikube and ensure the hostpath CSI addon/driver is active:

```bash
# 1. Check StorageClasses and default provisioner
kubectl get storageclass

# 2. Check CSI driver objects and storage pods in kube-system (or csi namespace)
kubectl get csidrivers
kubectl get pods -A | grep -iE 'csi|hostpath|storage'

# 3. Enable Minikube CSI hostpath driver if not already active
minikube addons enable csi-hostpath-driver
minikube addons enable volumesnapshots
```

* **What to verify:** `csi-hostpath-sc` appears in `kubectl get storageclass`, `kubectl get csidrivers` lists the hostpath CSI driver, and CSI controller/node pods are `Running`.

### Phase 2: Applying PVC, Pod & Wire-Up Scripts (`floci_storage_pv_lab`)
Apply and inspect the manifests and scripts in `floci_storage_pv_lab` to verify resource creation and sidecar behavior:

```bash
cd ~/devops-lab-study/floci_storage_pv_lab
ls -la

# Run the lab apply / wire-up scripts
./applyFlociStorageLab.sh
./flociStorageMinikubewireup.sh

# Inspect PVC binding and pod container states in lab-local-dev
kubectl -n lab-local-dev get pvc,pod
kubectl -n lab-local-dev describe pod floci-storage-demo
```

* **What to verify:** `pvc-csi-staging` reaches `Bound` status against `csi-hostpath-sc`, and `floci-storage-demo` shows both `app-worker` and `floci-sync-sidecar` in `Running` state.

### Phase 3: Isolating Why `$HOME/floci/data` Was Empty Despite `FLOCI_GCP_STORAGE_PERSISTENT_PATH=/app/data`
When the sidecar began uploading `probe.txt` after bucket creation, `$HOME/floci/data` still contained no files. Running targeted diagnostic commands exposed the exact reason:

```bash
# 1. Check host bind-mount directory contents
find "$HOME/floci/data" -maxdepth 4 -ls

# 2. Inspect floci-gcp environment variables
docker inspect floci-gcp --format '{{range .Config.Env}}{{println .}}{{end}}' | grep -iE 'floci|storage|data|project'

# 3. Check /app and /app/data inside the container
docker exec floci-gcp sh -c 'ls -la /app /app/data 2>/dev/null || true'

# 4. Handle minimal container image lacking 'ps' by reading /proc/1/cmdline and docker diff
docker exec floci-gcp sh -c 'tr "\0" " " < /proc/1/cmdline; echo ""'
docker diff floci-gcp

# 5. Check boot log for actual storage engine selection
docker logs floci-gcp 2>&1 | grep -iE 'Storage:|persist|storage|data|mode' | head -n 30
```

* **Root Cause Found:** The boot log showed `Storage: memory Path: /app/data`. Setting `FLOCI_GCP_STORAGE_PERSISTENT_PATH=/app/data` alone does not change the storage engine; `FLOCI_GCP_STORAGE_MODE=hybrid` is required on `floci-gcp` to write state to disk (whereas `floci-gcp-ui` only connects over HTTP and does not need `FLOCI_GCP_STORAGE_MODE=hybrid`).
* **Minimal Container Note:** `floci-gcp` omits `ps` (`procps`), so reading `/proc/1/cmdline` and running `docker diff floci-gcp` is the clean way to inspect the running process and writable overlay layer without installing tools into the image.
* **UID & Lock File Note:** In `hybrid` mode, `floci-gcp` creates `.floci-gcp.lock` and `projects.json` under UID `1001` (`1001:root`). Avoid running two `floci-gcp` containers against the same host directory simultaneously.

---

## 3. Fixing the Startup Script & `.env` (`../.env` + `startup_scripts/start_devops_servers.sh`)

Update `../.env` (repo root, one level above the script) and the `start_floci` function in `startup_scripts/start_devops_servers.sh` so that `FLOCI_GCP_STORAGE_MODE=hybrid` is enforced and any container running a different mode is recreated idempotently.

### `../.env` Configuration
```dotenv
FLOCI_GCP_PROJECT=lab-local-project
FLOCI_GCP_HOSTNAME=lab.local
FLOCI_GCP_BASE_URL=http://lab.local:4588
FLOCI_GCP_VERSION=latest
FLOCI_DATA_DIR=${HOME}/floci/data
FLOCI_GCP_STORAGE_MODE=hybrid
FLOCI_GCP_STORAGE_PERSISTENT_PATH=/app/data
RECREATE_FLOCI=false
```

### `start_floci` (as implemented in `startup_scripts/start_devops_servers.sh`)
```bash
start_floci() {
    local net_name="${NETWORK_NAME:-devops-net}"
    local gcp_project="${FLOCI_GCP_PROJECT:-lab-local-project}"
    local gcp_hostname="${FLOCI_GCP_HOSTNAME:-lab.local}"
    local gcp_base_url="${FLOCI_GCP_BASE_URL:-http://lab.local:4588}"
    local gcp_version="${FLOCI_GCP_VERSION:-latest}"
    local data_dir="${FLOCI_DATA_DIR:-$HOME/floci/data}"
    local recreate="${RECREATE_FLOCI:-false}"

    echo "--- Starting Floci Stack (Persistent) ---"
    mkdir -p "$data_dir"

    if [ "$recreate" = "true" ]; then
        docker rm -f floci-gcp floci-gcp-ui >/dev/null 2>&1 || true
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
          -v "${data_dir}:/app/data" \
          -e "FLOCI_GCP_PROJECT=${gcp_project}" \
          -e "FLOCI_GCP_HOSTNAME=${gcp_hostname}" \
          -e "FLOCI_GCP_BASE_URL=${gcp_base_url}" \
          -e "FLOCI_GCP_STORAGE_MODE=hybrid" \
          -e "FLOCI_GCP_STORAGE_PERSISTENT_PATH=/app/data" \
          "floci/floci-gcp:${gcp_version}" >/dev/null
    fi
}
```

Notes:
- Existing containers are reused via `docker container inspect` + `docker start` (idempotent); `RECREATE_FLOCI=true` removes and recreates both `floci-gcp` and `floci-gcp-ui`.
- The fixed IP (`--ip 172.18.0.7`) and the `docker.sock` bind mount were removed; `lab.local` is resolved via `--add-host=lab.local:127.0.0.1`. The `floci-gcp` container IP on `devops-net` is discovered via `docker network inspect devops-net` (e.g. `172.18.0.7:4588` in this lab run).
- The data host directory is `${FLOCI_DATA_DIR:-$HOME/floci/data}` and is bind-mounted at `/app/data`; `FLOCI_GCP_STORAGE_MODE=hybrid` and `FLOCI_GCP_STORAGE_PERSISTENT_PATH=/app/data` are hardcoded for the `floci-gcp` container.

---

## 4. End-to-End Verification Checklist

### Step A: Persistence & Host Filesystem Check
```bash
docker logs floci-gcp 2>&1 | grep -i "Storage:" | tail -n 5
ls -la "$HOME/floci/data"
find "$HOME/floci/data" -maxdepth 4 -ls
```
* **Expected result:** Log prints `Storage: hybrid Path: /app/data`, and `$HOME/floci/data` shows `.floci-gcp.lock` and `projects.json` owned by UID `1001`.

### Step B: Bucket & Hostname (`127.0.0.1` -> `lab.local`) Check
```bash
grep -E 'lab\.local' /etc/hosts || true
curl -sS -o /dev/null -w "%{http_code}\n" \
  -X POST "http://127.0.0.1:4588/storage/v1/b?project=lab-local-project" \
  -H "Content-Type: application/json" \
  -d '{"name":"lab-local-dev-objects"}'
curl -sS "http://127.0.0.1:4588/storage/v1/b?project=lab-local-project"
echo ""
```
* **Expected result:** `127.0.0.1 lab.local` is present in `/etc/hosts`, bucket creation returns `200`/`201` (or `409` if already exists), and listing buckets returns `lab-local-dev-objects`.

### Step C: Minikube Sidecar (`floci-sync-sidecar` in `floci-storage-demo`) & Restart Durability
```bash
# 1. Check pod status and sidecar logs
kubectl -n lab-local-dev get pod floci-storage-demo
kubectl -n lab-local-dev logs floci-storage-demo -c floci-sync-sidecar --tail=30

# 2. Read object metadata from inside floci-sync-sidecar
#    (use the floci-gcp container IP on devops-net, e.g. 172.18.0.7:4588 in this lab)
kubectl -n lab-local-dev exec floci-storage-demo -c floci-sync-sidecar -- \
  curl -sS "http://172.18.0.7:4588/storage/v1/b/lab-local-dev-objects/o/probe.txt"
echo ""

# 3. Restart floci-gcp and confirm probe.txt survives
docker restart floci-gcp
curl -sS "http://127.0.0.1:4588/storage/v1/b/lab-local-dev-objects/o/probe.txt"
echo ""
ls -la "$HOME/floci/data"
```
* **Expected result:** Sidecar logs show active `probe.txt` uploads with incrementing `generation` IDs (`size: "57"`), `kubectl exec` returns object metadata, and `probe.txt` survives `docker restart floci-gcp`.

## Screenshots
![alt text](image.png)
![alt text](image-1.png)
![alt text](image-2.png)
![alt text](image-3.png)
![listing floci/data](image-4.png)

## Further Testing

Apply the alternate demo pod manifest (`flociStorageDemo.yaml`, pod `floci-storage-demo-1`) and verify that its files persist in `floci-gcp` cloud storage:

```bash
kubectl apply -f flociStorageDemo.yaml

# 1. Check object metadata
curl -sS "http://127.0.0.1:4588/storage/v1/b/lab-local-dev-objects/o/note.txt"
echo ""

# 2. Download object content
curl -sS "http://127.0.0.1:4588/storage/v1/b/lab-local-dev-objects/o/note.txt?alt=media"
echo ""
```
