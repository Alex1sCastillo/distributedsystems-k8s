# Evidencias de la ejecución

Capturas, salidas de terminal y videos de la implementación, en el orden de la guía. El nombre de cada archivo
empieza con el número de la parte de la guía y una letra (`06b-nodos.txt` = parte 6, segunda evidencia).

- Las salidas de terminal (`.txt`) se generaron con la función `ev`, que guarda el comando, la fecha, el equipo y
  la salida completa.
- Las salidas de las pruebas de desempeño y resiliencia están en [resultados/](resultados/) (copiadas de `perf/results/`).
- Los videos que pesan más de 50 MB están en [completar: enlace a Google Drive o YouTube] y no en el repositorio.

Entorno: 3 nodos K3s server (k3s-vm1 y k3s-vm2 en la PC por cable, k3s-laptop por Wi-Fi). Fechas de ejecución:
[completar].

| ID | Archivo | Qué muestra | Parte | Listo |
|---|---|---|---|---|
| 01a | `01a-red.txt` | IP, puerta de enlace y datos de red de la laptop | 1 | [ ] |
| 02a | `02a-herramientas.txt` | Versiones de OpenTofu, kubectl, flux, helm, sops, age, gh | 2 | [ ] |
| 03a | `03a-vms.png` | Las 2 VM en Hyper-V/VirtualBox con 4 CPU y 10 GB | 3 | [ ] |
| 04a | `04a-ssh-sudo.txt` | SSH con llave y sudo sin contraseña en los 3 nodos | 4 | [ ] |
| 04b | `04b-hora-latencia.txt` | Hora sincronizada y latencia cable/Wi-Fi entre nodos | 4 | [ ] |
| 05a | `05a-datos-repo.txt` | IPs de MetalLB/Traefik e imágenes de GHCR del repo | 5 | [ ] |
| 05b | `05b-secretos-cifrados.txt` | Secretos cifrados con SOPS (`ENC[AES256_GCM,...]`) | 5 | [ ] |
| 05c | `05c-repo-github.png` | Repositorio creado en GitHub | 5 | [ ] |
| 05d | `05d-actions.png` | Workflows `ci` y `release` en verde (y `05d-ci-jobs.png` con los jobs) | 5 | [ ] |
| 05f | `05f-paquetes.png` | Los 3 paquetes de GHCR en público | 5 | [ ] |
| 05e | `05e-imagenes-ghcr.txt` | Etiquetas publicadas de store-api, store-web y store-worker | 5 | [ ] |
| 06a | `06a-tofu-apply.png` | Final de `tofu apply` (Apply complete) | 6 | [ ] |
| 06b | `06b-nodos.txt` | 3 nodos Ready, roles control-plane/etcd, enlace wired/wifi | 6 | [ ] |
| 06c | `06c-flux-check.txt` | `flux check` y StorageClass `local-path-retain` | 6 | [ ] |
| 06d | `06d-commit-flux.png` | Commit de Flux en GitHub (`clusters/dev/flux-system`) | 6 | [ ] |
| 06e | `06e-estado-remoto.txt` | Estado de OpenTofu como Secret del cluster con Lease de bloqueo | 6 | [ ] |
| 07a | `07a-kustomizations.txt` | Todas las Kustomizations de Flux en `True` | 7 | [ ] |
| 07b | `07b-helmreleases.txt` | HelmReleases instalados | 7 | [ ] |
| 07c | `07c-pods-por-nodo.txt` | Todos los pods y en qué nodo corre cada uno | 7 | [ ] |
| 08a | `08a-traefik-vip.txt` | Traefik con la IP virtual de MetalLB | 8 | [ ] |
| 08b | `08b-tienda-http.png` | La tienda en `http://tienda.lab` | 8 | [ ] |
| 08c | `08c-tienda-https.png` | La tienda en `https://tienda.lab` con el certificado del laboratorio | 8 | [ ] |
| 08d | `08d-checks.txt` | `perf/checks-k8s.sh` con 0 fallas | 8 | [ ] |
| 09a | `09a-pr-checks.png` | Pull Request con todos los checks en verde | 9 | [ ] |
| 09b | `09b-commit-fluxcdbot.png` | Commit automático de Flux con la imagen nueva | 9 | [ ] |
| 09c | `09c-version-nueva.txt` | La API responde con la versión nueva | 9 | [ ] |
| 09 | `09-ciclo-gitops.mp4` | Video: merge del PR, release, Flux y la versión nueva | 9 | [ ] |
| 09d | `09d-drift.txt` | Flux revierte un cambio manual (réplicas) | 9 | [ ] |
| 09e | `09e-rollback.txt` | Rollback con `git revert` | 9 | [ ] |
| 09f | `09f-estado-flux-github.png` | Estados de Flux publicados en el commit de GitHub | 9 | [ ] |
| 10a | `10a-dashboard-red.png` | Dashboard RED con tráfico | 10 | [ ] |
| 10b | `10b-dashboard-datos.png` | Dashboard de datos y colas | 10 | [ ] |
| 10c | `10c-traza.png` | Traza completa navegador, Nginx, API y bases | 10 | [ ] |
| 10d | `10d-logs.png` | Logs de la API en Loki | 10 | [ ] |
| 10e | `10e-alertas.png` | Reglas de alerta y SLO | 10 | [ ] |
| 10f | `10f-nagios-ok.png` | Nagios externo con todo en OK | 10 | [ ] |
| 10g | `10g-nagios-critical.png` | Nagios detecta la VM2 apagada | 10 | [ ] |
| 10h | `10h-mttd.txt` | Horas anotadas: falla, detección y recuperación | 10 | [ ] |
| 11a | `11a-resenas-async.txt` (copia de `resultados/reviews-async-*.txt`) | 100 reseñas por la cola e idempotencia | 11 | [ ] |
| 11b | `11b-cola-atraso.txt` | Cola acumulada con workers en 0 y vaciado al volver | 11 | [ ] |
| 11c | `11c-grafana-cola.png` | Profundidad de la cola y alerta en Grafana | 11 | [ ] |
| 11d | `11d-dlq.png` | Mensaje inválido en `reviews.dlq` | 11 | [ ] |
| 11e | `11e-alerta-dlq.png` | Alerta de mensajes en la DLQ | 11 | [ ] |
| 11f | `11f-invalidacion.txt` | Cambio de precio e invalidación de caché por evento | 11 | [ ] |
| 12a | `12a-psa-netpol.txt` | Pod privilegiado rechazado y NetworkPolicies | 12 | [ ] |
| 12b | `12b-usuarios-bd.txt` | Usuarios de base de datos con mínimo privilegio | 12 | [ ] |
| 12c | `12c-auth-ratelimit-tls.txt` | 401/200, 429 por límite de peticiones y certificado TLS | 12 | [ ] |
| 12d | `12d-cosign.txt` | Firma de la imagen verificada con cosign | 12 | [ ] |
| 12e | `12e-sbom.png` | SBOM publicado en el workflow `release` | 12 | [ ] |
| 12f | `12f-dependabot.png` | Pull Requests de Dependabot | 12 | [ ] |
| 12g | `12g-auditoria.txt` | Log de auditoría del API server | 12 | [ ] |
| 12h | `12h-kube-bench.txt` | Resumen de kube-bench (CIS) | 12 | [ ] |
| 12i | `12i-wazuh.png` | Wazuh con los agentes activos (si se instaló) | 12 | [ ] |
| 13a | `resultados/k6-*.txt` | k6: smoke, carga, estrés, pico, caché y resistencia | 13 | [ ] |
| 13b | `13b-grafana-carga.png` | Dashboard RED durante la prueba de carga | 13 | [ ] |
| 13c | `13c-recursos.txt` | CPU y memoria de nodos y pods durante la carga | 13 | [ ] |
| 13d | `resultados/ab-ramp-*.txt` | Rampa con ApacheBench de 10 a 400 concurrentes | 13 | [ ] |
| 13e | `resultados/res-*.txt` | Cada falla: disponibilidad, caídas y caída más larga | 13 | [ ] |
| 13 | `13-perdida-nodo.mp4` | Video: se apaga la VM2 con la sonda corriendo y el servicio sigue | 13 | [ ] |
| 13f | `resultados/chaos-*-resumen.txt` | Experimentos de Chaos Mesh (sonda durante cada experimento) | 13 | [ ] |
| 13g | `13g-hpa.txt` | El HPA sube réplicas con la carga de CPU | 13 | [ ] |
| 13h | `13h-respaldo-restauracion.txt` | Respaldo y restauración de MariaDB y MongoDB | 13 | [ ] |
| 13i | `13i-corte-gradual.txt` | Corte gradual Compose a Kubernetes (opcional) | 13 | [ ] |
