#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: scripts/test-installation.sh <namespace> <release-name>

Runs a few lightweight checks to confirm that the OTEL-LGTM stack is healthy.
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

echo "🔍 Checking namespace '${NAMESPACE}' resources..."
kubectl get pods -n "${NAMESPACE}"

echo "⏳ Waiting for core components to report ready..."
kubectl wait --for=condition=ready pods -n "${NAMESPACE}" -l app.kubernetes.io/name=grafana --timeout=180s
kubectl wait --for=condition=ready pods -n "${NAMESPACE}" -l app.kubernetes.io/component=opentelemetry-collector --timeout=180s

echo "📡 Listing OTLP gateway service endpoints..."
kubectl get svc -n "${NAMESPACE}" -l app.kubernetes.io/component=opentelemetry-collector

echo "📝 OpenTelemetryCollector custom resources:"
kubectl get opentelemetrycollectors.opentelemetry.io -n "${NAMESPACE}" || true

echo "✅ ${RELEASE} appears to be running in namespace ${NAMESPACE}"
