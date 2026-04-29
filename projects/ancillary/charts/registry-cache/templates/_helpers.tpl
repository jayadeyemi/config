{{- define "registry-cache.fullname" -}}
{{- printf "%s-%s" .Release.Name .cacheName | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "registry-cache.labels" -}}
app.kubernetes.io/name: registry-cache
app.kubernetes.io/instance: {{ .Release.Name | quote }}
app.kubernetes.io/component: {{ .cacheName | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service | quote }}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | quote }}
{{- end -}}
