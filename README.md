# devops-lab-study

A collection of hands-on DevOps practice labs covering Docker, Kubernetes (Minikube), GitLab, and more. Each topic gets its own folder with YAML manifests, command references, and notes.

Currently available:

- [minikube-lab](./minikube-lab) — Kubernetes lab using Minikube: namespace setup, Deployment, ClusterIP Service, and Ingress routing, with a command reference.

Planned (will be added as labs are practiced):

- Docker labs
- GitLab labs (CI/CD, runners, pipelines)
- Kubernetes cluster labs (other cluster providers, Helm, etc.)

Guidelines for adding a new lab:

- Keep the folder name short and descriptive (e.g. `minikube-lab`).
- Include the manifests/commands used, so the lab is reproducible.
- Do not include any personal or machine-specific information (usernames, hostnames, IPs, credentials) — keep everything generic and local.
