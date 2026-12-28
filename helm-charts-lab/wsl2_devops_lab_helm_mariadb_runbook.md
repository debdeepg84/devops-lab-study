# WSL2 DevOps Lab: Helm-Based MariaDB (`mysql-lab`) Runbook

## 1. Helm Installation & Environment Verification

Run these checks first in your Ubuntu WSL2 shell to confirm Helm, `kubectl`, your isolated kubeconfig, and the `lab-local-dev` namespace before installing or mutating anything:

```bash
export KUBECONFIG="$HOME/minikube/config"

# Verify Helm and kubectl binaries
helm version --short
kubectl version --client --short

# Confirm kubeconfig is non-empty and cluster is reachable
test -s "$KUBECONFIG" && echo "Kubeconfig present: $KUBECONFIG"
kubectl cluster-info
kubectl get nodes

# Ensure target namespace exists
kubectl create namespace lab-local-dev --dry-run=client -o yaml | kubectl apply -f -
```

If `helm` is not installed yet on Ubuntu WSL2:

```bash
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash
helm version --short
```

---

## 2. Custom Chart Structure (`mysql-lab`)

Keep the chart minimal for a database `StatefulSet` (`mariadb:11.4`) wired to a microservice in `lab-local-dev`, without unused `helm create` scaffolding (`serviceaccount.yaml`, `hpa.yaml`, `ingress.yaml`, `httproute.yaml`, `deployment.yaml`, default `service.yaml`, or `tests/`):

```text
<chart-dir>/
├── Chart.yaml
├── values.yaml
└── templates/
    ├── NOTES.txt
    ├── secret.yaml
    ├── service.yaml
    └── statefulset.yaml
```

### `Chart.yaml`

```yaml
apiVersion: v2
name: mysql-lab
description: Lightweight MariaDB StatefulSet chart for local microservice lab
type: application
version: 0.1.0
appVersion: "11.4"
```

### `values.yaml`

```yaml
image:
  repository: mariadb
  tag: "11.4"
  pullPolicy: IfNotPresent

service:
  name: mysql
  port: 3306

auth:
  database: service_db
  username: svc_user
  rootPassword: "change-me-root"
  password: "change-me-svc"

persistence:
  enabled: true
  size: 1Gi
  storageClassName: ""

resources:
  requests:
    cpu: 100m
    memory: 256Mi
  limits:
    cpu: 500m
    memory: 512Mi
```

### `templates/secret.yaml`

```yaml
apiVersion: v1
kind: Secret
metadata:
  name: {{ .Release.Name }}-db-secret
  namespace: {{ .Release.Namespace }}
type: Opaque
stringData:
  MARIADB_ROOT_PASSWORD: {{ .Values.auth.rootPassword | quote }}
  MARIADB_DATABASE: {{ .Values.auth.database | quote }}
  MARIADB_USER: {{ .Values.auth.username | quote }}
  MARIADB_PASSWORD: {{ .Values.auth.password | quote }}
```

### `templates/service.yaml`

```yaml
apiVersion: v1
kind: Service
metadata:
  name: {{ .Values.service.name }}
  namespace: {{ .Release.Namespace }}
spec:
  clusterIP: None
  ports:
    - name: mysql
      port: {{ .Values.service.port }}
      targetPort: mysql
  selector:
    app: {{ .Release.Name }}
```

### `templates/statefulset.yaml`

```yaml
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: {{ .Release.Name }}
  namespace: {{ .Release.Namespace }}
spec:
  serviceName: {{ .Values.service.name }}
  replicas: 1
  selector:
    matchLabels:
      app: {{ .Release.Name }}
  template:
    metadata:
      labels:
        app: {{ .Release.Name }}
    spec:
      containers:
        - name: mariadb
          image: "{{ .Values.image.repository }}:{{ .Values.image.tag }}"
          imagePullPolicy: {{ .Values.image.pullPolicy }}
          ports:
            - name: mysql
              containerPort: {{ .Values.service.port }}
          envFrom:
            - secretRef:
                name: {{ .Release.Name }}-db-secret
          resources:
            {{- toYaml .Values.resources | nindent 12 }}
          volumeMounts:
            - name: data
              mountPath: /var/lib/mysql
  {{- if .Values.persistence.enabled }}
  volumeClaimTemplates:
    - metadata:
        name: data
      spec:
        accessModes: ["ReadWriteOnce"]
        {{- if .Values.persistence.storageClassName }}
        storageClassName: {{ .Values.persistence.storageClassName }}
        {{- end }}
        resources:
          requests:
            storage: {{ .Values.persistence.size }}
  {{- end }}
```

### `templates/NOTES.txt`

```gotemplate
MariaDB release "{{ .Release.Name }}" deployed in namespace "{{ .Release.Namespace }}".

Service endpoint (from Pods in {{ .Release.Namespace }}):
  Host: {{ .Values.service.name }}.{{ .Release.Namespace }}.svc.cluster.local
  Port: {{ .Values.service.port }}
  Database: {{ .Values.auth.database }}
```

---

## 3. Lint, Install & Database Verification

```bash
export KUBECONFIG="$HOME/minikube/config"
cd <chart-dir>

# Lint and dry-run render
helm lint .
helm template mysql . -n lab-local-dev >/dev/null

# Install release (optionally overriding passwords from WSL2 env vars)
helm upgrade --install mysql . \
  -n lab-local-dev \
  -f values.yaml \
  --set auth.rootPassword="${MYSQL_ROOT_PW:-change-me-root}" \
  --set auth.password="${MYSQL_SVC_PW:-change-me-svc}" \
  --wait --timeout 5m

# Check resources
kubectl -n lab-local-dev get sts,pods,pvc,svc
helm list -n lab-local-dev

# Create test table and seed a row
kubectl -n lab-local-dev exec -it mysql-0 -- \
  mariadb -u svc_user -p"${MYSQL_SVC_PW:-change-me-svc}" -D service_db \
  -e "CREATE TABLE IF NOT EXISTS svc_ping (
        id INT PRIMARY KEY,
        service_name VARCHAR(64) NOT NULL,
        status VARCHAR(32) NOT NULL,
        created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
      );
      REPLACE INTO svc_ping (id, service_name, status)
      VALUES (1, 'spring-boot-lab', 'ready');
      SELECT * FROM svc_ping;"
```


