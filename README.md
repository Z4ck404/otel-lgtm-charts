# OpenTelemetry + LGTM for Kubernetes

Install Grafana, Loki, Tempo, Mimir and an OpenTelemetry Collector on each node with one Helm release. Send telemetry to one internal endpoint and explore all three signals in Grafana. The default installation uses persistent volumes and a private SeaweedFS S3 service for Mimir. No MinIO, Kafka, operator, CRDs or cert-manager installation is required.

> [!IMPORTANT]
> Version 0.2 changes storage, services and collector configuration. **Use a new release and namespace for 0.1 migrations.** Read the [migration guide](docs/README.md#migrate-from-01) before changing an existing installation. The defaults prioritize a small footprint and use single replicas.

## First install

Use Kubernetes 1.32 or newer, Helm 3.18+ in the 3.x series, a matching kubectl, Make and a default dynamic StorageClass. The default claims request 39 GiB in total. The checks also need Bash, jq, curl and permission to port-forward pods and proxy services.

Run these commands from a checkout of this repository, with kubectl pointed at the intended cluster.

```sh
kubectl config current-context
kubectl get storageclass
make install
make check
make password
make grafana
```

Open [Grafana](http://localhost:3000) and sign in as `admin` with the generated password. Keep the port-forward running. In **Explore**, choose Mimir and query `container_cpu_time`, choose Loki and query `{service_name="stack-smoke"}`, or paste the trace ID printed by `make check` into Tempo.

For a **disposable kind cluster**, use the following sequence instead. The override relaxes kubelet certificate verification only for this test environment.

```sh
kind create cluster --name telemetry
make install VALUES_FILE=examples/kind-values.yaml
make check
```

To use Helm directly, run `make deps`, then `helm install otel-lgtm . -n observability --create-namespace --timeout 15m` and `make check`. Let the post-install bucket hook finish before waiting for workloads. Adding `--wait` to the initial Helm install can leave Mimir waiting for its own buckets.

## Send telemetry

The default Collector Service is internal to the cluster. Applications using OTLP/HTTP can set the following environment variables.

```yaml
env:
  - name: OTEL_EXPORTER_OTLP_ENDPOINT
    value: http://otel-lgtm-collector.observability.svc:4318
  - name: OTEL_EXPORTER_OTLP_PROTOCOL
    value: http/protobuf
```

Use port 4317 for gRPC. For local testing, run `make otlp` and use another terminal.

```sh
scripts/send-otlp-log.sh --endpoint http://127.0.0.1:4318 --message "hello from Kubernetes"
scripts/send-test-data.sh
scripts/test-external-metrics.sh
```

The Collector reads node metrics, kubelet metrics and pod logs. It enriches telemetry with Kubernetes metadata. Treat this as cluster-wide access to sensitive data. Use a trusted namespace and restrict access to the unauthenticated OTLP and backend APIs.

## Choose a configuration

| File | Purpose |
| --- | --- |
| [values.yaml](values.yaml) | Persistent, single-replica stack with generated S3 credentials |
| [values-dev.yaml](values-dev.yaml) | Ephemeral Grafana and Tempo, shorter retention |
| [minimal-values.yaml](examples/minimal-values.yaml) | Smaller claims for a new testing release |
| [kind-values.yaml](examples/kind-values.yaml) | Local kind kubelet certificate workaround |
| [production-values.yaml](examples/production-values.yaml) | External S3 for Mimir. Supply buckets and credentials first |
| [custom-exporters-values.yaml](examples/custom-exporters-values.yaml) | Mirror traces to an additional TLS endpoint |

For example, `make install RELEASE_NAME=demo NAMESPACE=telemetry VALUES_FILE=values-dev.yaml` installs a separate stack. Pass the same variables to subsequent Make commands. Use one embedded store per namespace and a unique release name per cluster. Use `make help` for all targets.

## Locked components

| Chart | Chart version | Application | Role |
| --- | --- | --- | --- |
| [grafana-community/grafana](https://github.com/grafana-community/helm-charts/tree/main/charts/grafana) | 15.5.3 | 13.4.1 | Grafana with three provisioned data sources |
| [grafana-community/loki](https://github.com/grafana-community/helm-charts/tree/main/charts/loki) | 22.6.0 | 3.7.11 | Monolithic log storage, TSDB v13, seven days |
| [grafana-community/tempo](https://github.com/grafana-community/helm-charts/tree/main/charts/tempo) | 3.2.2 | 3.1.2 | Single-binary tracing, 48 hours |
| [grafana/mimir-distributed](https://github.com/grafana/mimir/tree/main/operations/helm/charts/mimir-distributed) | 6.2.3 | 3.2.7 | Classic ingestion, seven days |
| [seaweedfs/seaweedfs](https://github.com/seaweedfs/seaweedfs/tree/master/k8s/charts/seaweedfs) | 4.59.0 | 4.59 | Local S3 storage for metrics, rules and alerts |
| [open-telemetry/opentelemetry-collector](https://github.com/open-telemetry/opentelemetry-helm-charts/tree/main/charts/opentelemetry-collector) | 0.185.0 | 0.167.0 | Kubernetes Collector DaemonSet |

Run `make deps` to build from [Chart.lock](Chart.lock) and `make lint` to validate all profiles. [CI](.github/workflows/kind.yaml) installs the chart on kind, checks Grafana and telemetry readback, upgrades the release and repeats the checks. On same-repository pull requests, a separate job updates one review comment with the tested commit, results, metrics counts, trace IDs and a link to the logs. Forks keep read-only checks. See [operations and migration](docs/README.md) for sizing, troubleshooting and backup requirements.

## Background

The [original deployment article](https://awsmorocco.com/deploying-an-opentelemetry-native-lgtm-stack-on-kubernetes-6ed210e88d14) describes the earlier architecture. This project was inspired by [docker-otel-lgtm](https://github.com/grafana/docker-otel-lgtm).

## License

Apache 2.0
