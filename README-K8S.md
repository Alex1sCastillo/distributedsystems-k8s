# Migración a Kubernetes (PLATFORM-MIGRATION-PLAN.md)

Cluster K3s de 3 nodos server (etcd en HA) en las 2 computadoras del equipo: dos VM Ubuntu en la PC (por cable) y la
laptop con CachyOS (por Wi-Fi). OpenTofu crea el cluster, Flux despliega todo desde este repositorio, GitHub Actions
prueba, escanea, firma y publica las imágenes, y RabbitMQ, OpenTelemetry + Grafana y los controles de seguridad
completan el plan. Docker Compose sigue siendo el entorno de desarrollo local.

| Documento | Contenido |
|---|---|
| [docs/IMPLEMENTACION_K8S.md](docs/IMPLEMENTACION_K8S.md) | Documentación de la implementación: equipo y nodos, decisiones por fase, problemas y conclusiones |
| [docs/PLAN-ESTADO.md](docs/PLAN-ESTADO.md) | Cada punto del plan con el archivo que lo implementa y su evidencia |
| [docs/RESULTADOS_DESEMPENO.md](docs/RESULTADOS_DESEMPENO.md) | Resultados de desempeño y resiliencia: Compose contra K3s |
| [docs/evidencias/](docs/evidencias/README.md) | Capturas, salidas de terminal y videos de la ejecución |
| [docs/ARQUITECTURA_K8S.md](docs/ARQUITECTURA_K8S.md) | Diagrama y qué reemplaza a qué |
| [docs/runbooks/](docs/runbooks/) | Despliegue, rollback, pérdida de nodo, cola acumulada, incidente de seguridad |
| [docs/GUIA_IMPLEMENTACION.md](docs/GUIA_IMPLEMENTACION.md) | Guía paso a paso usada para construirlo |

| Fase del plan | Dónde está |
|---|---|
| 0. Prerrequisitos | `application/` (`/healthz`, `/readyz`, configuración 12-factor), `web/Dockerfile`, `worker/`, imágenes en GHCR |
| 1. IaC | `infra/terraform/` (módulos network, k3s-nodes, storage, flux-bootstrap; entornos dev y prod; estado remoto en el cluster) |
| 2. Workloads | `deploy/base`, `deploy/overlays/{dev,prod}`, `deploy/platform/{controllers*,configs,data}` |
| 3. Colas | `deploy/platform/queues`, `messaging/`, `worker/` |
| 4. CI/CD | `.github/workflows/{ci,release,terraform}.yml`, `.github/dependabot.yml` |
| 5. GitOps | `clusters/dev`, `clusters/prod`, `deploy/platform/image-automation`, `deploy/platform/notifications`, `.sops.yaml` |
| 6. Observabilidad | `deploy/platform/observability*`, `monitoring/nagios-external` |
| 7. Seguridad | Pod Security, NetworkPolicies, SOPS, usuarios mínimos, cert-manager, Traefik (auth + rate limit), `deploy/platform/security`, Wazuh (guía 12.6) |
| 8. Validación | `perf/` (k6, ApacheBench, sonda, resiliencia, Chaos Mesh), `ops/backup`, `ops/cutover`, `docs/runbooks` |
