#!/usr/bin/env bash

set -euo pipefail

DEFAULT_NAMESPACE="observability"
DEFAULT_RELEASE="otel-lgtm"
DEFAULT_SERVICE=""
DEFAULT_MESSAGE="Hello from the external OTLP log script"
DEFAULT_SEVERITY="INFO"
DEFAULT_SERVICE_ATTR="external-log-generator"
DEFAULT_ENV_ATTR="external"

print_usage() {
  cat <<'EOF'
Send a single OpenTelemetry log record to the OTLP HTTP endpoint exposed by the
OpenTelemetry collector (which forwards to Loki).

Usage:
  scripts/send-otlp-log.sh [options]

Options:
  -e, --endpoint <host:port>   Target OTLP HTTP endpoint (e.g. otel.example.com:4318).
                               If omitted, the script attempts to discover the endpoint
                               via kubectl by inspecting the collector service.
  -n, --namespace <name>       Namespace where the chart is installed (default: observability).
  -r, --release <name>         Helm release name (default: otel-lgtm).
  -s, --service <name>         Collector service name (default: <release>-collector).
      --service-name <value>   Resource attribute service.name (default: external-log-generator).
      --environment <value>    Resource attribute deployment.environment (default: external).
  -m, --message <text>         Log body to send (default: "Hello from the external OTLP log script").
  -S, --severity <LEVEL>       Severity text (default: INFO).
  -h, --help                   Show this help and exit.

Examples:
  # Send a log to a public LoadBalancer address
  scripts/send-otlp-log.sh --endpoint logs.example.com:4318 --message "deployed version 1.2.3"

  # Auto-discover the NodePort/LoadBalancer endpoint from the cluster
  scripts/send-otlp-log.sh --namespace observability --release otel-lgtm

Notes:
  * The script requires curl and python3.
  * To discover the endpoint automatically you must have kubectl configured and
    able to reach the target cluster.
EOF
}

abort() {
  echo "Error: $*" >&2
    exit 1
}

require_binary() {
  local bin=$1
  command -v "$bin" >/dev/null 2>&1 || abort "'$bin' is required but was not found in PATH"
}

ENDPOINT=""
NAMESPACE="$DEFAULT_NAMESPACE"
RELEASE="$DEFAULT_RELEASE"
SERVICE_NAME="$DEFAULT_SERVICE"
MESSAGE="$DEFAULT_MESSAGE"
SEVERITY="$DEFAULT_SEVERITY"
SERVICE_ATTR="$DEFAULT_SERVICE_ATTR"
ENV_ATTR="$DEFAULT_ENV_ATTR"

while [[ $# -gt 0 ]]; do
  case "$1" in
    -e|--endpoint)
      ENDPOINT="$2"
      shift 2
      ;;
    -n|--namespace)
      NAMESPACE="$2"
      shift 2
      ;;
    -r|--release)
      RELEASE="$2"
      shift 2
      ;;
    -s|--service)
      SERVICE_NAME="$2"
      shift 2
      ;;
    --service-name)
      SERVICE_ATTR="$2"
      shift 2
      ;;
    --environment)
      ENV_ATTR="$2"
      shift 2
      ;;
    -m|--message)
      MESSAGE="$2"
      shift 2
      ;;
    -S|--severity)
      SEVERITY="$2"
      shift 2
      ;;
    -h|--help)
      print_usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      print_usage
      exit 1
      ;;
  esac
done

if [[ -z "$SERVICE_NAME" ]]; then
  SERVICE_NAME="$RELEASE"
  [[ "$RELEASE" == *collector* ]] || SERVICE_NAME="$RELEASE-collector"
fi

discover_endpoint() {
  if [[ -n "$ENDPOINT" ]]; then
    echo "$ENDPOINT"
    return 0;
  fi

  require_binary "kubectl"

  if ! kubectl get svc -n "$NAMESPACE" "$SERVICE_NAME" >/dev/null 2>&1; then
    abort "Service '$SERVICE_NAME' not found in namespace '$NAMESPACE'. Pass --service/--endpoint explicitly."
  fi

  # Try LoadBalancer IP/hostname first
  local host
  host=$(kubectl get svc -n "$NAMESPACE" "$SERVICE_NAME" -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
  if [[ -z "$host" ]]; then
    host=$(kubectl get svc -n "$NAMESPACE" "$SERVICE_NAME" -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
  fi

  local port node_port
  port=$(kubectl get svc -n "$NAMESPACE" "$SERVICE_NAME" -o jsonpath='{.spec.ports[?(@.name=="otlp-http")].port}')
  node_port=$(kubectl get svc -n "$NAMESPACE" "$SERVICE_NAME" -o jsonpath='{.spec.ports[?(@.name=="otlp-http")].nodePort}')

  if [[ -z "$host" ]]; then
    # No LB address; attempt to use node address + NodePort
    if [[ -z "$node_port" ]]; then
      abort "Could not determine an external address for $SERVICE_NAME. Please supply --endpoint manually."
    fi
    host=$(kubectl get nodes -o jsonpath='{range .items[0].status.addresses[?(@.type=="ExternalIP")]}{.address}{end}')
    if [[ -z "$host" ]]; then
      host=$(kubectl get nodes -o jsonpath='{range .items[0].status.addresses[?(@.type=="InternalIP")]}{.address}{end}')
    fi
    [[ -z "$host" ]] && abort "Unable to determine a node address for NodePort access; pass --endpoint manually."
    echo "${host}:${node_port}"
  else
    [[ -z "$port" ]] && port="4318"
    echo "${host}:${port}"
  fi
}

ENDPOINT="$(discover_endpoint)"

if [[ "$ENDPOINT" != http://* && "$ENDPOINT" != https://* ]]; then
  URL="http://${ENDPOINT}"
else
  URL="$ENDPOINT"
fi

require_binary "curl"
require_binary "python3"

export MESSAGE
export SEVERITY
export SERVICE_ATTR
export ENV_ATTR
export LOG_COMPONENT="otlp-collector-script"
export HOSTNAME_ATTR="$(hostname 2>/dev/null || echo "local-runner")"

PAYLOAD=$(python3 - <<'PY'
import json, os, time, uuid

message = os.environ.get("MESSAGE", "Hello from OTLP log script")
severity_text = os.environ.get("SEVERITY", "INFO")
severity_key = severity_text.upper()
severity_map = {
    "TRACE": 1, "TRACE2": 2, "TRACE3": 3, "TRACE4": 4,
    "DEBUG": 5, "DEBUG2": 6, "DEBUG3": 7, "DEBUG4": 8,
    "INFO": 9, "INFO2": 10, "INFO3": 11, "INFO4": 12,
    "WARN": 13, "WARN2": 14, "WARN3": 15, "WARN4": 16,
    "ERROR": 17, "ERROR2": 18, "ERROR3": 19, "ERROR4": 20,
    "FATAL": 21, "FATAL2": 22, "FATAL3": 23, "FATAL4": 24,
}
severity_number = severity_map.get(severity_key, 9)
service_name = os.environ.get("SERVICE_ATTR", "external-log-generator")
environment = os.environ.get("ENV_ATTR", "external")
component = os.environ.get("LOG_COMPONENT", "otlp-script")
host_attr = os.environ.get("HOSTNAME_ATTR", "unknown-host")

payload = {
    "resourceLogs": [
        {
            "resource": {
                "attributes": [
                    {"key": "service.name", "value": {"stringValue": service_name}},
                    {"key": "deployment.environment", "value": {"stringValue": environment}}
                ]
            },
            "scopeLogs": [
                {
                    "scope": {"name": "scripts.send_otlp_log"},
                    "logRecords": [
                        {
                            "timeUnixNano": int(time.time_ns()),
                            "observedTimeUnixNano": int(time.time_ns()),
                            "severityNumber": severity_number,
                            "severityText": severity_text,
                            "body": {"stringValue": message},
                            "attributes": [
                                {"key": "log.source", "value": {"stringValue": component}},
                                {"key": "host.name", "value": {"stringValue": host_attr}},
                                {"key": "sample.id", "value": {"stringValue": uuid.uuid4().hex}}
                            ]
                        }
                    ]
                }
            ]
        }
    ]
}

print(json.dumps(payload))
PY
)

echo "📤 Sending OTLP log to ${URL}/v1/logs"
curl --fail-with-body -sS \
  -H 'Content-Type: application/json' \
  -X POST \
  --data-binary "${PAYLOAD}" \
  "${URL%/}/v1/logs" && echo -e "\n✅ Log sent successfully."
