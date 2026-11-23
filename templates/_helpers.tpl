{{/*
Expand the name of the chart.
*/}}
{{- define "pyramidAnalytics.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
We truncate at 63 chars because some Kubernetes name fields are limited to this (by the DNS naming spec).
If release name contains chart name it will be used as a full name.
*/}}
{{- define "pyramidAnalytics.fullname" -}}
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
{{- define "pyramidAnalytics.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "pyramidAnalytics.labels" -}}
helm.sh/chart: {{ include "pyramidAnalytics.chart" . }}
{{ include "pyramidAnalytics.selectorLabels" . }}
{{- if (include "pyramidAnalytics.imageTag" .) }}
app.kubernetes.io/version: {{ include "pyramidAnalytics.imageTag" . | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
The image tag used for every Pyramid service. Defaults to the chart's appVersion, but can be
overridden via .Values.imageTag for development/testing - e.g. to point every service at a
specific dev build. All services use the same tag, since mixing versions across Pyramid's
components is not supported.
*/}}
{{- define "pyramidAnalytics.imageTag" -}}
{{- .Values.imageTag | default .Chart.AppVersion -}}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "pyramidAnalytics.selectorLabels" -}}
app.kubernetes.io/name: {{ include "pyramidAnalytics.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}


{{- define "pyramidAnalytics.baseEnv" -}}
- name: PYRAMID_DOCKER_REGISTRY
  value: "{{ .Values.repo }}"
- name: host_name
  valueFrom:
    fieldRef:
      fieldPath: status.podIP
- name: machine_desc
  valueFrom:
    fieldRef:
      fieldPath: metadata.name
- name: namespace
  valueFrom:
    fieldRef:
      fieldPath: metadata.namespace
{{- end }}


{{- define "pyramidAnalytics.podSecurityContext" -}}
  securityContext:
    runAsNonRoot: true
    runAsUser: 1001
    runAsGroup: 1001
    fsGroup: 1001
{{- end }}

{{- define "pyramidAnalytics.containerSecurityContext" -}}
  securityContext:
    allowPrivilegeEscalation: false
{{- end }}

{{- define "pyramidAnalytics.dbMtls.mountPath" -}}
{{- (.Values.dbMtls | default dict).mountPath | default "/opt/pyramid/conf/db-certs" }}
{{- end }}

{{- define "pyramidAnalytics.dbMtls.mount" -}}
{{- $dbMtls := $.Values.dbMtls | default dict }}
{{- if $dbMtls.enabled }}
    volumeMounts:
    - name: db-client-certs
      mountPath: {{ include "pyramidAnalytics.dbMtls.mountPath" $ }}
      readOnly: true
{{- end }}
{{- end }}

{{- define "pyramidAnalytics.dbMtls.volume" -}}
{{- $dbMtls := $.Values.dbMtls | default dict }}
{{- if $dbMtls.enabled }}
volumes:
  - name: db-client-certs
    secret:
      secretName: {{ $dbMtls.secretName | default "pyramid-db-client-cert" }}
      defaultMode: 0440
{{- end }}
{{- end }}

{{- define "pyramidAnalytics.unattended.licenseDir" -}}
/opt/pyramid/unattended-license
{{- end }}

{{- define "pyramidAnalytics.unattended.licenseFile" -}}
{{ include "pyramidAnalytics.unattended.licenseDir" . }}/license
{{- end }}

{{/*
Renders "true" when the unattended license should be delivered as a mounted file.
*/}}
{{- define "pyramidAnalytics.unattended.hasLicense" -}}
{{- if and .Values.unattended.enabled .Values.unattended.installationData.license -}}
true
{{- end -}}
{{- end }}

{{/*
Shared by every pod. Pass the root context, or (dict "root" $ "withLicense" true) for the pod
running the unattended installer so it also gets the unattended license file mounted.
*/}}
{{- define "pyramidAnalytics.mount" -}}
{{- $ctx := .root | default . }}
{{- $storage := (not (eq "other" $ctx.Values.storage.type)) }}
{{- $dbMtls := $ctx.Values.dbMtls | default dict }}
{{- $license := and .withLicense (include "pyramidAnalytics.unattended.hasLicense" $ctx) }}
{{- if or $storage $dbMtls.enabled $license }}
    volumeMounts:
{{- if $storage }}
    - name: persistent-storage
      mountPath: /opt/pyramid-repo
{{- end }}
{{- if $dbMtls.enabled }}
    - name: db-client-certs
      mountPath: {{ include "pyramidAnalytics.dbMtls.mountPath" $ctx }}
      readOnly: true
{{- end }}
{{- if $license }}
    - name: unattended-license
      mountPath: {{ include "pyramidAnalytics.unattended.licenseDir" $ctx }}
      readOnly: true
{{- end }}
{{- end }}
{{- end }}

{{- define "pyramidAnalytics.volume" -}}
{{- $ctx := .root | default . }}
{{- $storage := (not (eq "other" $ctx.Values.storage.type)) }}
{{- $dbMtls := $ctx.Values.dbMtls | default dict }}
{{- $license := and .withLicense (include "pyramidAnalytics.unattended.hasLicense" $ctx) }}
{{- if or $storage $dbMtls.enabled $license }}
volumes:
{{- if $storage }}
- name: persistent-storage
  persistentVolumeClaim:
    claimName: {{ $ctx.Values.storage.claim.name }}
{{- end }}
{{- if $dbMtls.enabled }}
- name: db-client-certs
  secret:
    secretName: {{ $dbMtls.secretName | default "pyramid-db-client-cert" }}
    defaultMode: 0440
{{- end }}
{{- if $license }}
- name: unattended-license
  secret:
    secretName: unattended-installation
    defaultMode: 0440
    items:
      - key: license
        path: license
{{- end }}
{{- end }}
{{- end }}

{{/*
Renders a nodeSelector block for a workload.
Pass a dict with:
  root  - the top-level context, $
  local - that workload's .Values.<service>.nodeSelector, may be nil
A non-empty "local" selector always wins. Otherwise, the global .Values.nodeSelector is used.
*/}}
{{- define "pyramidAnalytics.nodeSelector" -}}
{{- $ns := .local -}}
{{- if not $ns -}}
{{- $ns = .root.Values.nodeSelector -}}
{{- end -}}
{{- if $ns -}}
nodeSelector:
{{- range $key, $value := $ns }}
  {{ $key }}: {{ $value | quote }}
{{- end }}
{{- end }}
{{- end }}

{{- define "pyramidAnalytics.unattended.json" -}}
{{- if .Values.unattended.enabled -}}
{{- /* Render the json field for unattended installation by converting .Values.unattended.installationData to json */ -}}
{{- with $dict := deepCopy .Values.unattended.installationData -}}
{{- if $.Values.dbMtls.enabled -}}
{{- $_ := unset $dict "dbPass" -}}
{{- end -}}
{{- /* The license is delivered as a mounted file (PYRAMID_UNATTENDED_LICENSE_FILE), not inside the json */ -}}
{{- $_ := unset $dict "license" -}}
json: '{{ $dict | toJson }}'
{{- end }}
{{- end }}
{{- end }}
