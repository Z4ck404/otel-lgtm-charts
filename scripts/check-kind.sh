#!/usr/bin/env bash
set -euo pipefail

# The operator creates the collector asynchronously after Helm returns.
kubectl -n observability wait --for=create daemonset/otel-collector --timeout=5m
kubectl -n observability rollout status deployment,statefulset,daemonset --timeout=10m

# Exercise the Services through the API server without exposing host ports.
for endpoint in grafana:80/api/health loki-query-frontend:3100/ready mimir-query-frontend:8080/ready tempo-query-frontend:3200/ready; do
  echo "Checking $endpoint"
  kubectl get --raw "/api/v1/namespaces/observability/services/http:otel-lgtm-${endpoint%%/*}/proxy/${endpoint#*/}"
  echo
done

# Allow time for the kubelet receiver to publish the first batch through OTel.
query='count(container_cpu_time{k8s_pod_name!="",k8s_container_name!=""})'
encoded=$(jq -rn --arg query "$query" '$query | @uri')
api=/api/v1/namespaces/observability/services/http:otel-lgtm-mimir-nginx:80/proxy/prometheus/api/v1
for attempt in {1..18}; do
  if kubectl get --raw "$api/query?query=$encoded" |
      jq -e '.status == "success" and ((.data.result[0].value[1] // "0") | tonumber) > 1' >/dev/null; then
    echo "Mimir returned metrics from multiple containers."
    exit 0
  fi
  echo "Waiting for container metrics ($attempt/18)"
  sleep 5
done
echo "No distinct container series found in Mimir" >&2
exit 1
