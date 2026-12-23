#!/usr/bin/env bash
# Run against a full installation. The API server proxies requests inside the cluster.
set -euo pipefail
ns=${1:-observability}
release=${2:-otel-lgtm}
base="/api/v1/namespaces/$ns/services/http"
service() {
  local name=$1
  if [[ "$release" == *"$name"* ]]; then echo "$release"; else echo "$release-$name"; fi
}
proxy() { echo "$base:$(service "$1"):$2/proxy"; }
mimir="$base:$(service mimir)-gateway:80/proxy/prometheus/api/v1"
loki=$(proxy loki 3100)
tempo=$(proxy tempo 3200)

kubectl -n "$ns" rollout status deployment,statefulset,daemonset \
  -l "app.kubernetes.io/instance=$release" --timeout=10m
kubectl get --raw "$(proxy grafana 80)/api/health" | jq -e '.database == "ok"'
kubectl get --raw "$loki/ready"
kubectl get --raw "$tempo/ready"

# Use a unique marker so data from previous runs cannot satisfy the test.
now=$(date +%s)
id=$(printf '%032x' "$now$RANDOM")
log=$(mktemp)
kubectl -n "$ns" port-forward --address 127.0.0.1 "svc/$(service collector)" :4318 >"$log" 2>&1 &
pid=$!
cleanup() {
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  rm -f "$log"
}
trap cleanup EXIT
for i in {1..30}; do
  port=$(sed -nE 's/^Forwarding from 127.0.0.1:([0-9]+) .*/\1/p' "$log")
  [[ -n "$port" ]] && break
  sleep 1
done
if [[ -z "$port" ]]; then cat "$log" >&2; exit 1; fi

post() {
  curl -fsS --max-time 10 -H 'Content-Type: application/json' --data-binary @- "http://127.0.0.1:$port/v1/$1" |
    jq -e '(.partialSuccess.rejectedLogRecords // .partialSuccess.rejectedSpans // 0 | tonumber) == 0' >/dev/null
}
resource='{"attributes":[{"key":"service.name","value":{"stringValue":"stack-smoke"}}]}'
post logs <<JSON
{"resourceLogs":[{"resource":$resource,"scopeLogs":[{"logRecords":[
  {"timeUnixNano":"${now}000000000","body":{"stringValue":"$id"}}
]}]}]}
JSON
post traces <<JSON
{"resourceSpans":[{"resource":$resource,"scopeSpans":[{"spans":[
  {"traceId":"$id","spanId":"1234567890abcdef","name":"smoke","kind":1,
   "startTimeUnixNano":"${now}000000000","endTimeUnixNano":"${now}010000000"}
]}]}]}
JSON
echo

logs=$(jq -rn --arg q "{service_name=\"stack-smoke\"} |= \"$id\"" '$q|@uri')
metrics=$(jq -rn --arg q 'count(container_cpu_time{k8s_pod_name!="",k8s_container_name!=""})' '$q|@uri')
for attempt in {1..30}; do
  if series=$(kubectl get --raw "$mimir/query?query=$metrics" |
       jq -er '(.data.result[0].value[1] // "0") | tonumber | select(. > 1)') &&
     kubectl get --raw "$loki/loki/api/v1/query_range?query=$logs" |
       jq -e '.data.result | length > 0' >/dev/null &&
     kubectl get --raw "$tempo/api/traces/$id" | jq -e '.. | objects | select(.name == "smoke")' >/dev/null; then
    echo "Verified container metrics, log and trace ($id)."
    echo "Mimir returned $series container CPU series."
    if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
      printf 'marker=%s\nseries=%s\n' "$id" "$series" >> "$GITHUB_OUTPUT"
    fi
    exit 0
  fi
  echo "Waiting for telemetry ($attempt/30)"
  sleep 5
done
echo "Telemetry did not arrive in all three backends." >&2
exit 1
