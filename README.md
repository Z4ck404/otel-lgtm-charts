# OTEL-LGTM Stack

A Helm chart deploying the complete LGTM observability stack (Loki, Grafana, Tempo, Mimir) with OpenTelemetry collectors for unified telemetry ingestion. A production ready version of [docker-otel-lgtm](https://github.com/grafana/docker-otel-lgtm).

📖 **Read the detailed guide**: [Deploying an OpenTelemetry-native LGTM Stack on Kubernetes](https://awsmorocco.com/deploying-an-opentelemetry-native-lgtm-stack-on-kubernetes-6ed210e88d14)

> [!WARNING]
> Two of the Grafana charts this stack depends on (`loki-distributed`, `tempo-distributed`) are **deprecated** in `grafana/helm-charts`. Grafana itself now comes from the maintained `grafana-community` chart repository. See [Upstream Chart Status](#upstream-chart-status) for details and maintained replacements.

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

- Kubernetes 1.25+ (required by the `grafana-community/grafana` chart)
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
# In another terminal, retrieve the password for admin at http://localhost:3000
kubectl -n observability get secret otel-lgtm-grafana -o jsonpath='{.data.admin-password}' | base64 -d && echo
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
helm repo add grafana-community https://grafana-community.github.io/helm-charts
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm repo update
helm dependency build --skip-refresh

helm install otel-lgtm . -n observability --create-namespace
```

## Configuration

### Storage and upgrades

The bundled Mimir and Tempo object stores use digest-pinned `pgsty/minio` and `pgsty/mc` community images because anonymous pulls of the original Quay images failed. Tempo no longer creates the optional MinIO console user. The chart still provisions the trace bucket. Before upgrading an existing deployment, back up your volumes and test against a copy. The kind workflow tests fresh installs only. To select your own images, set `image` and `mcImage` under both `mimir.minio` and `tempo.minio`.

### Integration test

On pull requests and pushes to main, GitHub Actions creates a single-node kind cluster, installs cert-manager and the locked stack, waits for all workloads including the OpenTelemetry collector, checks Grafana, Loki, Mimir and Tempo over HTTP, and queries Mimir for distinct container CPU series. Mimir now promotes Kubernetes namespace, pod, node, container and volume attributes to labels to prevent duplicate samples. This increases the number of stored series. To repeat the checks on an installed test release named `otel-lgtm` in `observability`, install `jq` and run `bash scripts/check-kind.sh` with that cluster selected.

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
# In another terminal, retrieve the password for admin at http://localhost:3000
kubectl -n observability get secret otel-lgtm-grafana -o jsonpath='{.data.admin-password}' | base64 -d && echo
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

## Upstream Chart Status

> Last verified on 2026-10-24 against the `grafana`, `grafana-community` and `open-telemetry` Helm repositories.

In late 2025, Grafana Labs moved the community-maintained charts out of [grafana/helm-charts](https://github.com/grafana/helm-charts) to [grafana-community/helm-charts](https://github.com/grafana-community/helm-charts) ([grafana/helm-charts#3955](https://github.com/grafana/helm-charts/issues/3955)). The charts left behind are flagged `deprecated: true` and receive no further updates. The versions locked by this chart still install, but they no longer get bug or security fixes.

| Component | Locked in `Chart.lock` (app version) | Upstream status | Maintained replacement (latest) |
|-----------|--------------------------------------|-----------------|---------------------------------|
| Grafana | `grafana-community/grafana` 15.5.3 (13.4.1) | **Maintained** in `grafana-community` (moved from the deprecated `grafana/grafana` chart; migrated December 23, 2026) | `grafana-community/grafana` 15.5.3 (13.4.1) |
| Loki | `grafana/loki-distributed` 0.80.5 (chart targets 2.9.13, image overridden to 3.0.0) | **Deprecated**: no longer receives updates or support | `grafana-community/loki` 19.2.0 (3.7.9) with `deploymentMode: Distributed`. The `grafana/loki` chart has been GEL-only since March 16, 2026 ([grafana/loki#20705](https://github.com/grafana/loki/issues/20705)) |
| Tempo | `grafana/tempo-distributed` 1.48.1 (2.8.2) | **Deprecated**: moved to `grafana-community`; updates are published there since January 30, 2026 | `grafana-community/tempo-distributed` 3.16.0 (3.1.1) |
| Mimir | `grafana/mimir-distributed` 5.8.0 (2.17.0) | Maintained by Grafana Labs (source in [grafana/mimir](https://github.com/grafana/mimir/tree/main/operations/helm/charts/mimir-distributed)) | `grafana/mimir-distributed` 6.2.1 (3.2.1) |
| OpenTelemetry | `open-telemetry/opentelemetry-kube-stack` 0.11.1 (0.129.1) | Maintained | `open-telemetry/opentelemetry-kube-stack` 0.25.1 (0.161.0) |

Two other deprecated Grafana charts are relevant even though this chart does not install them:

- **`grafana/lgtm-distributed`** was deprecated in November 2025 ([grafana/helm-charts#3977](https://github.com/grafana/helm-charts/pull/3977)) and was not carried over to `grafana-community`. This chart does **not** depend on it. It composes the individual component charts listed above.
- **`grafana/grafana-agent-operator`** is deprecated because Grafana Agent reached end of support at the end of 2025. Mimir and Tempo include it only as an optional meta-monitoring subchart, and it is disabled here.

To check the current flags yourself:

```bash
helm repo update grafana
for c in grafana loki-distributed tempo-distributed mimir-distributed lgtm-distributed; do
  printf '%-20s ' "$c"; helm show chart grafana/$c | grep -E '^(version|deprecated):' | tr '\n' ' '; echo
done
```

### Migrating to the maintained charts

Switching to the maintained charts requires migration work, not just a version bump:

- **Repository**: add `helm repo add grafana-community https://grafana-community.github.io/helm-charts` (or use `oci://ghcr.io/grafana-community/helm-charts`), then point the remaining `loki` and `tempo-distributed` dependencies at it (`grafana` already points there).
- **Loki**: replace `loki-distributed` with the `loki` chart in `Distributed` mode. That mode requires object storage, so the current `filesystem` configuration cannot be carried over. Follow [Migrate from `loki-distributed`](https://grafana.com/docs/loki/latest/setup/migrate/migrate-from-distributed/) to avoid losing data.
- **Tempo 3.x**: ingesters are replaced by a Kafka-backed write path (live-store and block-builder), and chart 3.0.0 removed the bundled MinIO subchart. See the chart's [UPGRADE.md](https://github.com/grafana-community/helm-charts/blob/main/charts/tempo-distributed/UPGRADE.md).
- **Mimir 6.x**: ingest storage (Kafka) is the default architecture. The `nginx` section was removed in favor of `gateway`, so the `<release>-mimir-nginx` URLs used by the Grafana data source and the OTel exporters change. Kubernetes 1.32+ is required. See the [CHANGELOG](https://github.com/grafana/mimir/blob/main/operations/helm/charts/mimir-distributed/CHANGELOG.md).
- **Grafana**: migrated to `grafana-community/grafana` 15.5.3 (Grafana 13.4.1) on December 23, 2026. The community chart continues the `grafana/grafana` chart in a new repository; move any `lgtm-distributed.grafana` overrides to top-level `grafana` to apply them. The production example enables ingress and a 10Gi volume with one SQLite replica and Recreate upgrades, which incur downtime. Configure shared PostgreSQL or MySQL and revisit storage before scaling out. Note the default image is now the `-distroless` variant and Kubernetes 1.25+ is required.

## References

- 📖 [Deploying an OpenTelemetry-native LGTM Stack on Kubernetes](https://awsmorocco.com/deploying-an-opentelemetry-native-lgtm-stack-on-kubernetes-6ed210e88d14) - Detailed implementation guide
- 🐳 [docker-otel-lgtm](https://github.com/grafana/docker-otel-lgtm) - Docker Compose version

## License

Apache 2.0
