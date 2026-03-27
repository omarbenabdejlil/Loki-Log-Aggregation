#!/bin/bash
# install.sh — Full Loki Stack installation
# Usage: ./scripts/install.sh

set -e

echo "==> Adding Grafana Helm repo..."
helm repo add grafana https://grafana.github.io/helm-charts
helm repo update

echo "==> Creating namespace: logging..."
kubectl create namespace logging --dry-run=client -o yaml | kubectl apply -f -

echo "==> Installing Loki Stack (Loki + Promtail)..."
helm install loki-stack grafana/loki-stack \
  --namespace logging \
  --values values-loki.yaml \
  --create-namespace

echo "==> Waiting for pods to be ready..."
kubectl rollout status statefulset/loki-stack -n logging --timeout=120s
kubectl rollout status daemonset/loki-stack-promtail -n logging --timeout=120s

echo "==> Adding Loki-Promtail datasource to Grafana..."
echo "    Port-forwarding Grafana on port 3000..."
kubectl port-forward -n observability deployment/grafana 3000:3000 &
PF_PID=$!
sleep 3

curl -s -X POST http://admin:admin@localhost:3000/api/datasources \
  -H "Content-Type: application/json" \
  -d '{
    "name": "Loki-Promtail",
    "type": "loki",
    "url": "http://loki-stack.logging.svc.cluster.local:3100",
    "access": "proxy",
    "isDefault": false
  }' | jq '.'

kill $PF_PID 2>/dev/null || true

echo ""
echo "==> Installation complete!"
echo ""
echo "    Verify pods:"
echo "    kubectl get pods -n logging"
echo ""
echo "    Check Loki labels:"
echo "    kubectl port-forward -n logging svc/loki-stack 3100:3100 &"
echo "    curl -s http://localhost:3100/loki/api/v1/labels | jq '.data[]'"
echo ""
echo "    Open Grafana → Explore → select Loki-Promtail datasource"
echo "    Query: {namespace=~\".+\"}"
