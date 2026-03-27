# Loki Stack — Kubernetes Log Collection
> Loki + Promtail + Grafana on Kubernetes (Docker Desktop compatible)
> ArgoCD ready — production patterns

---

## Architecture

```
All Pods (all namespaces)
        │
        │  /var/log/pods/*/*.log  (symlinks to /var/lib/docker/containers/)
        ▼
  ┌─────────────────┐
  │    Promtail     │  DaemonSet — 1 per node
  │  ns: logging    │  reads logs, enriches with k8s labels
  └────────┬────────┘
           │  HTTP push to /loki/api/v1/push
           ▼
  ┌─────────────────┐
  │      Loki       │  StatefulSet
  │  ns: logging    │  port 3100 — stores and indexes logs
  └────────┬────────┘
           │  LogQL queries
           ▼
  ┌─────────────────┐
  │    Grafana      │  Datasource: Loki-Promtail
  │ ns: observability│  Explore → all namespaces
  └─────────────────┘
```

---

## Project Structure

```
loki-stack-project/
├── README.md
├── values-loki.yaml                    Helm values (Loki + Promtail)
├── promtail-config.yaml                Promtail config for secret patching
├── grafana-datasources-configmap.yaml  Grafana datasources ConfigMap
├── argocd/
│   ├── app-loki.yaml                   ArgoCD Application for loki-stack
│   └── app-grafana-datasource.yaml     ArgoCD Application for grafana
└── scripts/
    ├── install.sh                      Full install script
    ├── patch-promtail.sh               Patch Promtail config directly
    ├── reset-positions.sh              Reset Promtail positions
    └── verify.sh                       Verify full stack
```

---

## Quick Start

### Prerequisites
- Kubernetes cluster (Docker Desktop, kind, minikube, or production)
- Helm 3 installed
- kubectl configured

### Step 1 — Add Helm repo

```bash
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update
```

### Step 2 — Create namespace

```bash
kubectl create namespace logging
```

### Step 3 — Install Loki + Promtail

```bash
helm install loki-stack grafana/loki-stack \
  --namespace logging \
  --values values-loki.yaml
```

### Step 4 — Verify pods

```bash
kubectl get pods -n logging
# Expected:
# loki-stack-0               1/1  Running
# loki-stack-promtail-xxxxx  1/1  Running
```

### Step 5 — Add Loki-Promtail datasource to Grafana

```bash
kubectl port-forward -n observability deployment/grafana 3000:3000 &

curl -X POST http://admin:admin@localhost:3000/api/datasources \
  -H "Content-Type: application/json" \
  -d '{
    "name": "Loki-Promtail",
    "type": "loki",
    "url": "http://loki-stack.logging.svc.cluster.local:3100",
    "access": "proxy",
    "isDefault": false
  }'
```

### Step 6 — Query logs in Grafana

Grafana → Explore → select **Loki-Promtail** datasource

```logql
# All logs from all namespaces
{namespace=~".+"}

# Specific namespace
{namespace="observability"}

# kube-system only
{namespace="kube-system"}

# Errors everywhere
{namespace=~".+"} |= "error"

# Specific container
{container="coredns"}

# Count errors by namespace (last 5 min)
sum by (namespace) (count_over_time({namespace=~".+"} |= "error" [5m]))
```

---

## Labels Available

| Label | Example | Description |
|---|---|---|
| `namespace` | `kube-system` | Kubernetes namespace |
| `pod` | `coredns-86989ff9cc-l9t9z` | Pod name |
| `container` | `coredns` | Container name |
| `app` | `grafana` | App label from pod |
| `node` | `docker-desktop` | Node name |
| `stream` | `stdout` | Log stream |

---

## ArgoCD GitOps

Push this project to Git and apply:

```bash
# Edit argocd/app-grafana-datasource.yaml first — set YOUR_GIT_REPO_URL
kubectl apply -f argocd/app-loki.yaml
kubectl apply -f argocd/app-grafana-datasource.yaml
```

---

## Scripts

```bash
chmod +x scripts/*.sh

# Full automated install
./scripts/install.sh

# Patch Promtail config without helm upgrade
./scripts/patch-promtail.sh

# Reset Promtail positions (fix stat failed errors)
./scripts/reset-positions.sh

# Verify full stack
./scripts/verify.sh
```

---

## Troubleshooting

### stat failed: no such file or directory in Promtail logs

Normal and cosmetic on Docker Desktop. Pods that restarted have old symlinks
(0.log, 1.log, 2.log, 3.log) pointing to deleted Docker containers. Only the
latest log file exists. Promtail collects active logs correctly.

To suppress: run ./scripts/reset-positions.sh

### Only 3 labels visible in Grafana (pod, service_name, stream)

Wrong datasource selected. Switch to Loki-Promtail in Grafana Explore.
The default Loki datasource is fed by OTel Gateway and has different labels.

### Grafana datasource ConfigMap not loaded

The grafana-datasources ConfigMap was not mounted. Fastest fix — add via API:

```bash
kubectl port-forward -n observability deployment/grafana 3000:3000 &
curl -X POST http://admin:admin@localhost:3000/api/datasources \
  -H "Content-Type: application/json" \
  -d '{"name":"Loki-Promtail","type":"loki","url":"http://loki-stack.logging.svc.cluster.local:3100","access":"proxy"}'
```

Or patch the Deployment to mount the ConfigMap:

```bash
kubectl patch deployment grafana -n observability --type=json -p='[
  {"op":"add","path":"/spec/template/spec/volumes/-","value":{"name":"datasources","configMap":{"name":"grafana-datasources"}}},
  {"op":"add","path":"/spec/template/spec/containers/0/volumeMounts/-","value":{"name":"datasources","mountPath":"/etc/grafana/provisioning/datasources"}}
]'
```

### Promtail config is in a Secret, not a ConfigMap

On loki-stack chart, Promtail config lives in a Secret. Patch it directly:

```bash
NEW_CONFIG=$(cat promtail-config.yaml | base64 -w 0)
kubectl patch secret -n logging loki-stack-promtail \
  --type='json' \
  -p="[{\"op\":\"replace\",\"path\":\"/data/promtail.yaml\",\"value\":\"${NEW_CONFIG}\"}]"
kubectl rollout restart daemonset/loki-stack-promtail -n logging
```

### Two Loki instances coexisting

- loki.observability → OTel Gateway (traces pipeline)
- loki-stack.logging → Promtail (pod logs from all namespaces)

Both are valid and intentional. Use Loki-Promtail datasource for pod logs.

---

## Key Lessons Learned

1. Promtail config is stored in a Secret on loki-stack chart, not a ConfigMap
2. Docker Desktop uses JSON log format — use docker pipeline stage not cri
3. stat failed errors are cosmetic — old symlinks from restarted pods
4. Two Loki instances can coexist — one for OTel, one for Promtail
5. Grafana datasource volume must be explicitly mounted in the Deployment
6. Fastest fix is adding the datasource via Grafana API directly

---

## References

- Loki Stack Helm Chart: https://github.com/grafana/helm-charts
- Promtail Configuration: https://grafana.com/docs/loki/latest/clients/promtail/configuration/
- LogQL Query Language: https://grafana.com/docs/loki/latest/query/
- ArgoCD Applications: https://argo-cd.readthedocs.io/en/stable/user-guide/application-specification/
