{{/*
Expand the name of the chart.
*/}}
{{- define "otel-lgtm-stack.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "otel-lgtm-stack.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "otel-lgtm-stack.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "otel-lgtm-stack.labels" -}}
helm.sh/chart: {{ include "otel-lgtm-stack.chart" . }}
{{ include "otel-lgtm-stack.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "otel-lgtm-stack.selectorLabels" -}}
app.kubernetes.io/name: {{ include "otel-lgtm-stack.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "otel-lgtm-stack.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "otel-lgtm-stack.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{/*
Derive the OpenTelemetry collector name for the gateway instance.
This mirrors the logic from the opentelemetry-kube-stack subchart so that we can
reference the generated Service/Pods from this parent chart.
*/}}
{{- define "otel-lgtm-stack.gatewayCollectorName" -}}
{{- $otel := (index .Values "opentelemetry-kube-stack") | default dict -}}
{{- $globalOverride := $otel.fullnameOverride | default "" -}}
{{- $collector := (index ($otel.collectors | default dict) "gateway") | default dict -}}
{{- if $globalOverride }}
  {{- $globalOverride | trunc 63 | trimSuffix "-" -}}
{{- else if $collector.fullnameOverride }}
  {{- $collector.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else }}
  {{- $subchartName := "opentelemetry-kube-stack" -}}
  {{- $suffix := default $subchartName ($collector.suffix | default "") -}}
  {{- if contains $suffix .Release.Name }}
    {{- .Release.Name | trunc 63 | trimSuffix "-" -}}
  {{- else }}
    {{- printf "%s-%s" .Release.Name $suffix | trunc 63 | trimSuffix "-" -}}
  {{- end }}
{{- end }}
{{- end }}

{{/*
Service name for the gateway collector. The operator creates a Service with the collector name.
*/}}
{{- define "otel-lgtm-stack.gatewayCollectorServiceName" -}}
{{- include "otel-lgtm-stack.gatewayCollectorName" . -}}
{{- end }}

{{/*
Selector labels targeting gateway collector pods.
*/}}
{{- define "otel-lgtm-stack.gatewaySelectorLabels" -}}
app.kubernetes.io/component: opentelemetry-collector
app.kubernetes.io/instance: {{ include "otel-lgtm-stack.gatewayCollectorName" . }}
release: {{ .Release.Name }}
{{- end }}
