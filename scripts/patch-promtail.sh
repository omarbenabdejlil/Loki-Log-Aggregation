#!/bin/bash
# patch-promtail.sh — Patch Promtail config directly via Kubernetes secret
# No helm upgrade needed
# Usage: ./scripts/patch-promtail.sh

set -e

echo "==> Patching Promtail secret with updated config..."

NEW_CONFIG=$(cat "$(dirname "$0")/../promtail-config.yaml" | base64 -w 0)

kubectl patch secret -n logging loki-stack-promtail \
  --type='json' \
  -p="[{\"op\": \"replace\", \"path\": \"/data/promtail.yaml\", \"value\": \"${NEW_CONFIG}\"}]"

echo "==> Restarting Promtail DaemonSet..."
kubectl rollout restart daemonset/loki-stack-promtail -n logging

echo "==> Waiting for rollout..."
kubectl rollout status daemonset/loki-stack-promtail -n logging --timeout=60s

echo "==> Verifying config..."
kubectl exec -n logging daemonset/loki-stack-promtail -- cat /etc/promtail/promtail.yaml

echo ""
echo "==> Done! Check logs:"
echo "    kubectl logs -n logging daemonset/loki-stack-promtail --tail=20"
