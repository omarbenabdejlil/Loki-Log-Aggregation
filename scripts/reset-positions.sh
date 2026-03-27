#!/bin/bash
# reset-positions.sh — Reset Promtail positions file
# Fixes: "stat failed" errors on old log symlinks
# Usage: ./scripts/reset-positions.sh

set -e

echo "==> Resetting Promtail positions..."
kubectl exec -n logging daemonset/loki-stack-promtail -- sh -c \
  "echo 'positions: {}' > /run/promtail/positions.yaml"

echo "==> Restarting Promtail..."
kubectl rollout restart daemonset/loki-stack-promtail -n logging
kubectl rollout status daemonset/loki-stack-promtail -n logging --timeout=60s

echo "==> Done! Checking logs..."
kubectl logs -n logging daemonset/loki-stack-promtail --tail=10
