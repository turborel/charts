{{/*
The chart's name, and the release's full name: the release's name, with
the chart's after it unless it already holds it, held to 63 characters as
a DNS label is.
*/}}
{{- define "turborel.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{- define "turborel.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else if contains .Chart.Name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name .Chart.Name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
The headless Service a StatefulSet's pods are named under.
*/}}
{{- define "turborel.headless" -}}
{{- printf "%s-headless" (include "turborel.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
The labels of every object, and the ones a selector matches on, which
cannot change once a StatefulSet is made.
*/}}
{{- define "turborel.labels" -}}
helm.sh/chart: {{ printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{ include "turborel.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{- define "turborel.selectorLabels" -}}
app.kubernetes.io/name: {{ include "turborel.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "turborel.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "turborel.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}

{{- define "turborel.image" -}}
{{- printf "%s:%s" .Values.image.repository (default .Chart.AppVersion .Values.image.tag) }}
{{- end }}

{{/*
Where the owner's password and the TLS files are mounted, the paths the
operator mounts them at, so a database moves between the two as it is.
*/}}
{{- define "turborel.ownerDir" -}}
/etc/turborel/owner
{{- end }}

{{- define "turborel.tlsDir" -}}
/etc/turborel/tls
{{- end }}

{{/*
The Secret the server's certificate is read from: the one tls.existingSecret
names, or the one cert-manager keeps for the chart's Certificate.
*/}}
{{- define "turborel.tlsSecret" -}}
{{- if .Values.tls.existingSecret }}
{{- .Values.tls.existingSecret }}
{{- else }}
{{- printf "%s-tls" (include "turborel.fullname" .) | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}

{{/*
The Service's DNS names, the certificate's names, and those tls.certManager
adds.
*/}}
{{- define "turborel.dnsNames" -}}
{{- $name := include "turborel.fullname" . }}
{{- $namespace := .Release.Namespace -}}
- {{ $name }}
- {{ printf "%s.%s" $name $namespace }}
- {{ printf "%s.%s.svc" $name $namespace }}
- {{ printf "%s.%s.svc.%s" $name $namespace .Values.clusterDomain }}
{{- range .Values.tls.certManager.dnsNames }}
- {{ . }}
{{- end }}
{{- end }}

{{/*
The settings the chart sets from tls, which `settings` may not set too, as
a value there would undo them.
*/}}
{{- define "turborel.ownSettings" -}}
SERVER.TLS SERVER.TLS_CERTIFICATE SERVER.TLS_KEY SERVER.SCRAM_WITHOUT_TLS
{{- end }}

{{/*
Fails the release, saying why, where its values would give a server no one
can log in to, or one whose password the chart would have to make.
*/}}
{{- define "turborel.validate" -}}
{{- if not .Values.auth.existingSecret }}
{{- fail "auth.existingSecret is required. Name a Secret with the keys username and password, as the operator's ownerSecret has. The chart makes no password, since one made would change on each upgrade and stay in the release history." }}
{{- end }}
{{- if .Values.tls.enabled }}
{{- if and .Values.tls.existingSecret .Values.tls.certManager.issuerRef }}
{{- fail "tls.existingSecret and tls.certManager.issuerRef both name a certificate. Give one of them." }}
{{- end }}
{{- if not (or .Values.tls.existingSecret .Values.tls.certManager.issuerRef) }}
{{- fail "TLS is on, so the server needs a certificate. Set tls.existingSecret to a kubernetes.io/tls Secret, or tls.certManager.issuerRef to a cert-manager issuer, or tls.enabled to false to serve plain TCP, where no password is taken." }}
{{- end }}
{{- end }}
{{- $own := splitList " " (include "turborel.ownSettings" .) }}
{{- range $name, $value := .Values.settings }}
{{- if has (upper $name) $own }}
{{- fail (printf "settings.%s is the chart's own, set from tls. Leave it out of settings." $name) }}
{{- end }}
{{- end }}
{{- end }}
