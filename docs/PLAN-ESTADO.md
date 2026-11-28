# Estado del plan de migración

Cada punto de [PLATFORM-MIGRATION-PLAN.md](https://github.com/tuxtter/distributedsystems/blob/main/PLATFORM-MIGRATION-PLAN.md),
el archivo que lo implementa y la evidencia que lo demuestra (los ID están en [evidencias/](evidencias/README.md)).

Estado: **Hecho** · **Parcial** (hecho con alcance reducido; ver nota) · **Opcional, no hecho** · **No aplica**.

## Fase 0. Prerrequisitos

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| Imágenes versionadas, sin root y mínimas para web y API; `/healthz` y `/readyz` | Hecho | `application/Dockerfile`, `web/Dockerfile`, `worker/Dockerfile`, `application/src/server.js` | 05d, 08d |
| Configuración 12-factor (solo variables de entorno) | Hecho | `application/src/config.js`, `deploy/base/configmap.yaml` | 07c |
| Registro (GHCR) y etiquetas `sha-<commit>` + semver | Hecho | `.github/workflows/release.yml` | 05e |

## Fase 1. IaC con Terraform (OpenTofu)

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| `infra/terraform/` con módulos `network`, `k3s-nodes`, `flux-bootstrap`, `storage` | Hecho | `infra/terraform/modules/` | 06a |
| 3 nodos server con K3s y etcd embebido en HA | Hecho | `modules/k3s-nodes`, `envs/dev/terraform.tfvars.example` | 06b, 13 (video) |
| Estado remoto con bloqueo; `dev` y `prod` separados | Hecho | `envs/dev/backend-kubernetes.tf.example` (Secret + Lease en el cluster), `envs/dev`, `envs/prod` | 06e |
| Bootstrap de Flux con el provider `flux` | Hecho | `modules/flux-bootstrap` | 06c, 06d |
| `fmt`, `validate`, `tflint` y `checkov` en CI | Hecho | `.github/workflows/ci.yml` (job `iac`) | 09a |
| Alternativa local `minikube --nodes 3` | No aplica | Se usó el cluster real de 3 nodos | |

## Fase 2. Workloads en Kubernetes

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| Kustomize base + overlays `dev`/`prod`: web, API, worker, ConfigMaps, Services, Ingress | Hecho | `deploy/base`, `deploy/overlays` | 07c |
| HAProxy + Keepalived reemplazados por Service/Ingress (Traefik) + MetalLB | Hecho | `deploy/base/ingress.yaml`, `deploy/platform/configs/` | 08a, 13e (`traefik-pod`) |
| Requests/limits, probes, HPA, PDB, topology spread | Hecho | `deploy/base/*.yaml`, `deploy/base/autoscaling.yaml` | 13g |
| Datos con operadores: MariaDB Galera + ProxySQL, MongoDB replica set, Redis Sentinel, RabbitMQ | Hecho | `deploy/platform/controllers/`, `deploy/platform/data/`, `deploy/platform/queues/` | 07b, 07c |
| NetworkPolicies default-deny con permisos explícitos por capa | Hecho | `deploy/base/networkpolicies.yaml`, `deploy/platform/*/networkpolicies.yaml` | 12a |

## Fase 3. Colas

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| RabbitMQ de 3 réplicas, colas quorum, volúmenes persistentes | Hecho | `deploy/platform/queues/rabbitmq.yaml` | 07c, 13e (`rabbitmq-pod`) |
| Servicio `worker/` y publicador en la API | Hecho | `worker/`, `application/src/publisher.js` | 11a |
| Exchanges, colas, DLQ y esquemas en Git | Hecho | `messaging/topology.json`, `messaging/schemas/`, `deploy/platform/queues/bootstrap-job.yaml` | 11d |
| Alertas de profundidad, consumer lag y DLQ | Hecho | `deploy/platform/observability-configs/alert-rules.yaml` | 11c, 11e |
| Autoescalado de workers por cola (KEDA) | Opcional, no hecho | El worker escala por CPU (`deploy/base/autoscaling.yaml`) | |
| Caso 1: reseñas asíncronas con idempotencia, reintentos con espera y DLQ | Hecho | `application/src/reviews.js`, `worker/src/handlers.js` | 11a, 11d |
| Caso 2: invalidación de caché con `catalog.changed` | Hecho | `application/src/server.js`, `worker/index.js` | 11f |
| Caso 3: calentamiento de caché y protección contra estampida con `catalog.refresh` | Hecho | `application/src/cache.js` (candado en Redis + cola de un solo consumidor) | 11f |

## Fase 4. CI/CD con GitHub Actions

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| `ci.yml`: lint, pruebas, imágenes, Trivy, `terraform validate`, kubeconform | Hecho | `.github/workflows/ci.yml` | 09a |
| `release.yml`: GHCR, cosign, SBOM y actualización de la etiqueta en Git (Flux image automation) | Hecho | `.github/workflows/release.yml`, `deploy/platform/image-automation/` | 09b, 12d, 12e |
| OIDC, sin credenciales de larga duración donde se pueda | Parcial | GHCR con el token efímero de Actions y cosign keyless (OIDC). El token de Flux es un PAT de 30 días guardado fuera del repo | 12d |
| `terraform plan` comentado en PRs; `apply` solo desde `main` con aprobación | Hecho | `.github/workflows/terraform.yml` (runner self-hosted en la laptop, entorno `production`) | 09g |
| Jenkins | No aplica | Fuera de alcance según el plan | |

## Fase 5. GitOps con FluxCD

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| Bootstrap: `clusters/<env>/` con `GitRepository` y `Kustomization` | Hecho | `clusters/dev`, `clusters/prod` | 06d, 07a |
| Promoción: `dev` sigue `main`, `prod` sigue la rama `release` | Parcial | `clusters/prod/apps.yaml`; `prod` está definido pero no se aplica (un solo cluster) | |
| Image automation: `ImageRepository`, `ImagePolicy`, `ImageUpdateAutomation` | Hecho | `deploy/platform/image-automation/` | 09b |
| `dependsOn`: operadores, datos, colas, apps, observabilidad | Hecho | `clusters/dev/platform.yaml`, `clusters/dev/apps.yaml` | 07a |
| Corrección de drift y rollback con `git revert` | Hecho | `prune: true` en Flux, `docs/runbooks/rollback.md` | 09d, 09e |
| Secretos con SOPS (age) | Hecho | `.sops.yaml`, `scripts/generate-secrets.sh` | 05b |
| Notificaciones `Provider`/`Alert` al estado de commits de GitHub | Hecho | `deploy/platform/notifications/` | 09f |

## Fase 6. Observabilidad (OpenTelemetry + LGTM)

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| Stack LGTM gestionado por Flux; OTel Collector como gateway | Parcial | `deploy/platform/observability/` (`grafana/otel-lgtm`: Loki, Tempo y Grafana, con Prometheus en lugar de Mimir por memoria) | 10a |
| API con auto-instrumentación (HTTP, Redis, MySQL, MongoDB, AMQP) y contexto por RabbitMQ | Hecho | `application/`, `worker/` (`NODE_OPTIONS` en `deploy/base/configmap.yaml`) | 10c |
| Nginx con `ngx_otel_module` | Hecho | `web/k8s/nginx.conf`, `web/Dockerfile` | 10c |
| Navegador con `@opentelemetry/sdk-trace-web` en lugar de las cabeceras propias | Hecho | `web/src/otel.js`, `web/src/main.js` | 10c |
| Collector agente (DaemonSet) + gateway (Deployment) con `k8sattributes` | Hecho | `collector-agent.yaml`, `collector-gateway.yaml` | 10d |
| Dashboards: RED, cache hit rate, Galera, RabbitMQ, saturación de nodos y pods | Hecho | `deploy/platform/observability-configs/dashboards/` | 10a, 10b |
| SLO y alertas de burn rate | Hecho | `deploy/platform/observability-configs/alert-rules.yaml` | 10e |
| Nagios externo de caja negra (HTTP, TLS, API de Kubernetes) | Hecho | `monitoring/nagios-external/` | 10f, 10g, 10h |

## Fase 7. Seguridad

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| Wazuh (manager, indexer, dashboard) y agentes en cada nodo | [completar: Hecho / Opcional, no hecho por RAM] | Guía 12.6 (`wazuh-kubernetes` v4.14.10; agentes como paquete en las VM) | 12i |
| FIM, vulnerabilidades, rootcheck y logs de auditoría de K3s | [completar] | Configuración por defecto de Wazuh + `audit.log` de K3s (`modules/k3s-nodes/templates/audit-policy.yaml`) | 12g, 12i |
| Alertas de Wazuh hacia Grafana/Slack | Opcional, no hecho | | |
| PSA `restricted`, sin root, FS de solo lectura, RBAC mínimo, kube-bench | Hecho | `deploy/base/namespace.yaml`, `deploy/base/*.yaml`, guía 12.5 | 12a, 12h |
| TLS con cert-manager en el Ingress; mTLS (opcional) | Hecho (TLS); mTLS opcional, no hecho | `deploy/platform/configs/cluster-issuers.yaml`, `deploy/base/ingress.yaml` | 08c, 12c |
| Usuarios de MongoDB, Redis y MariaDB con mínimo privilegio; secretos con SOPS | Hecho | `deploy/platform/data/mariadb/users.yaml`, `deploy/platform/data/mongodb/replicaset.yaml`, `scripts/generate-secrets.sh` | 12b, 05b |
| Autenticación de la API y rate limiting en el Ingress | Hecho | `deploy/base/ingress.yaml` (Middlewares basicAuth y rateLimit) | 12c |
| Cadena de suministro: Trivy en CI, firma cosign verificada con Kyverno, Dependabot | Hecho (Kyverno en modo Audit, opcional por RAM) | `ci.yml`, `release.yml`, `deploy/platform/security/`, `.github/dependabot.yml` | 12d, 12f |

## Fase 8. Corte y validación

| Punto del plan | Estado | Dónde | Evidencia |
|---|---|---|---|
| Compose y K3s en paralelo; corte gradual por pesos | [completar: Hecho / Opcional, no hecho] | `ops/cutover/weighted-routing.yaml` (pesos en Traefik) | 13i |
| Escenarios de resilience-lab en Kubernetes (pods y nodos, Chaos Mesh) y verificación de SLO | Hecho | `perf/resilience.sh`, `perf/chaos/`, `perf/probe.sh` | 13e, 13f, 13 (video) |
| Respaldo y restauración de MariaDB, MongoDB y definiciones de RabbitMQ | Hecho | `ops/backup/` | 13h |
| Runbooks: despliegue, rollback, pérdida de nodo, cola acumulada, incidente de seguridad | Hecho | `docs/runbooks/` | |
| HAProxy/Keepalived fuera del camino de producción | Hecho | El camino en K3s es MetalLB, Traefik, Services; Compose queda solo para desarrollo | 08a |
