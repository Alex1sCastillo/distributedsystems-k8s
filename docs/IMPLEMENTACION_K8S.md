# Documentación de la implementación: migración a Kubernetes

Sistemas Distribuidos, Universidad del Caribe. Equipo: Emiliano Burgos y Alexis Castillo.
Implementa [PLATFORM-MIGRATION-PLAN.md](https://github.com/tuxtter/distributedsystems/blob/main/PLATFORM-MIGRATION-PLAN.md)
sobre el sistema de tres capas de la Tarea #995.

- Cada punto del plan, el archivo que lo implementa y su evidencia: [PLAN-ESTADO.md](PLAN-ESTADO.md)
- Capturas, salidas y videos de la ejecución: [evidencias/](evidencias/README.md)
- Resultados de desempeño y resiliencia: [RESULTADOS_DESEMPENO.md](RESULTADOS_DESEMPENO.md)
- Arquitectura: [ARQUITECTURA_K8S.md](ARQUITECTURA_K8S.md). Operación: [runbooks/](runbooks/)

> Las secciones marcadas con **[EVIDENCIA]** se completan con capturas y salidas reales al ejecutar la guía.

## 1. Equipo, computadoras y nodos

| Nodo | Computadora física | Sistema | CPU / RAM | Red | Rol |
|---|---|---|---|---|---|
| k3s-vm1 | PC de Alexis (máquina virtual) | Ubuntu Server 24.04 | 4 vCPU / 10 GB | cable (puente a la LAN) | server K3s + etcd (`cluster-init`) |
| k3s-vm2 | PC de Alexis (máquina virtual) | Ubuntu Server 24.04 | 4 vCPU / 10 GB | cable (puente a la LAN) | server K3s + etcd |
| k3s-laptop | Laptop de Alexis (ThinkPad) | CachyOS | 16 GB físicos | Wi-Fi | server K3s + etcd; también máquina de control (OpenTofu, kubectl, flux) |

El cluster tiene **3 nodos server reales**, no k3d ni contenedores: cada nodo es un sistema operativo con su propia
IP en la red local, y los tres forman el quórum de etcd. Están repartidos en las **2 computadoras físicas** que usó
el equipo, conectadas por la red de la casa (la PC por cable y la laptop por Wi-Fi).

**Por qué no hay un nodo en la computadora de Emiliano.** Es una Mac con 8 GB de RAM en total. Cada nodo de este
cluster corre etcd y el plano de control, y una réplica de cada servicio de datos (Galera, MongoDB, Redis con
Sentinel y RabbitMQ), además de la observabilidad. A cada VM se le asignaron 10 GB, y en las pruebas cada nodo usó
[completar con `kubectl top nodes`, evidencia 13c]. Con 8 GB repartidos entre macOS y una máquina virtual Linux, el
nodo se quedaría sin memoria y arrastraría al resto del cluster.

**Por qué 3 servers y no 2.** Con 2 miembros de etcd el quórum también es 2, así que perder cualquiera detiene el
plano de control. Además, con 3 réplicas de cada base repartidas en 2 nodos, uno de ellos siempre tiene la mayoría
(2 de 3), y perderlo deja a esa base sin primario. Con 3 nodos hay una réplica de cada base por nodo y el sistema
tolera perder cualquier nodo (prueba `node-loss`, sección 13.3 de la guía).

**Limitación conocida.** k3s-vm1 y k3s-vm2 comparten la misma PC física: si se apaga la PC completa se pierden 2 de
3 nodos y el quórum. Se tolera la caída de la laptop o de una de las VM.

### Participación [EVIDENCIA]

| Integrante | Qué hizo |
|---|---|
| Alexis Castillo | [completar] |
| Emiliano Burgos | [completar] |

## 2. Decisiones por fase

| Fase | Qué se hizo | Desviación del plan y por qué |
|---|---|---|
| 0 | Imágenes multi-etapa sin root para API, web y worker, con versión exacta de la base (`node:22.23.5-alpine3.24`, `nginx:1.30.8-alpine-otel`) y sin `npm`/`npx`/`corepack` en la imagen final; `/healthz` y `/readyz`; configuración solo por variables de entorno; GHCR con etiquetas `sha-<commit>`, `main-<sha>-<fecha>` y semver. CI arranca cada imagen sin root y con el sistema de archivos de solo lectura antes de publicarla | Ninguna |
| 1 | OpenTofu (compatible con Terraform) con módulos `network`, `k3s-nodes`, `storage` y `flux-bootstrap`, y entornos `dev`/`prod`. Estado remoto con bloqueo en el backend `kubernetes` (Secret cifrado en etcd + Lease como candado) | Las VM se crean a mano (Hyper-V/VirtualBox no tienen proveedor estable); OpenTofu instala y configura K3s por SSH. El estado empieza local y se migra al cluster en cuanto este existe (no puede vivir en un cluster que aún no está creado) |
| 2 | Kustomize base + overlays; Traefik + MetalLB en lugar de HAProxy + Keepalived; requests/limits, probes con tiempos holgados para carga alta, HPA, PDB y reparto entre nodos; operadores de MariaDB (Galera + ProxySQL), MongoDB (MCK), Redis (Sentinel) y RabbitMQ; NetworkPolicies default-deny | El Community Operator de MongoDB fue reemplazado oficialmente por MongoDB Controllers for Kubernetes (MCK) |
| 3 | RabbitMQ de 3 nodos con colas quorum; worker; topología y esquemas versionados; reintentos con espera creciente y DLQ; idempotencia; invalidación de caché por evento y calentamiento con un solo consumidor | KEDA queda fuera (opcional en el plan); el worker escala por CPU con HPA y hay alertas de atraso y de cola sin consumidores |
| 4 | `ci.yml`, `release.yml` (SBOM, cosign keyless, provenance), `terraform.yml` (plan comentado y apply con aprobación, en un runner self-hosted), Dependabot agrupado. Acciones de terceros críticas fijadas por commit (Trivy) | No hay nube: no aplica OIDC hacia un proveedor cloud; GHCR usa el token efímero de Actions y cosign usa OIDC de GitHub |
| 5 | Flux con `dependsOn` (operadores, configuración, datos, colas, observabilidad, apps), automatización de imágenes, SOPS + age, notificaciones a GitHub, `prod` desde la rama `release` | `clusters/prod` está definido pero no se aplica (un solo juego de máquinas) |
| 6 | OpenTelemetry en navegador, Nginx (`ngx_otel_module`), API y worker (HTTP, MySQL, MongoDB, Redis, AMQP); colector agente (DaemonSet) + gateway; Grafana LGTM; dashboards RED, caché, Galera, RabbitMQ y nodos; SLO con alertas de burn rate; Nagios externo | Por memoria se usa `grafana/otel-lgtm` (monolítico), que trae Prometheus en lugar de Mimir |
| 7 | Pod Security `restricted` en la app, contenedores sin root y con FS de solo lectura, NetworkPolicies, usuarios de BD de mínimo privilegio, SOPS, TLS con cert-manager, auth básica y rate limit en Traefik, Trivy + cosign + Kyverno (Audit) + Dependabot, auditoría del API server, kube-bench; Wazuh | [completar: si Wazuh se instaló o quedó documentado por RAM] |
| 8 | Pruebas de desempeño (k6 y ApacheBench), resiliencia (sonda + fallas de pods, nodos y Chaos Mesh), respaldo/restauración, runbooks, corte gradual con pesos en Traefik | El corte por DNS se hace con pesos en Traefik, porque la LAN no tiene DNS propio |

## 3. Cómo se ejecuta

La guía paso a paso está en [GUIA_IMPLEMENTACION.md](GUIA_IMPLEMENTACION.md). Resumen:

```bash
cd infra/terraform/envs/dev
tofu init
tofu apply -target=module.network -target=module.k3s_nodes   # crea el cluster
tofu apply                                                   # almacenamiento + Flux
cp backend.tf backend-local.tf.example && cp backend-kubernetes.tf.example backend.tf
tofu init -migrate-state -force-copy                         # estado remoto con bloqueo
flux get kustomizations --watch                              # Flux aplica el resto desde Git
```

## 4. Evidencia de funcionamiento [EVIDENCIA]

El índice completo está en [evidencias/README.md](evidencias/README.md). Lo mínimo:

- `kubectl get nodes -o wide` con los 3 nodos Ready (06b).
- `flux get kustomizations` con todo en `True` (07a) y `kubectl get pods -A -o wide` con el reparto entre nodos (07c).
- La tienda en `https://tienda.lab` (08c) y una traza completa en Grafana (10c).
- El ciclo de CI/CD y GitOps: checks del Pull Request, commit automático de Flux y la versión nueva en la API (09a a 09c).
- Video de la pérdida de un nodo con la sonda corriendo (13-perdida-nodo).

## 5. Resultados

Ver [RESULTADOS_DESEMPENO.md](RESULTADOS_DESEMPENO.md).

## 6. Problemas encontrados y cómo se resolvieron [EVIDENCIA]

| Problema | Causa | Solución |
|---|---|---|
| | | |

## 7. Conclusiones

[completar después de las pruebas]
