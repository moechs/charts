{{- define "photoprism.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{- define "photoprism.fullname" -}}
{{- if .Values.fullnameOverride -}}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- $name := default .Chart.Name .Values.nameOverride -}}
{{- if contains $name .Release.Name -}}
{{- .Release.Name | trunc 63 | trimSuffix "-" -}}
{{- else -}}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "photoprism.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" -}}
{{- end -}}

{{/* Immutable on the StatefulSet: must stay identical to chart 1.x. */}}
{{- define "photoprism.selectorLabels" -}}
app.kubernetes.io/name: {{ include "photoprism.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end -}}

{{- define "photoprism.labels" -}}
helm.sh/chart: {{ include "photoprism.chart" . }}
{{ include "photoprism.selectorLabels" . }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end -}}

{{- define "photoprism.serviceAccountName" -}}
{{- if .Values.serviceAccount.create -}}
{{- default (include "photoprism.fullname" .) .Values.serviceAccount.name -}}
{{- else -}}
{{- default "default" .Values.serviceAccount.name -}}
{{- end -}}
{{- end -}}

{{- define "photoprism.image" -}}
{{- $ref := printf "%s:%s" .Values.image.repository (.Values.image.tag | default .Chart.AppVersion | toString) -}}
{{- if .Values.image.digest -}}
{{- printf "%s@%s" $ref .Values.image.digest -}}
{{- else -}}
{{- $ref -}}
{{- end -}}
{{- end -}}

{{/* Path component of PHOTOPRISM_SITE_URL without trailing slash. */}}
{{- define "photoprism.basePath" -}}
{{- with (.Values.config | default dict).PHOTOPRISM_SITE_URL -}}
{{- (urlParse .).path | trimSuffix "/" -}}
{{- end -}}
{{- end -}}

{{- define "photoprism.databaseDSN" -}}
{{- $db := .Values.database -}}
{{- if eq $db.driver "sqlite" -}}
{{- if .Values.persistence.storagePath -}}
{{- printf "%s/photoprism.sqlite" .Values.persistence.storagePath -}}
{{- else -}}
photoprism.sqlite
{{- end -}}
{{- else -}}
{{- $host := required "database.host is required when database.driver=mysql" $db.host -}}
{{- $user := required "database.user is required when database.driver=mysql" $db.user -}}
{{- $name := required "database.name is required when database.driver=mysql" $db.name -}}
{{- $dsn := printf "%s:%s@tcp(%s:%d)/%s" $user ($db.password | default "" | toString) $host ($db.port | default 3306 | int) $name -}}
{{- if $db.params -}}
{{- printf "%s?%s" $dsn $db.params -}}
{{- else -}}
{{- $dsn -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/* "true" when any 1.x-style raw volume list is set. */}}
{{- define "photoprism.rawPersistence" -}}
{{- $p := .Values.persistence -}}
{{- if and $p.enabled (or $p.volumes $p.volumeMounts $p.volumeClaimTemplates) -}}
true
{{- end -}}
{{- end -}}

{{/* Names of the structured volumes in use. */}}
{{- define "photoprism.volumeNames" -}}
storage originals{{ if .Values.persistence.import.enabled }} import{{ end }}
{{- end -}}

{{- define "photoprism.volumeMounts" -}}
{{- $p := .Values.persistence -}}
{{- $mounts := list -}}
{{- if $p.volumeMounts -}}
  {{- $mounts = $p.volumeMounts -}}
{{- else if include "photoprism.rawPersistence" . -}}
  {{- /* The 1.x default mounts. Users who overrode only `volumes` relied on them. */ -}}
  {{- $mounts = list
        (dict "name" "originals" "mountPath" "/photoprism/originals" "subPath" "photos/family")
        (dict "name" "storage" "mountPath" "/photoprism/storage") -}}
{{- else -}}
  {{- range $name := splitList " " (include "photoprism.volumeNames" .) -}}
    {{- $vol := index $p $name -}}
    {{- $path := index $p (printf "%sPath" $name) | default (printf "/photoprism/%s" $name) -}}
    {{- $m := dict "name" $name "mountPath" $path -}}
    {{- if $vol.subPath }}{{ $_ := set $m "subPath" $vol.subPath }}{{ end -}}
    {{- if $vol.readOnly }}{{ $_ := set $m "readOnly" true }}{{ end -}}
    {{- $mounts = append $mounts $m -}}
  {{- end -}}
{{- end -}}
{{- toYaml (concat $mounts .Values.extraVolumeMounts) -}}
{{- end -}}

{{- define "photoprism.volumes" -}}
{{- $p := .Values.persistence -}}
{{- $volumes := list -}}
{{- if not $p.enabled -}}
  {{- /* Also cover names used by 1.x-style lists, so no mount is left dangling. */ -}}
  {{- $names := splitList " " (include "photoprism.volumeNames" .) -}}
  {{- range concat ($p.volumes | default list) ($p.volumeMounts | default list) }}{{ $names = append $names .name }}{{ end -}}
  {{- range $p.volumeClaimTemplates }}{{ $names = append $names .metadata.name }}{{ end -}}
  {{- range .Values.extraVolumes }}{{ $names = without $names .name }}{{ end -}}
  {{- range $name := uniq $names -}}
    {{- $volumes = append $volumes (dict "name" $name "emptyDir" dict) -}}
  {{- end -}}
{{- else if include "photoprism.rawPersistence" . -}}
  {{- $volumes = $p.volumes | default list -}}
{{- else -}}
  {{- range $name := splitList " " (include "photoprism.volumeNames" .) -}}
    {{- $vol := index $p $name -}}
    {{- $v := dict "name" $name -}}
    {{- if $vol.existingClaim -}}
      {{- $_ := set $v "persistentVolumeClaim" (dict "claimName" $vol.existingClaim) -}}
    {{- else if $vol.volume -}}
      {{- $v = merge $v (deepCopy $vol.volume) -}}
    {{- else -}}
      {{- $_ := set $v "persistentVolumeClaim" (dict "claimName" (printf "%s-%s" (include "photoprism.fullname" $) $name)) -}}
    {{- end -}}
    {{- $volumes = append $volumes $v -}}
  {{- end -}}
{{- end -}}
{{- $volumes = concat $volumes .Values.extraVolumes -}}
{{- if $volumes -}}
{{- toYaml $volumes -}}
{{- end -}}
{{- end -}}

{{/* Fail early on combinations that would break or silently lose data. */}}
{{- define "photoprism.validate" -}}
{{- $p := .Values.persistence -}}
{{- if not (has .Values.database.driver (list "sqlite" "mysql")) -}}
  {{- fail (printf "Unsupported database.driver %q (supported: sqlite, mysql)" .Values.database.driver) -}}
{{- end -}}
{{- if and (eq .Values.database.driver "sqlite") (gt (int .Values.replicaCount) 1) -}}
  {{- fail "replicaCount > 1 is not supported with SQLite (risk of database corruption)" -}}
{{- end -}}
{{- if include "photoprism.rawPersistence" . -}}
  {{- if not (or $p.volumes $p.volumeClaimTemplates) -}}
    {{- fail "persistence.volumeMounts is set but neither persistence.volumes nor persistence.volumeClaimTemplates is. See UPGRADING.md" -}}
  {{- end -}}
  {{- if $p.import.enabled -}}
    {{- fail "persistence.import.enabled cannot be combined with persistence.volumes/volumeMounts/volumeClaimTemplates; add the import volume to those lists instead" -}}
  {{- end -}}
  {{- range $name := list "storage" "originals" "import" -}}
    {{- $vol := index $p $name -}}
    {{- if or $vol.existingClaim $vol.volume -}}
      {{- fail (printf "persistence.%s.existingClaim/volume cannot be combined with persistence.volumes/volumeMounts/volumeClaimTemplates" $name) -}}
    {{- end -}}
  {{- end -}}
  {{- $names := list -}}
  {{- range concat ($p.volumes | default list) .Values.extraVolumes }}{{ $names = append $names .name }}{{ end -}}
  {{- range $p.volumeClaimTemplates }}{{ $names = append $names .metadata.name }}{{ end -}}
  {{- range fromYamlArray (include "photoprism.volumeMounts" .) -}}
    {{- if not (has .name $names) -}}
      {{- fail (printf "volumeMount %q has no matching entry in persistence.volumes or persistence.volumeClaimTemplates. See UPGRADING.md" .name) -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- if and $p.enabled $p.importPath (not $p.import.enabled) (not (include "photoprism.rawPersistence" .)) -}}
  {{- $persisted := false -}}
  {{- range fromYamlArray (include "photoprism.volumeMounts" .) -}}
    {{- if hasPrefix (printf "%s/" (trimSuffix "/" .mountPath)) (printf "%s/" (trimSuffix "/" $p.importPath)) }}{{ $persisted = true }}{{ end -}}
  {{- end -}}
  {{- if not $persisted -}}
    {{- fail "persistence.importPath is not on any mounted volume, imported files would be lost on restart. Set persistence.import.enabled=true" -}}
  {{- end -}}
{{- end -}}
{{- if .Values.gateway.create -}}
  {{- $_ := required "gateway.className is required when gateway.create=true" .Values.gateway.className -}}
{{- end -}}
{{- if .Values.httpRoute.enabled -}}
  {{- if not (or .Values.httpRoute.parentRefs .Values.gateway.create) -}}
    {{- fail "httpRoute.parentRefs is required unless gateway.create=true" -}}
  {{- end -}}
  {{- if .Values.httpRoute.httpsRedirect.enabled -}}
    {{- if .Values.httpRoute.parentRefs -}}
      {{- if not .Values.httpRoute.httpsRedirect.parentRefs -}}
        {{- fail "httpRoute.httpsRedirect.parentRefs is required when httpRoute.parentRefs is set" -}}
      {{- end -}}
      {{- range .Values.httpRoute.parentRefs -}}
        {{- if not (or .sectionName .port) -}}
          {{- fail "httpsRedirect needs sectionName or port on every httpRoute.parentRefs entry, otherwise the main route also serves plain HTTP" -}}
        {{- end -}}
      {{- end -}}
    {{- else if not (or .Values.gateway.tls.certificateRefs .Values.gateway.listeners) -}}
      {{- fail "httpsRedirect needs gateway.tls.certificateRefs (or custom gateway.listeners)" -}}
    {{- end -}}
  {{- end -}}
{{- end -}}
{{- end -}}
