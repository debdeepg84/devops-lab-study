# devops-lab-study

A collection of hands-on DevOps practice labs covering Docker, Kubernetes (Minikube), GitLab, and more. Each topic gets its own folder with YAML manifests, command references, and notes.

## Labs

- [minikube-lab](./minikube-lab) — Kubernetes lab using Minikube: namespace setup, Deployment, ClusterIP Service, and Ingress routing, with a command reference (`minikube-kubernetes.md`).
- [helm-charts-lab](./helm-charts-lab) — Helm lab: a custom `mysql-lab` MariaDB chart (StatefulSet, Service, Secret) plus a runbook (`wsl2_devops_lab_helm_mariadb_runbook.md`).
- [startup_scripts](./startup_scripts) — Startup and shutdown scripts for the full local lab stack.

Planned (will be added as labs are practiced):

- Docker labs
- GitLab labs (CI/CD, runners, pipelines)
- Kubernetes cluster labs (other cluster providers)

## Lab setup (startup scripts)

Prerequisites: `docker`, `minikube`, `kubectl`, `helm` (for the Helm lab), and `bash`.

The `startup_scripts` folder contains:

- `start_devops_servers.sh` — starts the lab stack.
- `stop_devops_servers.sh` — stops the lab stack.
- `.env` (optional, not committed) — may provide `VAULT_ROOT_TOKEN`, which is required to start the Vault stack.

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

- `floci` — Floci GCP mock (`floci-gcp`) and Floci UI (`floci-gcp-ui`)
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
