#!/bin/bash

# Test script to send OTLP metrics to the collector from outside the cluster
# Requires: curl

set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -f "$tmp/test-metrics.json" "$tmp/response.txt"; rmdir "$tmp"' EXIT

ENDPOINT="${OTEL_ENDPOINT:-http://localhost:4318}"
TIMESTAMP=$(date +%s)000000000

echo "Sending test metrics to OTLP endpoint: $ENDPOINT"
echo "Timestamp: $TIMESTAMP"

# Create OTLP/HTTP JSON payload with metrics
cat > "$tmp/test-metrics.json" <<EOF
{
  "resourceMetrics": [
    {
      "resource": {
        "attributes": [
          {
            "key": "service.name",
            "value": {
              "stringValue": "external-test-service"
            }
          },
          {
            "key": "service.version",
            "value": {
              "stringValue": "1.0.0"
            }
          },
          {
            "key": "deployment.environment",
            "value": {
              "stringValue": "test"
            }
          }
        ]
      },
      "scopeMetrics": [
        {
          "scope": {
            "name": "test-metrics",
            "version": "1.0"
          },
          "metrics": [
            {
              "name": "test.counter",
              "description": "A test counter metric",
              "unit": "1",
              "sum": {
                "dataPoints": [
                  {
                    "asInt": "42",
                    "startTimeUnixNano": "$TIMESTAMP",
                    "timeUnixNano": "$TIMESTAMP",
                    "attributes": [
                      {
                        "key": "test.label",
                        "value": {
                          "stringValue": "external"
                        }
                      }
                    ]
                  }
                ],
                "aggregationTemporality": 2,
                "isMonotonic": true
              }
            },
            {
              "name": "test.gauge",
              "description": "A test gauge metric",
              "unit": "1",
              "gauge": {
                "dataPoints": [
                  {
                    "asDouble": 98.6,
                    "timeUnixNano": "$TIMESTAMP",
                    "attributes": [
                      {
                        "key": "test.type",
                        "value": {
                          "stringValue": "gauge"
                        }
                      }
                    ]
                  }
                ]
              }
            }
          ]
        }
      ]
    }
  ]
}
EOF

echo ""
echo "Payload:"
cat "$tmp/test-metrics.json" | jq '.' 2>/dev/null || cat "$tmp/test-metrics.json"
echo ""

# Send metrics via OTLP/HTTP
echo "Sending metrics..."
HTTP_CODE=$(curl -s -o "$tmp/response.txt" -w "%{http_code}" -X POST "$ENDPOINT/v1/metrics" \
  -H "Content-Type: application/json" \
  -d @"$tmp/test-metrics.json")

BODY=$(cat "$tmp/response.txt")

echo ""
if [ "$HTTP_CODE" = "200" ] || [ "$HTTP_CODE" = "202" ]; then
  echo "SUCCESS! Metrics sent successfully (HTTP $HTTP_CODE)"
  echo "Response: $BODY"
else
  echo "FAILED! HTTP Status: $HTTP_CODE"
  echo "Response: $BODY"
  exit 1
fi

echo ""
echo "Metrics sent! You can now check Grafana for the metrics:"
echo "  - Metric names: test.counter, test.gauge"
echo "  - Service name: external-test-service"
echo ""
echo "To query in Grafana:"
echo "  1. Go to Explore"
echo "  2. Select 'Mimir' datasource"
echo "  3. Query: test_counter or test_gauge"
echo ""
