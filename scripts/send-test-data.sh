#!/usr/bin/env bash
set -euo pipefail
# Use make otlp or supply a collector URL in OTEL_ENDPOINT.
endpoint=${OTEL_ENDPOINT:-http://127.0.0.1:4318}
trace=$(openssl rand -hex 16)
span=$(openssl rand -hex 8)
now=$(date +%s)
curl -fsS --max-time 10 -H 'Content-Type: application/json' --data-binary @- "${endpoint%/}/v1/traces" <<JSON
{"resourceSpans":[{"resource":{"attributes":[{"key":"service.name","value":{"stringValue":"helm-test-service"}}]},
"scopeSpans":[{"spans":[{"traceId":"$trace","spanId":"$span","name":"helm-smoke-test","kind":1,
"startTimeUnixNano":"${now}000000000","endTimeUnixNano":"${now}010000000"}]}]}]}
JSON
printf '\nLook up trace %s in Tempo.\n' "$trace"
