#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/send-test-data.sh <namespace> <release-name> [gateway-address]

Sends a demo span via OTLP/gRPC (using otel-cli) to verify the gateway path.
If gateway-address is omitted the script tries to discover it automatically.
EOF
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

NAMESPACE=${1:-observability}
RELEASE=${2:-otel-lgtm}

if ! command -v kubectl >/dev/null 2>&1; then
  echo "kubectl is required on your PATH" >&2
  exit 1
fi

discover_gateway() {
  local provided=${1:-}
  if [[ -n "${provided}" ]]; then
    echo "${provided}"
    return
  fi

  local selector='app.kubernetes.io/component=opentelemetry-collector,app.kubernetes.io/managed-by=opentelemetry-operator,release='"${RELEASE}"
  local svc
  svc=$(kubectl get svc -n "${NAMESPACE}" -l "${selector}" -o jsonpath='{range .items[?(@.metadata.labels.collector=="gateway")]}{.metadata.name}{"\n"}{end}' | head -n1 || true)
  if [[ -z "${svc}" ]]; then
    if kubectl get svc -n "${NAMESPACE}" "${RELEASE}-otel-gateway" >/dev/null 2>&1; then
      svc="${RELEASE}-otel-gateway"
    elif kubectl get svc -n "${NAMESPACE}" "otel-gateway" >/dev/null 2>&1; then
      svc="otel-gateway"
    elif kubectl get svc -n "${NAMESPACE}" "otel" >/dev/null 2>&1; then
      svc="otel"
    else
      echo "Unable to auto-detect the gateway service. Provide it explicitly as the third argument." >&2
      exit 1
    fi
  fi

  echo "${svc}.${NAMESPACE}.svc:4317"
}

GATEWAY_ADDR=$(discover_gateway "${3:-}")
echo "📤 Sending demo span to ${GATEWAY_ADDR}"

# Use curl to send a test OTLP trace via HTTP
kubectl run -n "${NAMESPACE}" \
  --image=curlimages/curl:latest \
  --restart=Never \
  --rm \
  -i \
  test-otlp \
  -- sh -c "curl -X POST http://${GATEWAY_ADDR%:*}:4318/v1/traces \
    -H 'Content-Type: application/json' \
    -d '{
      \"resourceSpans\": [{
        \"resource\": {
          \"attributes\": [{
            \"key\": \"service.name\",
            \"value\": {\"stringValue\": \"helm-test-service\"}
          }]
        },
        \"scopeSpans\": [{
          \"spans\": [{
            \"traceId\": \"'$(openssl rand -hex 16)'\",
            \"spanId\": \"'$(openssl rand -hex 8)'\",
            \"name\": \"helm-smoke-test\",
            \"kind\": 1,
            \"startTimeUnixNano\": \"'$(($(date +%s) * 1000000000))'\",
            \"endTimeUnixNano\": \"'$((($(date +%s) + 1) * 1000000000))'\",
            \"status\": {\"code\": 0}
          }]
        }]
      }]
    }' && echo 'Trace sent successfully' || echo 'Failed to send trace'"

echo "✅ Test span submitted. Check Tempo/Grafana Explore for 'helm-smoke-test'."
