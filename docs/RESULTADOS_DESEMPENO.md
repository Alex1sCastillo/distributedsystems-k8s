# Resultados de las pruebas de desempeño y resiliencia: Compose contra Kubernetes

La columna Compose viene del reporte de la práctica anterior (`docs/REPORTE_PRUEBAS.md`, 24 y 25 de octubre de 2026, una
PC Ryzen 5 5600X con Docker Desktop). La columna K3s viene de las corridas del 30 de noviembre de 2026 en el cluster de 3 nodos
(la PC y la laptop). Cambian el hardware y la red: un host contra tres nodos conectados por red local, uno de ellos por Wi-Fi. Los
perfiles de k6 tienen los mismos nombres y usuarios virtuales, pero la comparación debe leerse como orden de magnitud.
Las salidas completas están en [evidencias/resultados/](evidencias/resultados/).

## Rendimiento

| Prueba | Compose | K3s (3 nodos) |
|---|---|---|
| Smoke (2 usuarios) | 968.58 req/s, p95 3 ms, 0 errores | 201.07 req/s, p95 13.6 ms, 0 fallidas de 6,034 |
| Carga (50 usuarios, 10 min) | 1,288.17 req/s, 0 errores de 771,858 | 2,127.57 req/s, p95 55.24 ms, 271 fallidas de 1,276,938 (0.02 %) |
| Estrés (hasta 400 usuarios) | 2,249 a 2,961 req/s; p95 7 a 234 ms | 2,514.57 req/s, p95 221.95 ms, 57 fallidas de 829,820 (0.007 %) |
| Pico (5 a 300 usuarios) | p95 810 ms, 0 errores | 1,663.66 req/s, p95 212.16 ms, 0 fallidas de 149,743 |
| Resistencia (30 usuarios, 20 min) | 1,538.48 req/s, 10.03 % de respuestas 502 | 1,803.77 req/s, p95 32.23 ms, 133 fallidas de 2,164,740 (0.006 %) |
| Caché | sin caché 5.0 ms, con caché 4.0 ms | 1 usuario: media 5.84 ms, p95 9.54 ms, 0 fallidas; 100 % de aciertos bajo carga (E23) |

### Detalle de k6 en K3s

| Perfil | Usuarios virtuales | Duración aprox. | Peticiones | Req/s | p95 (ms) | p99 (ms) | Fallidas | Umbral p95 < 200 ms |
|---|---|---|---|---|---|---|---|---|
| smoke | 2 | 30 s | 6,034 | 201.07 | 13.60 | 44.97 | 0 (0.00 %) | Cumple |
| load | 50 | 10 min | 1,276,938 | 2,127.57 | 55.24 | 118.77 | 271 (0.02 %) | Cumple |
| stress | hasta 400 | 5.5 min | 829,820 | 2,514.57 | 221.95 | 464.31 | 57 (0.007 %) | No cumple |
| spike | 5 a 300 | 90 s | 149,743 | 1,663.66 | 212.16 | 349.58 | 0 (0.00 %) | No cumple |
| soak | 30 | 20 min | 2,164,740 | 1,803.77 | 32.23 | 76.44 | 133 (0.006 %) | Cumple |
| cache | 1 | 1 min | 177 | 2.94 | 9.54 | 11.33 | 0 (0.00 %) | Cumple |

- Carga: 271 peticiones fallidas (0.02 %) y la más lenta llegó al máximo de 30 s. Cumple el umbral de menos de 1 % de fallas; la causa no se investigó.
- Estrés y pico: el p95 (222 y 212 ms) supera el umbral de 200 ms que se fijó para todos los perfiles. Las fallas fueron 57 de 829,820 en estrés y ninguna en pico.
- Smoke: 201 req/s con p95 de 13.6 ms, contra 968 req/s y 3 ms en Compose. Probablemente se debe a que cada petición pasa ahora por MetalLB, Traefik y la red entre nodos; no se midió por separado.
- Las medidas de k6 incluyen la red. Grafana (E23) mide dentro de la API: p95 de 24 a 37 ms durante la carga de 10 minutos.

### Prueba de carga en Grafana (E23)

Dashboard "Tienda - Servicios (RED)", del 30/11/2026 entre las 03:07 y las 03:17: de 2.0 a 2.4 mil peticiones por segundo; p50 por debajo de 5 ms; p95 entre 24 y 37 ms;
p99 entre 50 y 74 ms; caché de catálogo con 100 % de aciertos. Los paneles de errores 5xx aparecen en No data porque no se registraron respuestas 5xx.

### Rampa de concurrencia con ApacheBench (`perf/run-ab-ramp.sh`, E24)

| Concurrencia | Peticiones | Fallidas | No 2xx | Req/s | p50 (ms) | p95 (ms) | p99 (ms) |
|---|---|---|---|---|---|---|---|
| 10 | 2,000 | 0 | 0 | 452.97 | 15 | 76 | 139 |
| 25 | 2,000 | 0 | 0 | 1,273.41 | 18 | 32 | 39 |
| 50 | 2,000 | 0 | 0 | 1,552.10 | 21 | 43 | 71 |
| 100 | 2,000 | 0 | 0 | 2,229.26 | 36 | 74 | 106 |
| 200 | 4,000 | 0 | 0 | 2,261.49 | 62 | 146 | 211 |
| 400 | 8,000 | 0 | 0 | 2,676.36 | 123 | 213 | 278 |

Total: 20,000 peticiones, 0 fallidas y 0 respuestas fuera de 2xx. Los tiempos están en milisegundos. A 400 conexiones concurrentes
el p95 es 213 ms, cercano al límite del SLO de 200 ms; a 100 concurrentes o menos se mantiene por debajo de 80 ms.

## Resiliencia

### Fallas provocadas con `perf/resilience.sh` y una sonda continua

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

La latencia de las sondas de Redis, RabbitMQ, workers, drain y pérdida de nodo es de unos 0.3 s en la mediana, contra 0.01 s en las otras. El resumen no dice por qué y no se investigó, así que no se comparan entre sí.

### Pérdida de un nodo completo con Nagios (E15 a E18)

| Hora | Qué pasó | Evidencia |
|---|---|---|
| 02:05 | Nagios con todo en orden (13 OK y un aviso HTTP 401 esperado) | E14 |
| hasta 02:10 | k3s-vm2 apagada de golpe desde Hyper-V, sin drenar. Nagios registró el primer fallo de la API de k3s-vm2 a las 02:09:35 aproximadamente | E15 |
| 02:10 | Nagios confirma CRITICAL (Socket timeout, intento 2 de 2, 02:10:37). Los otros nodos y los chequeos de la tienda siguen en OK | E16 |
| 02:12 | k3s-vm2 encendida de nuevo (tiempo activo de 7 segundos en la captura) | E17 |
| 02:12 a 02:13 | Nagios vuelve a mostrar la API de k3s-vm2 en OK (desde las 02:11:55 aproximadamente) y sin ningún CRITICAL | E18 |

Las horas salen de las capturas y de la columna "Duration" de Nagios (02:09:35 primer fallo, 02:10:37 CRITICAL confirmado, 02:11:55 de vuelta en OK).
La hora exacta del apagado no se anotó con segundos. En esta prueba manual no estaba corriendo la sonda; la medición con sonda es la fila `node-loss` de la tabla anterior.

| Medida | Compose (Nagios) | K3s (Nagios externo) |
|---|---|---|
| Detección (MTTD) | 8 min 54 s | Del orden de 1 minuto o menos (no se anotó la hora exacta del apagado): primer fallo a las 02:09:35 y CRITICAL confirmado (2 de 2 intentos) a las 02:10:37 |
| Recuperación visible (MTTR) | 7 min 36 s | Unos 2 a 3 minutos desde el apagado hasta Nagios en OK; casi todo es el tiempo que tardó la persona en encender la VM |
| Servicio de la tienda durante la falla | No aplica (un solo host) | Catálogo, HTTPS, salud de dependencias y Grafana en OK en todo momento (E16) |

## Respaldo y restauración (E25)

- MongoDB: el Job `mongo-backup` terminó y dejó archivos `store_reviews-*.gz`.
- RabbitMQ: las definiciones se exportaron a `perf/results/rabbitmq-definitions.json`.
- MariaDB: se borró el producto ST-012 (el conteo bajó de 12 a 11). Falta la captura de la restauración con
  `ops/backup/mariadb-restore.yaml`, que debe devolver el conteo a 12.
