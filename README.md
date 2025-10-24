# OTEL-LGTM Stack

A Helm chart deploying the complete LGTM observability stack (Loki, Grafana, Tempo, Mimir) with OpenTelemetry collectors for unified telemetry ingestion. A production ready version of [docker-otel-lgtm](https://github.com/grafana/docker-otel-lgtm) 


## Architecture

```
Applications (OTLP) → OTEL Gateway → LGTM Stack
                                    ├─> Loki (logs)
                                    ├─> Mimir (metrics)
                                    └─> Tempo (traces)
                                            ↓
                                        Grafana
```

**Components:**
- **Loki**: Log aggregation
- **Grafana**: Visualization and dashboards
- **Tempo**: Distributed tracing
- **Mimir**: Prometheus-compatible metrics storage
- **OTEL Gateway**: OTLP receiver (gRPC :4317, HTTP :4318)

## Prerequisites

- Kubernetes 1.24+
- Helm 3.8+
- cert-manager (for OpenTelemetry Operator webhooks)

## Quick Start

```bash
# 1. Install cert-manager
make install-cert-manager

# 2. Install the stack
make install

# 3. Access Grafana
make grafana
# Open http://localhost:3000 (admin/admin)
```

## Installation

### Manual Installation

```bash
# Install cert-manager
make install-cert-manager

# Update dependencies
make deps

# Install with default values
make install

# Or install with minimal resources
make install-minimal
```

### Helm Direct

```bash
helm repo add grafana https://grafana.github.io/helm-charts
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm repo update

helm install otel-lgtm . -n observability --create-namespace
```

## Configuration

### Basic Configuration

```yaml
# Enable/disable components
lgtm:
  enabled: true
otel:
  enabled: true

# Scale gateway
opentelemetry-kube-stack:
  collectors:
    gateway:
      replicas: 2
      resources:
        requests:
          cpu: 200m
          memory: 512Mi
```

### Gateway Endpoints

Send telemetry to:
- **gRPC**: `otel-gateway:4317`
- **HTTP**: `otel-gateway:4318`

Example environment variables:
```bash
OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-gateway:4318
```

### Examples

See `examples/` directory:
- `minimal-values.yaml` - Minimal resources
- `production-values.yaml` - Production config
- `custom-exporters-values.yaml` - Custom exporters

## Usage

### Access Grafana

```bash
make grafana
# Open http://localhost:3000 (admin/admin)
```

### Check Status

```bash
make status
```

### View Logs

```bash
kubectl logs -n observability -l app.kubernetes.io/component=opentelemetry-collector
```

## Common Tasks

### Upgrade

```bash
make upgrade
```

### Uninstall

```bash
# Remove stack only
make uninstall

# Remove everything including cert-manager
make uninstall-all
```

### Scale Gateway

```bash
kubectl scale deployment -n observability otel-gateway --replicas=3
```

## Makefile Targets

```bash
make help                   # Show all targets
make deps                   # Update dependencies
make install-cert-manager   # Install cert-manager
make install                # Install the chart
make install-minimal        # Install with minimal resources
make upgrade                # Upgrade the chart
make uninstall              # Uninstall the chart
make uninstall-all          # Uninstall everything
make status                 # Show deployment status
make grafana                # Port forward to Grafana
make lint                   # Lint the chart
make template               # Generate manifests
make package                # Package the chart
make clean                  # Clean generated files
```

## License

Apache 2.0
