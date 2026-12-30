# devops-lab-study

A collection of hands-on DevOps practice labs covering Docker, Kubernetes (Minikube), GitLab, and more. Each topic gets its own folder with YAML manifests, command references, and notes.

## Labs

- [minikube-lab](./minikube-lab) — Kubernetes lab using Minikube: namespace setup, Deployment, ClusterIP Service, and Ingress routing, with a command reference (`minikube-kubernetes.md`).
- [helm-charts-lab](./helm-charts-lab) — Helm lab: a custom `mysql-lab` MariaDB chart (StatefulSet, Service, Secret) plus a runbook (`wsl2_devops_lab_helm_mariadb_runbook.md`).
- [vault-demo](./vault-demo) — Vault CLI lab: install the Vault CLI on WSL2, verify connectivity to the running Vault container, and seed MariaDB credentials into Vault KV v2; runbook (`vault-demo/wsl2_devops_lab_vault_cli_secret_setup.md`), script `addCredsToVault.sh`.
- [helm_eso_crd](./helm_eso_crd) — installs the External Secrets Operator CRDs and release into Minikube via Helm (`addESOCrdMinikube.sh`).
- [external_secrets_minikube_lab](./external_secrets_minikube_lab) — SecretStore (Vault provider) and ExternalSecret manifests that sync Vault KV v2 data into a Kubernetes Secret in the `lab-local-dev` namespace; scripts `createMySqlSecretsFromVault.sh`, manifests `secretstore-vault.yaml`, `externalsecret-mysql.yaml`.
- [vault-eso-minikube-lab.md](./vault-eso-minikube-lab.md) — end-to-end runbook for the Vault → ESO CRD → SecretStore → ExternalSecret flow.
- [floci_storage_pv_lab](./floci_storage_pv_lab) — Persistent GCS storage lab: Minikube hostpath CSI (`csi-hostpath-sc`) PVC + sidecar pod syncing `probe.txt` into the `floci-gcp` GCS emulator, plus root-cause analysis of the `FLOCI_GCP_STORAGE_MODE=hybrid` fix; runbook (`devops_lab_floci_persistent_storage_csi_runbook.md`), scripts `applyFlociStorageLab.sh`, `flociStorageMinikubewireup.sh`, manifests `pvc-csi-staging.yaml`, `floci-sidecar-pod.yaml`, `flociStorageDemo.yaml`.
- [startup_scripts](./startup_scripts) — Startup and shutdown scripts for the full local lab stack.

Planned (will be added as labs are practiced):

- Docker labs
- GitLab labs (CI/CD, runners, pipelines)
- Kubernetes cluster labs (other cluster providers)

## Vault → External Secrets Operator lab

A concrete lab that spans Vault, the External Secrets Operator CRD, a SecretStore, and an ExternalSecret:

1. Seed MariaDB credentials into Vault KV v2 (`vault-demo/addCredsToVault.sh`, using values from `.env`).
2. Install the ESO CRDs and release into Minikube (`helm_eso_crd/addESOCrdMinikube.sh`).
3. Create a `SecretStore` backed by Vault and an `ExternalSecret` that maps the Vault KV entries into a Kubernetes Secret in the `lab-local-dev` namespace (`external_secrets_minikube_lab/createMySqlSecretsFromVault.sh`).

Full step-by-step instructions and troubleshooting: [vault-eso-minikube-lab.md](./vault-eso-minikube-lab.md).

## Lab setup (startup scripts)

Prerequisites: `docker`, `minikube`, `kubectl`, `helm` (for the Helm lab), and `bash`.

The `startup_scripts` folder contains:

- `start_devops_servers.sh` — starts the lab stack.
- `stop_devops_servers.sh` — stops the lab stack.

`.env` lives at the repo root (one level above `startup_scripts/`). It is not committed; the start/stop scripts source it from there and exit if it is missing. Required values:

- `VAULT_ROOT_TOKEN` — root token for the Vault dev server.
- `MYSQL_ROOT_PW`, `MYSQL_SVC_PW`, `MYSQL_SVC_USER`, `MYSQL_DB_NAME` — MariaDB credentials used by the Vault/ESO lab.

Optional Floci values (sensible defaults are built in): `FLOCI_GCP_PROJECT`, `FLOCI_GCP_HOSTNAME`, `FLOCI_GCP_BASE_URL`, `FLOCI_GCP_VERSION`, `FLOCI_DATA_DIR`, `FLOCI_GCP_STORAGE_MODE`, `FLOCI_GCP_STORAGE_PERSISTENT_PATH`, `RECREATE_FLOCI`. See the [floci_storage_pv_lab runbook](./floci_storage_pv_lab/devops_lab_floci_persistent_storage_csi_runbook.md) for details.

Usage:

```bash
./start_devops_servers.sh            # no args: same as `all`
./start_devops_servers.sh all       # or target a single component
./start_devops_servers.sh floci
./start_devops_servers.sh gitlab
./start_devops_servers.sh jenkins
./start_devops_servers.sh vault
./start_devops_servers.sh prometheus
./start_devops_servers.sh minikube
./stop_devops_servers.sh
```

The start script brings up the entire stack, component by component:

- `floci` — Floci GCP mock (`floci-gcp`, persistent `hybrid` storage with `$HOME/floci/data` bind-mounted at `/app/data`) and Floci UI (`floci-gcp-ui`); set `RECREATE_FLOCI=true` to force-recreate both containers
- `gitlab` — GitLab server (`gitlab`) and GitLab Runner (`gitlab-runner`)
- `jenkins` — Jenkins (`jenkins`)
- `vault` — HashiCorp Vault in dev mode (`vault`)
- `prometheus` — Prometheus (`prometheus`)
- `minikube` — Minikube cluster with the dashboard addon, plus a `kubectl proxy` on `127.0.0.1:8001`

Access endpoints:

| Service | Access |
| --- | --- |
| Floci UI | `http://localhost:4500` |
| Floci GCP API | `http://lab.local:4588` |
| GitLab | `http://lab.local:8087` |
| Jenkins | `http://localhost:8989` |
| Vault | `http://localhost:8200` |
| Prometheus | `http://localhost:9999` |
| Minikube dashboard | `http://127.0.0.1:8001/api/v1/namespaces/kubernetes-dashboard/services/http:kubernetes-dashboard:/proxy/` |

Notes:

- Host directories under `$HOME` (e.g. `$HOME/floci`, `$HOME/gitlab`, `$HOME/jenkins`, `$HOME/prometheus`, `$HOME/vault`) are created automatically; data persists across restarts.
- The Minikube kubeconfig is isolated at `$HOME/minikube/config`.
- The custom Docker network (default `devops-net`) is managed by the scripts.

Guidelines for adding a new lab:

- Keep the folder name short and descriptive (e.g. `minikube-lab`).
- Include the manifests/commands used, so the lab is reproducible.
- Do not include any personal or machine-specific information (usernames, hostnames, IPs, credentials) — keep everything generic and local.

## SOP (Standard Operating Procedure)

The SOP for the startup scripts is: start the lab, verify it, then stop it.

1. Start the lab: `./start_devops_servers.sh all`
2. Verify it is running: `docker ps` (or check the access endpoints in the table above)
3. Stop the lab: `./stop_devops_servers.sh`
