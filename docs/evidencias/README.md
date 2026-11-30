# Evidencias de la ejecución

Capturas de pantalla de la implementación, numeradas de E01 a E25. Cada una se explica con más detalle en
[Documentacion_Implementacion_K8s.pdf](../Documentacion_Implementacion_K8s.pdf) (anexo). Entorno: 3 nodos K3s server
(k3s-vm1 y k3s-vm2 en la PC por cable, k3s-laptop por Wi-Fi). Fechas de ejecución: 27 al 30 de noviembre de 2026.

Además de estas capturas, esta carpeta puede contener salidas de terminal (archivos `.txt` guardados con la función
`ev` de la guía) y la carpeta `resultados/` con las salidas completas de las pruebas, copiadas de `perf/results/`.

**Video de demostración (7 minutos):** [ENLACE_VIDEO]

| ID | Archivo | Qué muestra |
|---|---|---|
| E01 | [E01-tienda-lab.jpg](E01-tienda-lab.jpg) | La tienda en https://tienda.lab |
| E02 | [E02-grafana-login.jpg](E02-grafana-login.jpg) | Grafana en https://grafana.lab |
| E03 | [E03-flux-estado-en-github.jpg](E03-flux-estado-en-github.jpg) | Flux informa su estado en GitHub |
| E04 | [E04-tofu-apply-y-nodos.jpg](E04-tofu-apply-y-nodos.jpg) | OpenTofu crea el cluster y los 3 nodos quedan Ready |
| E05 | [E05-actions-dependabot.jpg](E05-actions-dependabot.jpg) | GitHub Actions: primeras ejecuciones |
| E06 | [E06-actions-workflows.jpg](E06-actions-workflows.jpg) | GitHub Actions: workflows |
| E07 | [E07-checks-k8s.jpg](E07-checks-k8s.jpg) | Verificación automática del cluster (perf/checks-k8s.sh) |
| E08 | [E08-pods-por-nodo.jpg](E08-pods-por-nodo.jpg) | Pods por nodo |
| E09 | [E09-grafana-red.jpg](E09-grafana-red.jpg) | Dashboard Tienda - Servicios (RED), tráfico normal |
| E10 | [E10-tempo-trazas.jpg](E10-tempo-trazas.jpg) | Trazas distribuidas en Tempo |
| E11 | [E11-loki-logs.jpg](E11-loki-logs.jpg) | Logs en Loki |
| E12 | [E12-grafana-nodos-pods.jpg](E12-grafana-nodos-pods.jpg) | Dashboard Tienda - Nodos y pods |
| E13 | [E13-alertas.jpg](E13-alertas.jpg) | Reglas de alerta provisionadas |
| E14 | [E14-nagios-ok.jpg](E14-nagios-ok.jpg) | Nagios externo: todo en orden (02:05) |
| E15 | [E15-hyperv-vm2-apagada.jpg](E15-hyperv-vm2-apagada.jpg) | Prueba de pérdida de un nodo: k3s-vm2 apagada (02:10) |
| E16 | [E16-nagios-critico.jpg](E16-nagios-critico.jpg) | Nagios detecta la caída (02:10) |
| E17 | [E17-hyperv-vm2-encendida.jpg](E17-hyperv-vm2-encendida.jpg) | k3s-vm2 encendida de nuevo (02:12) |
| E18 | [E18-nagios-recuperado.jpg](E18-nagios-recuperado.jpg) | Nagios: de vuelta a la normalidad (02:13) |
| E19 | [E19-grafana-datos-colas.jpg](E19-grafana-datos-colas.jpg) | Dashboard Tienda - Datos y colas |
| E20 | [E20-rabbitmq-dlq.jpg](E20-rabbitmq-dlq.jpg) | RabbitMQ: cola reviews.dlq |
| E21 | [E21-release-sbom.jpg](E21-release-sbom.jpg) | Workflow release: imágenes y SBOM |
| E22 | [E22-prs-dependabot.jpg](E22-prs-dependabot.jpg) | Pull requests de Dependabot |
| E23 | [E23-grafana-carga.jpg](E23-grafana-carga.jpg) | Prueba de carga de 10 minutos (Grafana) |
| E24 | [E24-ab-rampa.jpg](E24-ab-rampa.jpg) | Rampa de concurrencia con ApacheBench (perf/run-ab-ramp.sh) |
| E25 | [E25-respaldo.jpg](E25-respaldo.jpg) | Respaldo de MongoDB y RabbitMQ; borrado para la prueba de restauración (04:45) |

## Detalle

### E01. La tienda en https://tienda.lab

![E01](E01-tienda-lab.jpg)

Responde detrás de la IP virtual y Traefik. La página la sirvió el pod store-web-55d99487fc-vj49b y muestra el explorador de la API, el formulario de reseñas asíncronas (RabbitMQ), la tabla de trazas distribuidas (nodo web y nodo API de cada petición), los diez productos más baratos y las reseñas.

### E02. Grafana en https://grafana.lab

![E02](E02-grafana-login.jpg)

Grafana v13.3.0 publicado por Traefik con certificado de la autoridad del laboratorio (cert-manager).

### E03. Flux informa su estado en GitHub

![E03](E03-flux-estado-en-github.jpg)

"All checks have passed: 11 successful checks": cada Kustomization (apps, flux-system, image-automation, notifications, observability-configs, platform-configs, platform-controllers-base, platform-controllers, platform-data, platform-observability) reporta como estado del commit. A la derecha: paquetes en GHCR (store-api, store-web, store-worker) y el commit automático del bot de Flux.

### E04. OpenTofu crea el cluster y los 3 nodos quedan Ready

![E04](E04-tofu-apply-y-nodos.jpg)

Fin de tofu apply (7 recursos creados) y kubectl get nodes -o wide del 28/11: tres nodos control-plane,etcd en Ready con K3s v1.37.2+k3s1. k3s-laptop (CachyOS, kernel 7.3.6, Wi-Fi, 192.168.1.90); k3s-vm1 y k3s-vm2 (Ubuntu 26.04.1 LTS, kernel 7.0.0-44, cable, 192.168.1.201 y .202).

### E05. GitHub Actions: primeras ejecuciones

![E05](E05-actions-dependabot.jpg)

Ejecuciones de Dependabot (npm, docker, github_actions) junto con las del commit inicial de la migración (ci y release #1). Varias propuestas de Dependabot fallan en CI (sección 8).

### E06. GitHub Actions: workflows

![E06](E06-actions-workflows.jpg)

20 ejecuciones. Se ve el commit "Fix CI: eliminar kustomize preinstalado en runner" y las ejecuciones posteriores en verde.

### E07. Verificación automática del cluster (perf/checks-k8s.sh)

![E07](E07-checks-k8s.jpg)

RESULTADO: 20 correctas, 0 con falla. Comprueba pods repartidos entre nodos, API de punta a punta (IP virtual, Traefik, web, API) con HTTPS de cert-manager, Galera con 3 nodos, ProxySQL (escrituras en store-galera-0 y lecturas en 1 y 2), MongoDB con 3 miembros, Redis con Sentinel (cache miss y luego hit), RabbitMQ con 3 nodos (POST de reseña 202 y guardada en MongoDB en 1 s) y observabilidad.

### E08. Pods por nodo

![E08](E08-pods-por-nodo.jpg)

kubectl get pods -A -o wide: todos Running o Completed. Galera (un pod por nodo), MongoDB, Redis, RabbitMQ, la API, la web y el worker repartidos en k3s-laptop, k3s-vm1 y k3s-vm2.

### E09. Dashboard Tienda - Servicios (RED), tráfico normal

![E09](E09-grafana-red.jpg)

Peticiones por segundo, errores 5xx, latencia p50/p95/p99, disponibilidad (100 %), SLO p95 < 200 ms (actual 9.39 ms), presupuesto de error consumido 0 % y caché de catálogo. Es la hora previa a las pruebas de carga: el tráfico es de 1 a 2 peticiones por segundo.

### E10. Trazas distribuidas en Tempo

![E10](E10-tempo-trazas.jpg)

Explore con Tempo: trazas del servicio store-api (spans redis-SENTINEL, redis-connect, tcp.connect, GET) con su duración.

### E11. Logs en Loki

![E11](E11-loki-logs.jpg)

Logs de store-api en Grafana Explore. Se ven avisos "amqp not available yet, retrying ... 403 ACCESS_REFUSED" (hallazgo abierto, sección 8).

### E12. Dashboard Tienda - Nodos y pods

![E12](E12-grafana-nodos-pods.jpg)

CPU y memoria por nodo y por pod. Memoria de trabajo aproximada: k3s-laptop 7 GiB, k3s-vm1 4.5 a 4.8 GiB, k3s-vm2 3.7 GiB.

### E13. Reglas de alerta provisionadas

![E13](E13-alertas.jpg)

p95 de latencia > 200 ms, errores 5xx > 1 %, Galera con menos de 3 nodos, RabbitMQ con más de 100 mensajes en reviews.created, mensajes en la DLQ, reviews.created sin consumidores y quema rápida del presupuesto de errores del SLO 99.9 %.

### E14. Nagios externo: todo en orden (02:05)

![E14](E14-nagios-ok.jpg)

Nagios corre fuera del cluster (en la PC, localhost:8088) y vigila 14 servicios: la API de Kubernetes (puerto 6443) de los 3 nodos, la salud de la propia máquina, Grafana por HTTPS, salud de dependencias (/api/health), catálogo de la tienda y vencimiento del certificado. El único aviso (HTTP 401) es esperado: esa ruta de localhost pide autenticación.

### E15. Prueba de pérdida de un nodo: k3s-vm2 apagada (02:10)

![E15](E15-hyperv-vm2-apagada.jpg)

Administrador de Hyper-V en la PC: k3s-vm2 en estado "desactivada"; k3s-vm1 sigue ejecutándose. La VM se apagó de golpe (sin drenar).

### E16. Nagios detecta la caída (02:10)

![E16](E16-nagios-critico.jpg)

La API de Kubernetes de k3s-vm2 pasa a CRITICAL (Socket timeout, intento 2 de 2, confirmado a las 02:10:37). Los otros dos nodos y los cuatro chequeos de la tienda (Grafana, salud de dependencias, catálogo y certificado) siguen en OK: con un nodo caído la tienda sigue respondiendo. Resumen de Nagios: 12 OK, 1 aviso esperado, 1 CRITICAL.

### E17. k3s-vm2 encendida de nuevo (02:12)

![E17](E17-hyperv-vm2-encendida.jpg)

Hyper-V: k3s-vm2 ejecutándose (tiempo activo 00:00:07).

### E18. Nagios: de vuelta a la normalidad (02:13)

![E18](E18-nagios-recuperado.jpg)

La API de k3s-vm2 vuelve a OK (en OK desde las 02:11:55 aproximadamente). Resumen: 13 OK, 1 aviso esperado y ningún CRITICAL.

### E19. Dashboard Tienda - Datos y colas

![E19](E19-grafana-datos-colas.jpg)

Galera: tamaño del cluster 3, 3 nodos arriba, estado Synced, conexiones y consultas por segundo. RabbitMQ: mensajes listos, mensajes sin confirmar y consumidores por cola; DLQ de reseñas en 0.

### E20. RabbitMQ: cola reviews.dlq

![E20](E20-rabbitmq-dlq.jpg)

Consola de RabbitMQ 4.2.6: cola quorum con 3 miembros en línea (líder rabbitmq-server-0) y 1 mensaje en la DLQ, resultado de la prueba de mensaje inválido.

### E21. Workflow release: imágenes y SBOM

![E21](E21-release-sbom.jpg)

Publicación de store-api, store-web y store-worker en GHCR y artefactos generados: SBOM SPDX de cada imagen y los registros de construcción (dockerbuild).

### E22. Pull requests de Dependabot

![E22](E22-prs-dependabot.jpg)

7 abiertos (amqplib, redis, grupo de acciones, grupo npm menores y grupo de imágenes base). Solo el de acciones pasa CI.

### E23. Prueba de carga de 10 minutos (Grafana)

![E23](E23-grafana-carga.jpg)

Mismo dashboard durante la prueba (03:07 a 03:17 del 30/11): la API sostiene entre 2.0 y 2.4 mil peticiones por segundo; p95 entre 24 y 37 ms y p99 entre 50 y 74 ms; SLO p95 actual 23.8 ms y caché de catálogo en 100 % de aciertos. Los paneles de errores 5xx y de presupuesto de error aparecen en No data (no hubo respuestas 5xx que graficar; la evidencia de cero errores es la tabla de ApacheBench, E24).

### E24. Rampa de concurrencia con ApacheBench (perf/run-ab-ramp.sh)

![E24](E24-ab-rampa.jpg)

Job dentro del cluster: 20 000 peticiones en total, 0 fallidas y 0 respuestas fuera de 2xx. Tabla en la sección 6.

### E25. Respaldo de MongoDB y RabbitMQ; borrado para la prueba de restauración (04:45)

![E25](E25-respaldo.jpg)

Job mongo-backup completado (archivos store_reviews-*.gz en el volumen de respaldos), exportación de las definiciones de RabbitMQ a perf/results/rabbitmq-definitions.json y borrado del producto ST-012 en MariaDB (el conteo baja a 11). La captura termina ahí: no muestra la restauración que debe devolver el conteo a 12. Los avisos de Pod Security son del Job de respaldo, que no declara el contexto de seguridad restricted (sección Problemas).

