#!/usr/bin/env bash
set -euo pipefail
for file in scripts/*.sh; do bash -n "$file"; done
helm lint . --strict
for values in values.yaml values-dev.yaml examples/*.yaml; do
  echo "Rendering $values"
  manifest=$(helm template demo . -n telemetry --kube-version 1.32.0 -f "$values")
  if grep -Eiq 'minio|pgsty/|kind: OpenTelemetryCollector|kind: CustomResourceDefinition|hostPort:|type: NodePort|image: .*kafka' <<<"$manifest"; then
    echo "Unexpected dependency or exposed port in $values" >&2
    exit 1
  fi
  grep -q 'demo-mimir-gateway/otlp' <<<"$manifest"
  grep -q 'demo-loki:3100/otlp' <<<"$manifest"
  grep -q 'demo-tempo:4317' <<<"$manifest"
  case "$values" in
    examples/production-values.yaml)
      grep -q 'name: mimir-s3' <<<"$manifest"
      if grep -q 'lgtm-store\|seaweedfs' <<<"$manifest"; then exit 1; fi ;;
    examples/custom-exporters-values.yaml) grep -q 'traces.example.com' <<<"$manifest" ;;
    *) grep -q 'name: lgtm-store-all-in-one' <<<"$manifest" ;;
  esac
done
for override in seaweedfs.enabled=false lgtm.enabled=true; do
  if helm template demo . --set "$override" >/dev/null 2>&1; then
    echo "Expected an error for $override" >&2
    exit 1
  fi
done
