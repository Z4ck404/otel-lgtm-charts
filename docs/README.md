# OTEL LGTM Helm Chart

This repository packages a ready‑to‑run “LGTM” (Loki, Grafana, Tempo, Mimir) stack that is pre‑wired for OpenTelemetry data ingestion.  
It is designed for Kubernetes clusters and ships as a single Helm chart (`otel‑lgtm`) that wraps the upstream Grafana *lgtm-distributed* chart together with the OpenTelemetry operator and collectors.

This document explains the architecture, the default configuration, how the pieces fit together, and how to deploy and operate the stack in your own environment.

---

## 1. High-Level Architecture & Data Flow

```
   +-------------------+         +-------------------+         +------------------+
   | Applications      |  OTLP   | OTEL Collectors   |  OTLP   | LGTM Backends    |
   |  • Services       | ------> |  • Gateway (Svc)  | ------> |  • Loki (Logs)   |
   |  • Jobs           |         |  • DaemonSet      |         |  • Mimir (Metrics)|
   |  • CronJobs       |         |                    |         |  • Tempo (Traces) |
   +-------------------+         +-------------------+         +------------------+
                                          |                                |
                                          | Prometheus scrape              |
                                          v                                |
                                   Prometheus Receiver                     |
                                          |                                v
                                   /------'                         Grafana (Dashboards)
```

1. **Workloads emit telemetry** using OpenTelemetry SDKs or agents.
2. **OTEL collectors** (a gateway Deployment plus optional per-node DaemonSet) receive OTLP data and fan it out to the backends:
   * Logs are posted to **Loki** via the native OTLP HTTP ingest endpoint (`http://<release>-loki-distributor:3100/otlp/v1/logs`).
   * Metrics are sent to **Mimir** over OTLP HTTP (`http://<release>-mimir-nginx/otlp`).
   * Traces are forwarded to **Tempo** over OTLP gRPC (`<release>-tempo-distributor:4317`).
   * The DaemonSet can also scrape node/pod metrics via the embedded Prometheus receiver.
3. **Grafana** provides dashboards and exploration views for logs, metrics, and traces with prewired data sources.

All services run inside a single namespace (default: `observability`). The chart exposes optional ingress / Gateway API / NodePort endpoints for the OTEL gateway and Grafana.

---

## 2. Components & Tools

| Component                 | Source Chart / Image                                   | Purpose                                                                 |
|---------------------------|---------------------------------------------------------|-------------------------------------------------------------------------|
| `lgtm-distributed`        | [`grafana/lgtm-distributed`](https://github.com/grafana/lgtm-stack-helm) | Deploys Loki, Tempo, Mimir, Grafana and their supporting services       |
| Grafana                   | `grafana/grafana`                                       | Dashboards, Explore, alerting UI                                       |
| Loki (3.x)                | `grafana/loki:3.0.0`                                    | Log storage & query engine with OTLP/HTTP ingest enabled               |
| Tempo                     | `grafana/tempo`                                         | Distributed tracing backend                                            |
| Mimir                     | `grafana/mimir`                                         | Long-term metrics storage with Prometheus-compatible API               |
| OTEL operator + collectors| [`open-telemetry/opentelemetry-helm-charts`](https://github.com/open-telemetry/opentelemetry-helm-charts) | Manages OpenTelemetryCollector CRDs & provides gateway/daemon collectors |
| Helm                      | CLI                                                     | Template rendering & release management                                |
| `kubectl`                 | CLI                                                     | Cluster interaction (namespaces, logs, debugging)                      |

### Tools you’ll need locally

* Kubernetes cluster (kind, k3d, AKS, EKS, GKE, etc.)
* [Helm 3.11+](https://helm.sh)
* `kubectl`

---

## 3. Configuration Structure (`values.yaml`)

The chart is primarily configured through a top-level `values.yaml` file. Major sections:

### 3.1 `lgtm-distributed` Overrides

```yaml
lgtm-distributed:
  loki:
    enabled: true
    gateway:
      enabled: true          # Creates the nginx gateway service
    memberlist:
      service:
        enabled: true        # Headless service required for the gossip ring
```

These overrides ensure the Loki distributor, ingesters, queriers, and ruler can discover each other using the `*-memberlist` headless service. Without it, the ring remains empty and OTLP log writes fail with `empty ring`.

### 3.2 Loki (OTLP‑ready) Configuration

```yaml
loki:
  enabled: true
  loki:
    image:
      tag: "3.0.0"
    structuredConfig: {}       # we override via the `config:` block instead
    config: |
      auth_enabled: false
      server:
        http_listen_port: 3100
      common:
        compactor_address: {{ printf "http://%s:3100" (include "loki.compactorFullname" .) }}
        instance_interface_names:
          - eth0
        path_prefix: /var/loki
        replication_factor: 1
        ring:
          kvstore:
            store: memberlist
      memberlist:
        cluster_label: {{ printf "%s.%s" (include "loki.fullname" .) .Release.Namespace }}
        join_members:
          - {{ include "loki.fullname" . }}-memberlist
      …
      limits_config:
        allow_structured_metadata: true
      schema_config:
        configs:
          - from: "2024-01-01"
            store: tsdb
            object_store: filesystem
            schema: v13
            index:
              prefix: loki_index_
              period: 24h
      storage_config:
        filesystem:
          directory: /var/loki/chunks
        tsdb_shipper:
          active_index_directory: /var/loki/index
          cache_location: /var/loki/cache
          cache_ttl: 24h
      …
```

Key points:
* **OTLP ingestion** is enabled via Loki 3.0’s native `/otlp/v1/logs` endpoint.  
* We target the distributor service (`http://<release>-loki-distributor:3100/otlp`) from the OTEL collectors.
* `allow_structured_metadata: true` **requires** schema `v13` and `tsdb` index type. The config enforces that combination so the distributor accepts structured metadata from OTLP log records.
* `instance_interface_names: [eth0]` instructs Loki to advertise pod IPs instead of `127.0.0.1`, which is critical for the memberlist ring.

### 3.3 Tempo & Mimir

Both Tempo and Mimir primarily use the upstream defaults but remain enabled so that traces and metrics can be ingested through the OTEL gateway. You can override resource requests/limits, retention, or storage backends by extending the `values.yaml` sections under `tempo:` and `mimir:` as required.

### 3.4 Grafana

Under `grafana`, the values file pre-wires Loki, Mimir, and Tempo data sources and disables optional extras (like Grafana OnCall dashboards) by default. Adjust admin credentials or enable persistence for production.

### 3.5 OpenTelemetry Collectors

The default gateway configuration in `values.yaml` sends:

* **Logs** → `otlphttp/loki` exporter pointing at `http://{{ .Release.Name }}-loki-distributor:3100/otlp`
* **Metrics** → `otlphttp/mimir` exporter to the Mimir nginx service
* **Traces** → `otlp/tempo` exporter (`<release>-tempo-distributor:4317`)

The DaemonSet collector can be toggled via `opentelemetry-kube-stack.collectors.daemon.enabled`. By default we run both a gateway (for centralized ingest) and an optional per-node daemon for host + kubelet metrics/logs.

---

## 4. Deployment Guide

### 4.1 Prerequisites

1. Kubernetes cluster with sufficient CPU/memory (for testing, a KinD or k3d cluster with 4 CPU / 8 GiB total works).
2. Ensure the required Helm repos exist:

```bash
helm repo add grafana https://grafana.github.io/helm-charts
helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts
helm repo update
```

### 4.2 Install the Stack

```bash
# Fetch dependencies (lgtm-distributed, otel operator)
make deps

# Deploy into the 'observability' namespace using the default values
make install
# or for the trimmed down example:
make install-minimal
```

By default:
* Namespace: `observability`
* Release name: `otel-lgtm`
* Retrieve the Grafana admin password with `kubectl -n observability get secret otel-lgtm-grafana -o jsonpath='{.data.admin-password}' | base64 -d && echo`

Validate the deployment:
```bash
kubectl get pods -n observability
kubectl get svc -n observability | grep loki-memberlist   # should exist!
```

### 4.3 Post‑Install Checks

* **Loki ring healthy?**
  ```bash
  kubectl logs -n observability deployment/otel-lgtm-loki-distributor -f
  ```
  You should *not* see `empty ring` or `Failed to resolve …-memberlist` errors. If you do, confirm the memberlist service exists (`kubectl get svc otel-lgtm-loki-memberlist -n observability`).

* **Grafana**: Port-forward or expose via ingress to explore dashboards.
  ```bash
  kubectl port-forward -n observability svc/otel-lgtm-grafana 3000:80
  open http://localhost:3000
  ```

### 4.5 Accepting External OTLP Traffic

By default the OTEL gateway Deployment exposes both OTLP/gRPC (4317) and OTLP/HTTP (4318) inside the cluster.  
To ingest telemetry from outside the cluster:

1. **Expose the gateway service.** `values.yaml` enables a dedicated `otel-gateway-external` Service:
   ```yaml
   opentelemetry-kube-stack:
     gatewayExposure:
       service:
         enabled: true
         name: otel-gateway-external
         type: NodePort          # or change to LoadBalancer for cloud environments
         ports:
           - name: otlp-grpc
             port: 4317
             targetPort: 4317
             nodePort: 30317     # optional when using NodePort
           - name: otlp-http
             port: 4318
             targetPort: 4318
             nodePort: 30318
   ```

   * On managed clouds, set `type: LoadBalancer` (and optionally `loadBalancerSourceRanges`) to obtain a public endpoint directly.
   * When running on bare metal or KinD, the default NodePort can be reached via the node IP: `https://<node-ip>:30317/30318`.

2. **Point your external OTLP client at the gateway.** For example (HTTP):
   ```bash
   export OTEL_EXPORTER_OTLP_ENDPOINT="http://YOUR_GATEWAY_HOST:4318"
   export OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf
   ```
   or for gRPC:
   ```bash
   export OTEL_EXPORTER_OTLP_ENDPOINT="http://YOUR_GATEWAY_HOST:4317"
   export OTEL_EXPORTER_OTLP_PROTOCOL=grpc
   ```

3. **Verify ingestion.** The gateway forwards log data through the `otlphttp/loki` exporter to `http://<release>-lgtm-loki-distributor:3100/otlp`.  
   Inspect the distributor logs to ensure events are received and the ring is healthy:
   ```bash
   kubectl logs -n observability deployment/otel-lgtm-loki-distributor -f
   ```

4. **Send a quick test log.** The repository includes a helper script that emits a single OTLP log to the gateway:
   ```bash
   # For a public endpoint
   scripts/send-otlp-log.sh --endpoint logs.example.com:4318 --message "hello from the outside"

    # Or let the script discover the NodePort / LoadBalancer address via kubectl
   scripts/send-otlp-log.sh --namespace observability --release otel-lgtm
   ```
   The log should appear in Grafana’s *Explore* view (Loki data source) within a few seconds. If you see repeated `empty ring` responses, revisit the memberlist configuration as described in the troubleshooting table.

> **Important:** If you change the service name or release/namespace, update the `memberlist.join_members`, `tail_proxy_url`, and exporter endpoints so the components continue to resolve each other.

* **Send sample telemetry**:
  ```bash
  ./scripts/send-test-data.sh
  ./scripts/test-external-metrics.sh
  ```
  Verify results in Grafana → *Explore* (switch between Loki/Tempo/Mimir data sources).

### 4.4 Upgrades & Schema Considerations

When upgrading:
1. Ensure Loki continues to run with `schema v13` before enabling structured metadata.
2. For existing deployments on Loki v2.x with BoltDB-shipper, follow Grafana’s [TSDB migration guide](https://grafana.com/docs/loki/latest/setup/manage/retention/#tsdb-storage-engine) before enabling `tsdb` to avoid data loss.
3. Use `helm rollback` if a change breaks the ring (e.g., misconfigured memberlist service or incorrect hostname).

---

## 5. Troubleshooting

| Symptom / Log Message                                               | Likely Cause                                            | Resolution |
|---------------------------------------------------------------------|---------------------------------------------------------|------------|
| `Failed to resolve <release>-lgtm-loki-memberlist … no such host`   | Memberlist headless service disabled or misnamed        | Ensure `lgtm-distributed.loki.memberlist.service.enabled=true` so the service is created |
| `empty ring` / `at least 1 live replicas required, could only find 0` | Loki ring unhealthy (no ingesters joined)               | Check memberlist service, watch ingester logs, verify `instance_interface_names` so pods advertise real IPs |
| HTTP 500 on `/otlp/v1/logs`: `structured metadata` errors          | Schema not set to `tsdb`/`v13`, or `allow_structured_metadata` mismatch | Use the provided config block (tsdb schema + allow_structured_metadata). For existing clusters migrate indexes |
| `lookup <service> on <cluster DNS>: no such host`                   | Namespace mismatch or release name change               | Update `join_members`, `tail_proxy_url`, and exporter URLs to match your release & namespace |
| OTEL collector drops metrics with `duplicate sample` errors        | Prometheus scrape interval conflicts                    | Check Prometheus receiver config; ensure `metric_relabel_configs` or adjust scrape intervals to avoid duplicates |

---
