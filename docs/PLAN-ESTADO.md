# Estado del plan de migración

Cada punto de [PLATFORM-MIGRATION-PLAN.md](https://github.com/tuxtter/distributedsystems/blob/main/PLATFORM-MIGRATION-PLAN.md), el archivo que lo implementa, su estado y la evidencia que lo
demuestra (E01 a E25, ver [evidencias/](evidencias/README.md)).

Estados:

- **Hecho**: está en el repositorio y hay evidencia de que se ejecutó.
- **Implementado, sin captura**: está en el repositorio y se despliega, pero esta entrega no incluye una captura que lo demuestre.
- **Parcial**: se hizo con alcance reducido (ver la nota).
- **No hecho**: opcional o fuera de lo que se alcanzó a hacer.
- **No aplica**: el plan lo permite sustituir y se usó otra alternativa.


## Fase 0. Prerrequisitos

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| Imágenes versionadas, sin root y mínimas; /healthz y /readyz | Hecho | application/Dockerfile, web/Dockerfile, worker/Dockerfile, application/src/server.js | E21, E07 |  |
| Configuración 12-factor (solo variables de entorno) | Hecho | application/src/config.js, deploy/base/configmap.yaml | E08 |  |
| Registro GHCR y etiquetas sha-<commit> + semver | Parcial | .github/workflows/release.yml | E21, E03 | Las etiquetas sha y main-<sha>-<fecha> se publican. El semver está configurado pero el repositorio aún no tiene ningún tag (0 tags), así que no se ha ejercitado. |

## Fase 1. IaC (OpenTofu)

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| Módulos network, k3s-nodes, storage y flux-bootstrap | Hecho | infra/terraform/modules/ | E04 |  |
| 3 nodos server con K3s y etcd embebido en HA | Hecho | modules/k3s-nodes | E04, E15 a E18 | Los 3 nodos en Ready; la prueba de pérdida de un nodo está en E15 a E18. |
| Estado remoto con bloqueo; entornos dev y prod separados | Implementado, sin captura | envs/dev/backend-kubernetes.tf.example (Secret + Lease en el cluster) | E03 | El commit "OpenTofu: estado remoto con bloqueo en el cluster" está en el repositorio (E03); no hay salida de terminal del Secret y el Lease. |
| Bootstrap de Flux con el provider flux | Hecho | modules/flux-bootstrap | E03, E04 |  |
| fmt, validate, tflint y checkov en CI | Hecho | .github/workflows/ci.yml (job iac) | E06 |  |
| Alternativa local minikube --nodes 3 | No aplica |  |  | Se usó el cluster real de 3 nodos. |

## Fase 2. Workloads

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| Kustomize base + overlays dev/prod (web, API, worker, ConfigMaps, Services, Ingress) | Hecho | deploy/base, deploy/overlays | E03, E08 |  |
| HAProxy + Keepalived reemplazados por Traefik + MetalLB | Hecho | deploy/base/ingress.yaml, deploy/platform/configs/ | E01, E07 | La tienda responde en https://tienda.lab detrás de la IP virtual. |
| Requests/limits, probes, HPA, PDB y reparto entre nodos | Implementado, sin captura | deploy/base/*.yaml, deploy/base/autoscaling.yaml | E08 | El reparto de pods entre los 3 nodos se ve en E08; no hay captura del HPA ni de los PDB. |
| Datos con operadores: MariaDB Galera + ProxySQL, MongoDB, Redis Sentinel, RabbitMQ | Hecho | deploy/platform/controllers/, deploy/platform/data/, deploy/platform/queues/ | E07, E08, E19 | Galera con 3 nodos Synced, MongoDB con 3 miembros, Redis con Sentinel, RabbitMQ con 3 nodos. |
| NetworkPolicies default-deny con permisos explícitos | Implementado, sin captura | deploy/base/networkpolicies.yaml, deploy/platform/*/networkpolicies.yaml |  | Aplicadas por Flux; no hay captura de una prueba que las demuestre. |

## Fase 3. Colas

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| RabbitMQ de 3 réplicas, colas quorum, volúmenes persistentes | Hecho | deploy/platform/queues/rabbitmq.yaml | E20, E07 |  |
| Servicio worker y publicador en la API | Hecho | worker/, application/src/publisher.js | E07, E08 | Una reseña enviada por POST responde 202 y queda guardada en MongoDB en 1 s (E07). |
| Exchanges, colas, DLQ y esquemas versionados en Git | Hecho | messaging/topology.json, messaging/schemas/, deploy/platform/queues/bootstrap-job.yaml | E20 | La DLQ reviews.dlq recibió el mensaje inválido de la prueba. |
| Alertas de profundidad, consumer lag y DLQ | Hecho | deploy/platform/observability-configs/alert-rules.yaml | E13, E19 |  |
| Autoescalado de workers por cola (KEDA) | No hecho |  |  | Opcional en el plan. El worker escala por CPU con HPA. |
| Caso 1: reseñas asíncronas con idempotencia, reintentos con espera y DLQ | Hecho | application/src/reviews.js, worker/src/handlers.js | E07, E20, resultados/reviews-async-*.txt | 150 reseñas enviadas en 16 s y 0 faltantes en MongoDB; el reenvío con la misma clave no duplica (idempotencia). Los reintentos con espera no tienen captura propia. |
| Caso 2: invalidación de caché con catalog.changed | Implementado, sin captura | application/src/server.js, worker/index.js |  | Sin captura. Ver el hallazgo de ACCESS_REFUSED en la sección de problemas. |
| Caso 3: calentamiento de caché y protección contra estampida con catalog.refresh | Implementado, sin captura | application/src/cache.js | E23 | La tasa de aciertos de caché llega a 100 % bajo carga (E23); no hay captura del evento catalog.refresh. |

## Fase 4. CI/CD

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| ci.yml: lint, pruebas, imágenes, Trivy, validate, kubeconform | Hecho | .github/workflows/ci.yml | E06 |  |
| release.yml: GHCR, cosign, SBOM y actualización de la etiqueta en Git | Hecho | .github/workflows/release.yml, deploy/platform/image-automation/ | E21, E03 | Imágenes y SBOM en E21; el commit automático de Flux ("deploy(dev): actualiza imagen") en E03. |
| OIDC, sin credenciales de larga duración donde se pueda | Parcial | release.yml | E21 | GHCR con el token efímero de Actions y cosign keyless (OIDC de GitHub). El token de Flux es un PAT de 30 días guardado fuera del repositorio. |
| terraform plan comentado en PR y apply con aprobación | Implementado, sin captura | .github/workflows/terraform.yml |  | Definido para un runner self-hosted; no hay ejecuciones en la lista de E06. |
| Dependabot agrupado | Parcial | .github/dependabot.yml | E05, E22 | Funciona y abre PR, pero 6 de los 7 PR abiertos fallan CI y no se fusionaron (ver problemas). |
| Jenkins | No aplica |  |  | Fuera de alcance según el plan. |

## Fase 5. GitOps

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| Bootstrap de Flux: GitRepository y Kustomization por entorno | Hecho | clusters/dev, clusters/prod | E03 |  |
| Promoción: dev sigue main, prod sigue la rama release | Parcial | clusters/prod/apps.yaml |  | prod está definido pero no se aplica: hay un solo juego de máquinas. |
| Image automation: ImageRepository, ImagePolicy, ImageUpdateAutomation | Hecho | deploy/platform/image-automation/ | E03 | El bot fluxcdbot hace el commit con la imagen nueva. |
| dependsOn: operadores, configuración, datos, colas, observabilidad, apps | Hecho | clusters/dev/platform.yaml, clusters/dev/apps.yaml | E03 | Las Kustomizations aparecen separadas y en verde. |
| Corrección de drift y rollback con git revert | Implementado, sin captura | prune: true en Flux, docs/runbooks/rollback.md |  | El drift se observó en la práctica (Flux revirtió cambios manuales cada 10 minutos durante la recuperación de Galera); no hay captura ni prueba de rollback. |
| Secretos con SOPS (age) | Implementado, sin captura | .sops.yaml, scripts/generate-secrets.sh |  | Los secretos del repositorio van cifrados; no hay captura de los archivos cifrados. |
| Notificaciones al estado de commits de GitHub | Hecho | deploy/platform/notifications/ | E03 | 11 checks de Flux en el commit. |

## Fase 6. Observabilidad

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| Stack LGTM gestionado por Flux; OTel Collector como gateway | Parcial | deploy/platform/observability/ | E02, E10, E11 | Se usa grafana/otel-lgtm (monolítico): Loki, Tempo y Grafana, con Prometheus en lugar de Mimir, por memoria. |
| API con auto-instrumentación (HTTP, Redis, MySQL, MongoDB, AMQP) | Hecho | application/, worker/ | E10 | En E10 se ven spans de HTTP y Redis; la tabla de trazas de la tienda (E01) muestra el nodo web y el nodo API de cada petición. |
| Nginx con ngx_otel_module y navegador con sdk-trace-web | Implementado, sin captura | web/k8s/nginx.conf, web/src/otel.js | E01 | No hay captura de una traza completa navegador, Nginx, API y bases. |
| Collector agente (DaemonSet) y gateway con k8sattributes | Hecho | collector-agent.yaml, collector-gateway.yaml | E11, E12 | Logs por pod (E11) y métricas por nodo y pod (E12). |
| Dashboards: RED, caché, Galera, RabbitMQ, nodos y pods | Hecho | deploy/platform/observability-configs/dashboards/ | E09, E12, E19, E23 |  |
| SLO y alertas de burn rate | Hecho | deploy/platform/observability-configs/alert-rules.yaml | E13, E09 | SLO p95 < 200 ms; el SLO medido fue 9.39 ms en reposo y 23.8 ms bajo carga. |
| Nagios externo de caja negra (HTTP, TLS, API de Kubernetes) | Hecho | monitoring/nagios-external/ | E14, E16, E18 | Detectó la caída de k3s-vm2 y su recuperación. |

## Fase 7. Seguridad

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| Wazuh (manager, indexer, dashboard) y agentes | No hecho |  |  | Se dejó por memoria; no se instaló ni hay evidencia. |
| Pod Security restricted, sin root, FS de solo lectura, RBAC mínimo | Implementado, sin captura | deploy/base/namespace.yaml, deploy/base/*.yaml | E25 | Pod Security está activo: E25 muestra los avisos del admission al crear el Job de respaldo. No hay captura del rechazo de un pod privilegiado. |
| kube-bench | No hecho |  |  | Sin evidencia. |
| TLS con cert-manager en el Ingress | Hecho | deploy/platform/configs/cluster-issuers.yaml, deploy/base/ingress.yaml | E01, E02 | Certificado de la autoridad del laboratorio. |
| Usuarios de BD y RabbitMQ con mínimo privilegio; secretos con SOPS | Hecho | deploy/platform/data/mariadb/users.yaml, deploy/platform/queues/bootstrap-job.yaml | E07, E11 | El usuario store-api de RabbitMQ no tiene permiso de configuración y eso genera avisos ACCESS_REFUSED (E11). |
| Autenticación de la API y rate limiting en el Ingress | Implementado, sin captura | deploy/base/ingress.yaml (Middlewares basicAuth y rateLimit) | E14 | E14 muestra el HTTP 401 esperado de una ruta protegida. |
| Trivy en CI, SBOM y firma cosign | Hecho | .github/workflows/ci.yml, release.yml | E06, E21 |  |
| Verificación de firmas con Kyverno | Parcial | deploy/platform/security/ |  | Definido, pero la Kustomization platform-security está suspendida por memoria; el cluster no verifica firmas. |

## Fase 8. Corte y validación

| Punto del plan | Estado | Dónde | Evidencia | Nota |
|---|---|---|---|---|
| Compose y K3s en paralelo; corte gradual por pesos | No hecho | ops/cutover/weighted-routing.yaml |  | Definido en el repositorio, no se ejecutó. |
| Pruebas de desempeño | Hecho | perf/run-k6.sh, perf/run-ab-ramp.sh | E23, E24, resultados/k6-*.txt | k6 smoke, carga, estrés, pico, resistencia y caché, más la rampa con ApacheBench. En estrés y pico el p95 (222 y 212 ms) pasa el umbral de 200 ms; el resto cumple. |
| Resiliencia: fallas de pods y de nodos (Chaos Mesh es opcional) | Hecho | perf/resilience.sh, perf/probe.sh | E15 a E18, resultados/res-* | 11 escenarios con sonda continua: web, API, Traefik, ProxySQL, primario de Galera, primario de MongoDB, maestro de Redis, nodo de RabbitMQ, workers, drain de un nodo y pérdida de un nodo. 8 con 100 % de disponibilidad y 3 entre 99.48 y 99.80 %. Chaos Mesh no se usó (suspendido por memoria). |
| Respaldo y restauración de MariaDB, MongoDB y RabbitMQ | Parcial | ops/backup/ | E25 | Respaldo de MongoDB y exportación de RabbitMQ demostrados. Falta la captura de la restauración (el conteo de MariaDB debe volver de 11 a 12). |
| Runbooks: despliegue, rollback, pérdida de nodo, cola acumulada, incidente de seguridad | Hecho | docs/runbooks/ |  |  |
| HAProxy y Keepalived fuera del camino de producción | Hecho | deploy/base/ingress.yaml | E01 | El camino en K3s es MetalLB, Traefik y Services. |

## Conteo

| Estado | Puntos |
|---|---|
| Hecho | 32 |
| Implementado, sin captura | 11 |
| Parcial | 7 |
| No hecho | 4 |
| No aplica | 2 |

Total: 56 puntos.
