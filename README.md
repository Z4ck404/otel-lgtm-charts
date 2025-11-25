# OTEL-LGTM Stack

A Helm chart deploying the complete LGTM observability stack (Loki, Grafana, Tempo, Mimir) with OpenTelemetry collectors for unified telemetry ingestion. A production ready version of [docker-otel-lgtm](https://github.com/grafana/docker-otel-lgtm).

📖 **Read the detailed guide**: [Deploying an OpenTelemetry-native LGTM Stack on Kubernetes](https://awsmorocco.com/deploying-an-opentelemetry-native-lgtm-stack-on-kubernetes-6ed210e88d14)

## Architecture

![LGTM Stack Architecture](docs/image.png)

The LGTM stack provides a complete observability solution with OpenTelemetry-native ingestion:

```
Applications (OTLP) → OTEL Gateway → LGTM Stack
                                    ├─> Loki (logs)
                                    ├─> Mimir (metrics)  
                                    └─> Tempo (traces)
                                            ↓
                                        Grafana
```

**Components:**
- **Loki**: Log aggregation with native OTLP support (v3.0+)
- **Grafana**: Visualization and dashboards
- **Tempo**: Distributed tracing with OTLP ingestion
- **Mimir**: Prometheus-compatible metrics storage with OTLP support
- **OTEL Collector**: OTLP receiver (gRPC :4317, HTTP :4318) and telemetry processing

**Key Features:**
- ✅ **Full OTLP Support**: Native ingestion for logs, metrics, and traces
- ✅ **External OTLP Ingestion**: Send telemetry from outside the cluster
- ✅ **In-cluster Collection**: Kubernetes logs, metrics, and traces
- ✅ **Production Ready**: Distributed components with persistence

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

Send telemetry to the OpenTelemetry collector:
- **gRPC**: `otel-collector:4317` 
- **HTTP**: `otel-collector:4318`

Example environment variables:
```bash
OTEL_EXPORTER_OTLP_ENDPOINT=http://otel-collector:4318
```

### External OTLP Ingestion

To send telemetry from outside the cluster:

```bash
# Port-forward the OTLP endpoint
kubectl port-forward -n observability svc/otel-collector 4318:4318

# Send logs via OTLP/HTTP
./scripts/send-otlp-log.sh --endpoint localhost:4318 --message "Hello from external app"
```

The stack supports all OTLP signals:
- **Logs**: Sent to Loki via OTLP (requires Loki 3.0+)
- **Metrics**: Sent to Mimir via OTLP  
- **Traces**: Sent to Tempo via OTLP

### Examples

See `examples/` directory:
- `minimal-values.yaml` - Minimal resources
- `production-values.yaml` - Production config
- `custom-exporters-values.yaml` - Custom exporters

### Test Scripts

The repository includes test scripts for external OTLP ingestion:
- `scripts/send-otlp-log.sh` - Send OTLP logs from external sources
- `scripts/test-external-metrics.sh` - Test external metrics ingestion
- `scripts/test-installation.sh` - Verify stack installation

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

## References

- 📖 [Deploying an OpenTelemetry-native LGTM Stack on Kubernetes](https://awsmorocco.com/deploying-an-opentelemetry-native-lgtm-stack-on-kubernetes-6ed210e88d14) - Detailed implementation guide
- 🐳 [docker-otel-lgtm](https://github.com/grafana/docker-otel-lgtm) - Docker Compose version
- 📊 [Grafana LGTM Stack](https://grafana.com/blog/2024/03/13/an-opentelemetry-backend-in-a-docker-image-introducing-grafana-alloy-otlp-and-the-grafana-lgtm-stack/) - Official announcement

## License

Apache 2.0
