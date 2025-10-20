# OpenTelemetry LGTM Stack Helm Chart

This Helm chart deploys a complete observability stack combining:
- **LGTM Stack** (Loki, Grafana, Tempo, Mimir) for log aggregation, metrics storage, distributed tracing, and visualization
- **OpenTelemetry Gateway** for receiving and routing telemetry data to the LGTM stack

> **📖 Note**: For detailed architecture including the role of Prometheus CRDs vs Mimir, see [ARCHITECTURE.md](ARCHITECTURE.md)

## Architecture

```
┌─────────────────┐
│  Applications   │
│  (with OTEL)    │
└────────┬────────┘
         │ OTLP
         ▼
┌─────────────────┐
│  OTEL Daemon    │  (DaemonSet - runs on each node)
│   Collectors    │
└────────┬────────┘
         │ OTLP
         ▼
┌─────────────────┐
│  OTEL Gateway   │  (Deployment - centralized gateway)
│   Collectors    │
└────┬───┬───┬────┘
     │   │   │
     │   │   └────────────┐
     │   │                │
     ▼   ▼                ▼
  ┌──────┐  ┌─────┐  ┌───────┐
  │ Loki │  │Mimir│  │ Tempo │
  │(Logs)│  │(Metrics)│(Traces)│
  └──────┘  └─────┘  └───────┘
     │         │         │
     └─────────┼─────────┘
               ▼
          ┌─────────┐
          │ Grafana │
          └─────────┘
```

> **⚠️ Important**: This chart uses **Mimir** (not Prometheus) as the metrics backend for better scalability and long-term storage. Prometheus CRDs are installed only for configuration purposes.

## Components

### LGTM Stack
- **Grafana**: Visualization and dashboards
- **Loki**: Log aggregation system
- **Tempo**: Distributed tracing backend
- **Mimir**: Long-term Prometheus-compatible metrics storage (replaces Prometheus)

### OpenTelemetry Components
- **Gateway Collector**: Receives OTLP data from agents and forwards to LGTM stack
  - Receives: OTLP/gRPC (4317), OTLP/HTTP (4318)
  - Exports: Logs to Loki, Metrics to Mimir, Traces to Tempo
- **Daemon Collector**: Runs on each node for local collection (optional)
  - Collects host metrics, kubelet metrics, logs
  - Forwards to gateway

## Prerequisites

- Kubernetes 1.24+
- Helm 3.8+
- **cert-manager** (required for OpenTelemetry Operator webhooks)
- Sufficient resources for LGTM stack (recommended: 3+ nodes with 4GB+ RAM each)

## Installation

### 1. Install cert-manager (if not already installed)

The OpenTelemetry Operator requires cert-manager for webhook certificates:

```bash
# Quick install using our Makefile
make install-cert-manager

# Or manually
helm repo add jetstack https://charts.jetstack.io
helm repo update
helm install cert-manager jetstack/cert-manager \
  --namespace cert-manager \
  --create-namespace \
  --version v1.14.5 \
  --set installCRDs=true
```

### 2. Add Helm Repositories

```bash
helm repo add grafana https://grafana.github.io/helm-charts
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm repo update
```

### 3. Install the Chart

```bash
# Using Makefile (recommended - includes cert-manager check)
make install

# Install with minimal resources (for testing)
make install-minimal

# Or manually with Helm
helm install otel-lgtm . -n observability --create-namespace

# Install with custom values
helm install otel-lgtm . -n observability --create-namespace -f custom-values.yaml
```

### 4. Verify Installation

```bash
# Check all pods are running
kubectl get pods -n observability

# Check services
kubectl get svc -n observability
```

## Configuration

### Key Configuration Options

#### Enable/Disable Components

```yaml
lgtm:
  enabled: true  # Enable LGTM stack

otel:
  enabled: true  # Enable OpenTelemetry components
```

#### LGTM Stack Configuration

```yaml
lgtm-distributed:
  grafana:
    enabled: true
  loki:
    enabled: true
  mimir:
    enabled: true
  tempo:
    enabled: true
```

#### OpenTelemetry Gateway Configuration

```yaml
opentelemetry-kube-stack:
  collectors:
    gateway:
      enabled: true
      replicas: 2  # Scale based on load
      resources:
        requests:
          cpu: 200m
          memory: 512Mi
        limits:
          cpu: 500m
          memory: 1Gi
```

#### Gateway Exposure Options

Expose the central OTLP gateway using a `LoadBalancer`, `Ingress`, or Gateway API routes without having to fork the chart.

```yaml
opentelemetry-kube-stack:
  gatewayExposure:
    service:
      enabled: true
      type: LoadBalancer
      annotations:
        service.beta.kubernetes.io/aws-load-balancer-scheme: internet-facing
      loadBalancerSourceRanges:
        - 10.0.0.0/8

    ingress:
      enabled: true
      className: nginx
      hosts:
        - host: otlp.example.com
          paths:
            - path: /otlp
              pathType: Prefix
              port: 4318
      tls:
        - secretName: otlp-gateway-cert
          hosts:
            - otlp.example.com

    gatewayAPI:
      enabled: true
      parentRefs:
        - name: workload-gateway
          namespace: gateway-system
      grpc:
        enabled: true
      http:
        enabled: true
```

> **Tips:**
> - Terminate TLS at the Ingress or Gateway API layer (or enable mTLS on the collectors) before exposing the OTLP ports to untrusted networks.
> - If your OpenTelemetry operator uses different pod labels, override `opentelemetry-kube-stack.gatewayExposure.service.selector` so the external Service targets the gateway pods correctly.

#### OpenTelemetry Daemon Configuration

```yaml
opentelemetry-kube-stack:
  collectors:
    daemon:
      enabled: true  # Set to false if you don't need node-level collection
      presets:
        logsCollection:
          enabled: true
        hostMetrics:
          enabled: true
        kubeletMetrics:
          enabled: true
```

## Usage

### Accessing Grafana

```bash
# Port forward to Grafana
kubectl port-forward -n observability svc/otel-lgtm-lgtm-distributed-grafana 3000:80

# Open browser at http://localhost:3000
# Default credentials: admin/admin
```

### Sending Data to OpenTelemetry Gateway

The gateway exposes two endpoints:

- **OTLP/gRPC**: `otel-lgtm-otel-gateway:4317`
- **OTLP/HTTP**: `otel-lgtm-otel-gateway:4318`

#### Example: Configure Application to Send to Gateway

```yaml
# Environment variables for OTLP exporters
OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-lgtm-otel-gateway:4318
OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf

# Or for gRPC
OTEL_EXPORTER_OTLP_ENDPOINT=otel-lgtm-otel-gateway:4317
OTEL_EXPORTER_OTLP_PROTOCOL=grpc
```

#### Example: Python Application with OpenTelemetry

```python
from opentelemetry import trace
from opentelemetry.exporter.otlp.proto.grpc.trace_exporter import OTLPSpanExporter
from opentelemetry.sdk.trace import TracerProvider
from opentelemetry.sdk.trace.export import BatchSpanProcessor

# Configure OTLP exporter
otlp_exporter = OTLPSpanExporter(
    endpoint="otel-lgtm-otel-gateway:4317",
    insecure=True
)

# Set up tracing
trace.set_tracer_provider(TracerProvider())
trace.get_tracer_provider().add_span_processor(
    BatchSpanProcessor(otlp_exporter)
)

tracer = trace.get_tracer(__name__)

# Use tracer in your application
with tracer.start_as_current_span("my-operation"):
    # Your code here
    pass
```

### Validate the Deployment

```bash
# Basic readiness checks
make test

# Fire a demo span through the gateway (uses otel-cli image)
make test-data
```

### Auto-Instrumentation (Optional)

To enable automatic instrumentation for your applications:

```yaml
opentelemetry-kube-stack:
  instrumentation:
    enabled: true
    exporter:
      endpoint: http://otel-lgtm-otel-daemon:4317
```

Then annotate your pods:

```yaml
apiVersion: v1
kind: Pod
metadata:
  annotations:
    instrumentation.opentelemetry.io/inject-java: "true"
    # or inject-python, inject-nodejs, inject-dotnet, inject-go
spec:
  containers:
  - name: myapp
    image: myapp:latest
```

## Monitoring

### View Logs in Grafana

1. Open Grafana
2. Go to Explore
3. Select "Loki" datasource
4. Query logs: `{namespace="default"}`

### View Metrics in Grafana

1. Open Grafana
2. Go to Explore
3. Select "Mimir" datasource
4. Query metrics: `up{}`

### View Traces in Grafana

1. Open Grafana
2. Go to Explore
3. Select "Tempo" datasource
4. Search traces by TraceID or use filters

## Troubleshooting

### Check Gateway Logs

```bash
kubectl logs -n observability -l app.kubernetes.io/component=opentelemetry-collector,collector=gateway
```

### Check Daemon Logs

```bash
kubectl logs -n observability -l app.kubernetes.io/component=opentelemetry-collector,collector=daemon
```

### Verify OTLP Endpoints

```bash
# Test OTLP HTTP endpoint
kubectl run -it --rm debug --image=curlimages/curl --restart=Never -- \
  curl -v http://otel-lgtm-otel-gateway:4318/v1/traces
```

### Common Issues

1. **Gateway not receiving data**: Check if the service name is correct in your application configuration
2. **High memory usage**: Adjust batch processor settings or increase memory limits
3. **Data not appearing in Grafana**: Check the exporters configuration and LGTM stack status

## Scaling

### Scale Gateway

```bash
kubectl scale deployment -n observability otel-lgtm-otel-gateway --replicas=3
```

Or update values:

```yaml
opentelemetry-kube-stack:
  collectors:
    gateway:
      replicas: 3
```

### Scale LGTM Components

Refer to individual component documentation:
- [Loki Scaling](https://grafana.com/docs/loki/latest/operations/scalability/)
- [Mimir Scaling](https://grafana.com/docs/mimir/latest/operators-guide/run-production-environment/scaling-out/)
- [Tempo Scaling](https://grafana.com/docs/tempo/latest/operations/scaling/)

## Uninstallation

```bash
helm uninstall otel-lgtm -n observability
```

## Advanced Configuration

### Custom Processors

Add custom processors to the gateway:

```yaml
opentelemetry-kube-stack:
  collectors:
    gateway:
      config:
        processors:
          # Add attributes to all telemetry
          resource:
            attributes:
              - key: environment
                value: production
                action: insert
        
        service:
          pipelines:
            traces:
              processors: [memory_limiter, resourcedetection, resource, batch]
```

### Configure Retention

```yaml
lgtm-distributed:
  loki:
    limits_config:
      retention_period: 744h  # 31 days
  
  mimir:
    limits:
      compactor_blocks_retention_period: 31d
  
  tempo:
    retention: 720h  # 30 days
```

## Support

For issues and questions:
- OpenTelemetry: https://github.com/open-telemetry/opentelemetry-helm-charts/issues
- LGTM Stack: https://github.com/grafana/helm-charts/issues

## Documentation

- **[QUICKSTART.md](QUICKSTART.md)** - Quick start guide for first-time users
- **[ARCHITECTURE.md](ARCHITECTURE.md)** - Detailed architecture and data flow diagrams
- **[TELEMETRY-COLLECTION.md](TELEMETRY-COLLECTION.md)** - Why OpenTelemetry vs Grafana Agent
- **[STRUCTURE.md](STRUCTURE.md)** - Chart structure and organization
- **[VALIDATION.md](VALIDATION.md)** - How to validate your installation
- **[TROUBLESHOOTING.md](TROUBLESHOOTING.md)** - Common issues and solutions
- **[CHANGELOG.md](CHANGELOG.md)** - Version history and changes
- **[examples/](examples/)** - Example configurations (minimal, production, custom)

## License

This chart is provided as-is under the Apache 2.0 license.
