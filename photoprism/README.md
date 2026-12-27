# PhotoPrism Helm chart

[PhotoPrism](https://photoprism.org/) is a self-hosted photo management app.
This chart runs it as a StatefulSet, with SQLite or an external MySQL/MariaDB,
and exposes it through a Service, Ingress or Gateway API.

Requirements: Kubernetes >= 1.25, Helm 3 or 4. Gateway features need the
[Gateway API](https://gateway-api.sigs.k8s.io/) CRDs and a controller.

## Install

```bash
helm repo add photoprism https://moechs.github.io/photoprism-helm/
helm install photoprism photoprism/photoprism -n photoprism --create-namespace \
  --set adminPassword='change-me-please'
kubectl -n photoprism port-forward svc/photoprism 2342:80
helm test photoprism -n photoprism
```

Upgrading from 1.x: see [UPGRADING.md](https://github.com/moechs/photoprism-helm/blob/main/UPGRADING.md).

## Persistence
For `storage`, `originals` and the optional `import` volume the source is
`existingClaim`, else `volume` (raw source such as `nfs`), else a chart-created PVC.
Chart-created PVCs survive `helm uninstall` (`retain: true`).
SQLite on NFS is prone to locking problems; put `storage` on block storage or use MariaDB.

## Gateway API

```yaml
httpRoute:
  enabled: true
  parentRefs:
    - {name: shared-gateway, namespace: gateway-system, sectionName: https}
  hostnames: [photos.example.com]
config:
  PHOTOPRISM_SITE_URL: "https://photos.example.com/"
  PHOTOPRISM_DISABLE_TLS: "true"
```

- A shared Gateway must permit this namespace in `listeners[].allowedRoutes`.
- `gateway.create=true` creates a Gateway for this release. TLS Secrets must exist in the
  release namespace (create them yourself or with cert-manager).
- Large uploads: controllers often have short default timeouts or body limits.
  `httpRoute.timeouts.request: "0s"` disables the request timeout where supported;
  body limits are set with controller-specific policies.
- A SITE_URL with a path (`https://host/photos/`) also needs a matching `httpRoute.matches` path.

More in [examples/](https://github.com/moechs/photoprism-helm/tree/main/examples).

## Security
- The default admin password is `photoprism`. Set `adminPassword` or `existingSecret`.
- With `database.password` the DSN is stored in the Helm release; prefer `database.existingSecret`.
- The official image starts as root. To drop privileges use the image's
  `PHOTOPRISM_UID` / `PHOTOPRISM_GID` settings and verify volume ownership.
- OIDC and other secrets: use `extraEnvFrom`.

## Values

| Key | Default | Description |
|---|---|---|
| `replicaCount` | `1` | 0 or 1 with SQLite |
| `image.repository` / `tag` / `digest` | `photoprism/photoprism` / appVersion / `""` | Image |
| `adminPassword`, `existingSecret` | `""` | Initial admin password |
| `config` | see values.yaml | PhotoPrism environment variables |
| `database.*` | sqlite | Driver, connection, `existingSecret` |
| `extraEnv`, `extraEnvFrom` | `[]` | Extra environment |
| `persistence.*` | PVCs | See above |
| `extraVolumes`, `extraVolumeMounts` | `[]` | Additional volumes |
| `service.*` | ClusterIP:80 | Service |
| `ingress.*` | disabled | `networking.k8s.io/v1` Ingress |
| `httpRoute.*` | disabled | HTTPRoute and HTTPS redirect |
| `gateway.*` | disabled | Optional Gateway |
| `resources` | 100m / 512Mi requests | Resources |
| `probes.*` | `/api/v1/status` | Startup, liveness, readiness |
| `serviceAccount.*` | created, no token | ServiceAccount |
| `securityContext`, `containerSecurityContext` | `{}` | Security contexts |
| `runtimeClassName`, `priorityClassName` | `""` | Scheduling / GPU runtime |
| `nodeSelector`, `tolerations`, `affinity`, `topologySpreadConstraints` | empty | Scheduling |
| `initContainers`, `sidecarContainers` | `[]` | Extra containers |
| `extraObjects` | `[]` | Extra manifests (templated) |

## Development

```bash
helm lint charts/photoprism --strict
helm unittest charts/photoprism
```
