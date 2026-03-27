#!/bin/bash
# verify.sh — Verify the full Loki stack is working
# Usage: ./scripts/verify.sh

set -e

echo "========================================"
echo "  Loki Stack — Verification"
echo "========================================"
echo ""

echo "==> Pods in namespace logging:"
kubectl get pods -n logging
echo ""

echo "==> Services in namespace logging:"
kubectl get svc -n logging
echo ""

echo "==> Promtail config:"
kubectl exec -n logging daemonset/loki-stack-promtail -- \
  cat /etc/promtail/promtail.yaml 2>/dev/null | grep -E "target_label|url|job_name"
echo ""

echo "==> Port-forwarding Loki on 3100..."
kubectl port-forward -n logging svc/loki-stack 3100:3100 &
PF_PID=$!
sleep 2

echo "==> Loki ready status:"
curl -s http://localhost:3100/ready
echo ""

echo "==> Available labels in Loki:"
curl -s http://localhost:3100/loki/api/v1/labels | jq '.data[]'
echo ""

echo "==> Namespaces being collected:"
curl -s "http://localhost:3100/loki/api/v1/label/namespace/values" | jq '.data[]'
echo ""

kill $PF_PID 2>/dev/null || true

echo "========================================"
echo "  All checks done!"
echo "  Open Grafana → Explore → Loki-Promtail"
echo "  Query: {namespace=~\".+\"}"
echo "========================================"
