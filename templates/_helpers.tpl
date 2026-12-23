{{/* Match the upstream fullname convention, including releases named after a backend. */}}
{{- define "stack.backend" -}}
{{- $release := (index . 0).Release.Name -}}
{{- $name := index . 1 -}}
{{- if contains $name $release -}}
{{- $release -}}
{{- else -}}
{{- printf "%s-%s" $release $name -}}
{{- end -}}
{{- end -}}
