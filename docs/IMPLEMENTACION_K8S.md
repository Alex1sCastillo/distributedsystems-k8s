# Documentación de la implementación: migración a Kubernetes

Sistemas Distribuidos, Universidad del Caribe. Equipo: Emiliano Burgos y Alexis Castillo.
Implementa [PLATFORM-MIGRATION-PLAN.md](https://github.com/tuxtter/distributedsystems/blob/main/PLATFORM-MIGRATION-PLAN.md) sobre el sistema de tres capas de la Tarea #995.
Repositorio: https://github.com/Alex1sCastillo/distributedsystems-k8s. Ejecución: 27 al 30 de noviembre de 2026.

- Versión en PDF con todas las capturas: [Documentacion_Implementacion_K8s.pdf](Documentacion_Implementacion_K8s.pdf)
- Cada punto del plan, el archivo que lo implementa, su estado y su evidencia: [PLAN-ESTADO.md](PLAN-ESTADO.md)
- Capturas (E01 a E25): [evidencias/](evidencias/README.md)
- Resultados de desempeño y resiliencia: [RESULTADOS_DESEMPENO.md](RESULTADOS_DESEMPENO.md)
- Arquitectura: [ARQUITECTURA_K8S.md](ARQUITECTURA_K8S.md). Operación: [runbooks/](runbooks/)

## 1. Resumen

Se migró el sistema de tres capas (web, API y bases de datos, antes en Docker Compose sobre un solo host) a un
cluster Kubernetes real de **3 nodos K3s en alta disponibilidad**, repartidos en las 2 computadoras del equipo. El
cluster lo crea OpenTofu, Flux despliega todo desde Git, GitHub Actions construye, escanea y firma las imágenes, y
el sistema incorpora MariaDB Galera con ProxySQL, MongoDB, Redis con Sentinel, RabbitMQ con un worker, Traefik con
MetalLB, observabilidad con OpenTelemetry y Grafana, y monitoreo externo con Nagios.

Qué se demostró con evidencia (ver [PLAN-ESTADO.md](PLAN-ESTADO.md) para el detalle de cada punto):

- 3 nodos en Ready y 20 comprobaciones de punta a punta correctas, 0 con falla (E04, E07).
- Flux informa en GitHub el estado de 11 Kustomizations y publica el commit de la imagen nueva (E03).
- Pruebas k6 de smoke, carga, estrés, pico, resistencia y caché. La carga de 10 minutos con 50 usuarios sostuvo 2,127 req/s con
  p95 de 55 ms y 0.02 % de fallas (E23, resultados/); la resistencia de 20 minutos, 1,804 req/s con 0.006 % de fallas. Rampa de
  ApacheBench de 10 a 400 concurrentes con 0 fallas en 20,000 peticiones (E24).
- 11 escenarios de falla con sonda continua (pods, primarios de las bases, drain y pérdida de un nodo): 8 con 100 % de disponibilidad
  y 3 entre 99.48 y 99.80 %. La caída más larga fue de unos 2 segundos. Además, con k3s-vm2 apagada, Nagios lo marcó CRITICAL en el mismo minuto y la tienda
  siguió respondiendo (E15 a E18).
- Lo que no se hizo o quedó parcial está en la sección 6 y en [PLAN-ESTADO.md](PLAN-ESTADO.md).

## 2. Equipo, computadoras y nodos

| Nodo | Computadora | Sistema | CPU / RAM | Red | Rol |
|---|---|---|---|---|---|
| k3s-vm1 | PC de Alexis (MOONFALL), máquina virtual en Hyper-V | Ubuntu 26.04.1 LTS, kernel 7.0.0-44 | 4 vCPU, 10 GB | Cable, 192.168.1.201 | Server K3s + etcd (cluster-init) |
| k3s-vm2 | PC de Alexis (MOONFALL), máquina virtual en Hyper-V | Ubuntu 26.04.1 LTS, kernel 7.0.0-44 | 4 vCPU, 10 GB | Cable, 192.168.1.202 | Server K3s + etcd |
| k3s-laptop | Laptop de Alexis (ThinkPad) | CachyOS, kernel 7.3.6 | 16 GB físicos | Wi-Fi, 192.168.1.90 | Server K3s + etcd; también máquina de control (OpenTofu, kubectl, flux) |

El cluster tiene **3 nodos server reales**, no k3d ni contenedores: cada nodo es un sistema operativo con su propia
IP en la red local, y los tres forman el quórum de etcd. Están repartidos en las **2 computadoras físicas** que usó
el equipo, conectadas por la red de la casa (la PC por cable y la laptop por Wi-Fi).

**Por qué no hay un nodo en la computadora de Emiliano.** Es una Mac con 8 GB de RAM en total. Cada nodo corre etcd,
el plano de control, una réplica de cada servicio de datos (Galera, MongoDB, Redis con Sentinel y RabbitMQ) y la
observabilidad. En las pruebas, la memoria de trabajo fue de unos 7 GiB en k3s-laptop, 4.5 a 4.8 GiB en k3s-vm1 y
3.7 GiB en k3s-vm2 (E12). Incluso el nodo más ligero ocupa casi la mitad de la memoria de la Mac, que además debe
correr macOS y una máquina virtual Linux.

**Por qué 3 servers y no 2.** Con 2 miembros de etcd el quórum también es 2, así que perder cualquiera detiene el plano
de control. Además, con 3 réplicas de cada base repartidas en 2 nodos, uno de ellos siempre tiene la mayoría (2 de 3) y
perderlo deja a esa base sin primario. Con 3 nodos hay una réplica de cada base por nodo y el sistema tolera perder
cualquiera (prueba de la sección 5.3).

**Limitación conocida.** k3s-vm1 y k3s-vm2 comparten la misma PC física: si se apaga la PC completa se pierden 2 de 3
nodos y el quórum. Se tolera la caída de la laptop o de una de las VM.

### Participación

| Integrante | Qué hizo |
|---|---|
| Alexis Castillo | Creó y operó el cluster (VM en Hyper-V, laptop, OpenTofu, Flux), ejecutó la implementación, las pruebas y la recuperación de Galera. |
| Emiliano Burgos | [completar: qué hizo] |

## 3. Decisiones por fase

| Fase | Qué se hizo | Desviación del plan y por qué |
|---|---|---|
| 0 | Imágenes multi-etapa sin root para API, web y worker, con versión exacta de la base y sin `npm`/`npx`/`corepack` en la imagen final; `/healthz` y `/readyz`; configuración solo por variables de entorno; GHCR con etiquetas `sha-<commit>` y `main-<sha>-<fecha>`. CI arranca cada imagen sin root y con el sistema de archivos de solo lectura antes de publicarla | El semver se genera al crear un tag y aún no hay ninguno |
| 1 | OpenTofu con módulos `network`, `k3s-nodes`, `storage` y `flux-bootstrap`, y entornos `dev`/`prod`. Estado remoto con bloqueo en el backend `kubernetes` (Secret + Lease) | Las VM se crean a mano en Hyper-V; OpenTofu instala y configura K3s por SSH. El estado empieza local y se migra al cluster cuando este existe |
| 2 | Kustomize base + overlays; Traefik + MetalLB en lugar de HAProxy + Keepalived; requests/limits, probes, HPA, PDB y reparto entre nodos; operadores de MariaDB (Galera + ProxySQL), MongoDB (MCK), Redis (Sentinel) y RabbitMQ; NetworkPolicies default-deny | El Community Operator de MongoDB fue reemplazado por MongoDB Controllers for Kubernetes (MCK) |
| 3 | RabbitMQ de 3 nodos con colas quorum; worker; topología y esquemas versionados; reintentos con espera creciente y DLQ; idempotencia; invalidación de caché por evento | KEDA queda fuera (opcional); el worker escala por CPU con HPA y hay alertas de atraso y de cola sin consumidores |
| 4 | `ci.yml`, `release.yml` (SBOM, cosign keyless, provenance), `terraform.yml`, Dependabot agrupado | No hay nube: no aplica OIDC hacia un proveedor cloud |
| 5 | Flux con `dependsOn`, automatización de imágenes, SOPS + age, notificaciones a GitHub; `prod` desde la rama `release` | `clusters/prod` está definido pero no se aplica (un solo juego de máquinas) |
| 6 | OpenTelemetry en navegador, Nginx, API y worker; colector agente (DaemonSet) + gateway; Grafana con Loki, Tempo y Prometheus; dashboards RED, caché, Galera, RabbitMQ y nodos; SLO con alertas de burn rate; Nagios externo | Por memoria se usa `grafana/otel-lgtm` (monolítico), que trae Prometheus en lugar de Mimir |
| 7 | Pod Security `restricted`, contenedores sin root, NetworkPolicies, usuarios de mínimo privilegio, SOPS, TLS con cert-manager, auth básica y rate limit en Traefik, Trivy + cosign + SBOM | Wazuh y kube-bench no se ejecutaron; Kyverno está definido pero suspendido por memoria |
| 8 | Pruebas k6 (smoke, carga, estrés, pico, resistencia, caché) y ApacheBench; 11 escenarios de falla con sonda continua (`perf/resilience.sh`); pérdida de un nodo con Nagios; respaldo; runbooks | Sin corte gradual ni Chaos Mesh (suspendido por memoria) |

## 4. Cómo se ejecuta

La guía paso a paso está en [GUIA_IMPLEMENTACION.md](GUIA_IMPLEMENTACION.md). Resumen:

```bash
cd infra/terraform/envs/dev
tofu init
tofu apply -target=module.network -target=module.k3s_nodes   # crea el cluster
tofu apply                                                   # almacenamiento + Flux
flux get kustomizations --watch                              # Flux aplica el resto desde Git
```

## 5. Resultados

Las salidas completas de cada corrida están en [evidencias/resultados/](evidencias/resultados/).

### 5.1 Cómo se comprobó que funciona

`perf/checks-k8s.sh` terminó con **20 comprobaciones correctas y 0 con falla** (E07): pods repartidos entre nodos,
la API de punta a punta con HTTPS, Galera con 3 nodos, ProxySQL (escrituras en `store-galera-0`, lecturas en las
otras dos), MongoDB con 3 miembros, Redis con Sentinel, RabbitMQ con 3 nodos y observabilidad.
`perf/reviews-async.sh` envió 150 reseñas en 16 s: no faltó ninguna en MongoDB y el reenvío con la misma clave no creó un duplicado.

### 5.2 Desempeño con k6

| Perfil | Usuarios virtuales | Duración aprox. | Peticiones | Req/s | p95 (ms) | p99 (ms) | Fallidas | Umbral p95 < 200 ms |
|---|---|---|---|---|---|---|---|---|
| smoke | 2 | 30 s | 6,034 | 201.07 | 13.60 | 44.97 | 0 (0.00 %) | Cumple |
| load | 50 | 10 min | 1,276,938 | 2,127.57 | 55.24 | 118.77 | 271 (0.02 %) | Cumple |
| stress | hasta 400 | 5.5 min | 829,820 | 2,514.57 | 221.95 | 464.31 | 57 (0.007 %) | No cumple |
| spike | 5 a 300 | 90 s | 149,743 | 1,663.66 | 212.16 | 349.58 | 0 (0.00 %) | No cumple |
| soak | 30 | 20 min | 2,164,740 | 1,803.77 | 32.23 | 76.44 | 133 (0.006 %) | Cumple |
| cache | 1 | 1 min | 177 | 2.94 | 9.54 | 11.33 | 0 (0.00 %) | Cumple |

En estrés y pico el p95 supera el umbral de 200 ms (222 y 212 ms), con 0.007 % y 0 % de peticiones fallidas. En la carga hubo 271 fallidas
y la petición más lenta llegó al tiempo máximo de 30 s; cumple el umbral de menos de 1 % de fallas, pero no se investigó la causa. Grafana (E23) mide p95
de 24 a 37 ms en la API, menor que el de k6, que probablemente incluye además la red, MetalLB y Traefik. Detalle y comparación con Compose en
[RESULTADOS_DESEMPENO.md](RESULTADOS_DESEMPENO.md).

### 5.3 Fallas provocadas (con sonda continua)

| Escenario | Qué se provocó | Peticiones | Fallidas | Disponibilidad | Caída más larga | p95 (s) |
|---|---|---|---|---|---|---|
| web-pod | Se borra un pod de store-web | 210 | 0 | 100.00 % | 0 s | 0.018 |
| api-pod | Se borra un pod de store-api | 206 | 1 | 99.51 % | ~1 s | 0.019 |
| traefik-pod | Se borra el pod de Traefik | 208 | 0 | 100.00 % | 0 s | 0.033 |
| proxysql-pod | Se borra un pod de ProxySQL | 211 | 0 | 100.00 % | 0 s | 0.015 |
| galera-primary | Se borra el pod de Galera que recibe las escrituras | 313 | 0 | 100.00 % | 0 s | 0.018 |
| mongo-primary | Se borra el primario de MongoDB | 316 | 0 | 100.00 % | 0 s | 0.015 |
| redis-master | Se borra el maestro de Redis (redis-replication-0) | 226 | 0 | 100.00 % | 0 s | 0.318 |
| rabbitmq-pod | Se borra rabbitmq-server-0 | 219 | 0 | 100.00 % | 0 s | 0.319 |
| worker-all | Se borran los pods del worker | 154 | 0 | 100.00 % | 0 s | 0.319 |
| node-drain | Drain de un nodo | 383 | 2 | 99.48 % | ~2 s | 0.323 |
| node-loss | Pérdida de un nodo | 499 | 1 | 99.80 % | ~1 s | 0.325 |

Los 11 escenarios mantuvieron el servicio; la peor caída fue de unos 2 segundos (drain de un nodo). La latencia de las sondas de Redis, RabbitMQ, workers, drain y pérdida de nodo es de unos 0.3 s en la mediana, contra 0.01 s en las otras. El resumen no dice por qué y no se investigó, así que no se comparan entre sí.

### 5.4 Pérdida de un nodo con Nagios (30/11/2026)

| Hora | Qué pasó | Evidencia |
|---|---|---|
| 02:05 | Nagios con todo en orden (13 OK y un aviso HTTP 401 esperado) | E14 |
| hasta 02:10 | k3s-vm2 apagada de golpe desde Hyper-V, sin drenar. Nagios registró el primer fallo de la API de k3s-vm2 a las 02:09:35 aproximadamente | E15 |
| 02:10 | Nagios confirma CRITICAL (Socket timeout, intento 2 de 2, 02:10:37). Los otros nodos y los chequeos de la tienda siguen en OK | E16 |
| 02:12 | k3s-vm2 encendida de nuevo (tiempo activo de 7 segundos en la captura) | E17 |
| 02:12 a 02:13 | Nagios vuelve a mostrar la API de k3s-vm2 en OK (desde las 02:11:55 aproximadamente) y sin ningún CRITICAL | E18 |

La VM estuvo apagada unos 2 minutos, el tiempo que tardó la persona en volver a encenderla; el cluster siguió
atendiendo con 2 de 3 nodos. Detalle y límites de la medición en [RESULTADOS_DESEMPENO.md](RESULTADOS_DESEMPENO.md).

## 6. Alcance: qué quedó hecho, parcial y pendiente

Hecho con evidencia: infraestructura como código y cluster HA, GitOps con Flux, CI/CD con SBOM, datos con operadores,
RabbitMQ con DLQ y reseñas asíncronas con idempotencia, observabilidad (dashboards, trazas, logs, alertas y SLO), Nagios externo,
TLS, las seis pruebas k6 y la rampa de ApacheBench, 11 escenarios de falla con sonda continua, respaldo de MongoDB y exportación de RabbitMQ.

Parcial: etiquetas semver, OIDC, promoción a `prod`, LGTM monolítico, verificación de firmas con Kyverno (suspendido), respaldo
(falta evidencia de la restauración de MariaDB) y Dependabot (6 PR sin fusionar).

No hecho: Wazuh, kube-bench, KEDA, corte gradual entre Compose y K3s. Chaos Mesh no se usó: las fallas se provocaron con `perf/resilience.sh`.

La tabla completa, punto por punto, está en [PLAN-ESTADO.md](PLAN-ESTADO.md).

## 7. Problemas encontrados y cómo se resolvieron

| Problema | Causa | Solución o estado |
|---|---|---|
| MariaDB Galera: los nodos 2 y 3 no terminaban de unirse (cluster en 1/3) | El operador arranca con probes de startup, liveness y readiness contra el agente (:5566). El startupProbe por defecto mataba al nodo que se une a los ~70 s, en plena transferencia de estado (SST). Con las probes más largas, el primer arranque de esos pods se quedó colgado en "Initializing database files". | Se rescribió galera.yaml con startupProbe de 90 intentos cada 10 s, liveness y readiness más holgados y la recuperación automática habilitada. El pod colgado se borró sin tocar su volumen, para que reiniciara saltándose la inicialización. Resultado: 3 de 3 Synced (E19). |
| kubectl apply sin namespace creó el MariaDB en default | El archivo galera.yaml no declara namespace; sin -n mariadb el recurso nació en default y el operador no encontraba el Secret mariadb-credentials. | Se borró el recurso de default y se aplicó con -n mariadb. |
| Flux revertía cada 10 minutos las correcciones manuales | Es el comportamiento correcto de GitOps (corrección de drift, prune: true). | Se suspendió la Kustomization platform-data mientras se intervenía, se hizo commit del cambio en Git y se reanudó con flux resume. Sirvió como demostración involuntaria de la corrección de drift. |
| El webhook del operador rechaza replicas: 1 con Galera | La validación del operador no acepta una sola réplica con Galera habilitado. Desactivar Galera para trabajar con un solo nodo habría roto ProxySQL, cuyos hostgroups usan variables wsrep. | Se descartó el plan de un solo nodo y se resolvió el arranque de los 3 nodos. |
| CI fallaba por un kustomize preinstalado en el runner | El runner de GitHub ya trae kustomize y el paso de instalación chocaba con él. | Commit "Fix CI: eliminar kustomize preinstalado en runner" y las ejecuciones siguientes en verde (E06). |
| Avisos 403 ACCESS_REFUSED de store-api hacia RabbitMQ | Aparecen en Loki como "amqp not available yet, retrying" (E11). La comprobación pasiva del exchange en application/src/publisher.js requiere permiso de configuración y el usuario store-api tiene configure: "^$" por mínimo privilegio. Es la causa que se identificó en el código; no se probó con una corrección. | Abierto. El POST de reseña sí responde 202 y llega a MongoDB en 1 s (E07). Corrección pendiente: dar el permiso al usuario en bootstrap-job.yaml o quitar la comprobación pasiva del publicador. |
| 6 de 7 pull requests de Dependabot fallan CI | Son actualizaciones de versiones de amqplib, redis, imágenes base y grupos de npm (E22). Solo el grupo de GitHub Actions pasa. | Abierto: no se fusionaron. Cada uno necesita revisión de compatibilidad antes de mezclarse. |
| Avisos de Pod Security al crear el Job de respaldo de MongoDB | El Job mongo-backup no declara allowPrivilegeEscalation, capabilities, runAsNonRoot ni seccompProfile (E25). El admission solo advierte, no bloquea. | Abierto: añadir el securityContext restricted al Job. |
| Memoria limitada | El cluster completo con observabilidad usa cerca de 7 GiB en la laptop, 4.5 a 4.8 GiB en k3s-vm1 y 3.7 GiB en k3s-vm2 (E12). | Kyverno (platform-security) y Chaos Mesh quedaron suspendidos; Wazuh no se instaló; Grafana usa la imagen monolítica otel-lgtm. |

## 8. Conclusiones

- Un cluster de 3 nodos reales en 2 computadoras tolera fallas: en 11 escenarios con sonda continua (pods, primarios de las bases,
  drain y pérdida de un nodo) la disponibilidad fue de 99.48 a 100 % y la caída más larga, de unos 2 segundos. Con k3s-vm2 apagada, Nagios la
  marcó CRITICAL en el mismo minuto (02:10) y los chequeos de la tienda siguieron en OK.
- Bajo carga, el cluster sostiene de 1.7 a 2.5 mil req/s según el perfil, con p95 de 32 a 222 ms. Con los mismos perfiles de usuarios, supera
  a Compose en carga (2,127 contra 1,288 req/s), en pico (p95 212 contra 810 ms) y en resistencia (0.006 % de fallas contra 10.03 % de 502).
  En el smoke tiene más latencia (13.6 contra 3 ms), probablemente por el salto extra de MetalLB, Traefik y la red entre nodos.
- GitOps funciona como cadena de entrega: el commit llega a Actions, GHCR guarda la imagen, el bot de Flux hace el
  commit de la imagen nueva y Flux informa su estado en GitHub (E03, E21). También corrige el drift: revirtió los
  cambios manuales durante la recuperación de Galera.
- Los operadores simplifican la operación, pero necesitan ajuste a la medida del hardware: Galera tardó más en arrancar
  de lo que permiten las probes por defecto, y fue la mayor fuente de problemas del proyecto.
- El mínimo privilegio tiene costo visible: los avisos de ACCESS_REFUSED de RabbitMQ (E11) y los de Pod Security del Job
  de respaldo (E25) son consecuencia de permisos estrictos que todavía faltan por ajustar.
- La memoria es el límite práctico: con 3 nodos y observabilidad completa se usan entre 3.7 y 7 GiB por nodo (E12), por
  eso Kyverno y Chaos Mesh quedaron suspendidos y Wazuh sin instalar.
- Los números de K3s y de Compose se midieron en hardware y red distintos (un host contra tres nodos, uno por Wi-Fi), así que la comparación
  es de orden de magnitud.
