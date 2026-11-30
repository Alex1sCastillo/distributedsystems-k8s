# Resultados de las pruebas de desempeño y resiliencia: Compose contra Kubernetes

La columna Compose viene del reporte de la práctica anterior (`docs/REPORTE_PRUEBAS.md`, 24 y 25 de octubre de 2026, una
PC Ryzen 5 5600X con Docker Desktop). La columna K3s viene de las capturas de esta entrega (E23 y E24, 30 de noviembre de 2026,
cluster de 3 nodos en la PC y la laptop). **No son directamente comparables**: cambian el hardware (un host contra tres
nodos conectados por red local, uno de ellos por Wi-Fi), las herramientas (k6 contra Grafana y ApacheBench) y los
perfiles de usuarios. Sirven para ver el orden de magnitud.

## Rendimiento

| Prueba | Compose | K3s (3 nodos) |
|---|---|---|
| Smoke (2 usuarios) | 968.58 req/s, p95 3 ms, 0 errores | Sin resultado registrado |
| Carga (50 usuarios, 10 min) | 1,288.17 req/s, 0 errores de 771,858 | 2.0 a 2.4 mil req/s sostenidos; p95 24 a 37 ms; p99 50 a 74 ms (Grafana, E23) |
| Estrés (rampa de concurrencia) | 2,249 a 2,961 req/s; p95 7 a 234 ms | ApacheBench 10 a 400 concurrentes: 453 a 2,676 req/s; p95 32 a 213 ms; 0 fallidas de 20,000 (E24) |
| Pico (5 a 300 usuarios) | p95 810 ms, 0 errores | Sin resultado registrado |
| Resistencia (30 usuarios, 20 min) | 1,538.48 req/s, 10.03 % de respuestas 502 | Sin resultado registrado |
| Efecto de caché | sin caché 5.0 ms, con caché 4.0 ms | Tasa de aciertos de caché de catálogo en 100 % bajo carga (E23) |

"Sin resultado registrado" significa que esta entrega no incluye la salida de esa prueba.

### Prueba de carga de 10 minutos (E23)

Dashboard "Tienda - Servicios (RED)" en Grafana, del 30/11/2026 entre las 03:07 y las 03:17:

- Peticiones por segundo de la API: de 2.0 a 2.4 mil sostenidas.
- Latencia: p50 por debajo de 5 ms; p95 entre 24 y 37 ms; p99 entre 50 y 74 ms. El SLO es p95 menor a 200 ms.
- Caché de catálogo: 100 % de aciertos.
- Los paneles de errores 5xx aparecen en No data porque no se registraron respuestas 5xx; la evidencia de cero errores es la tabla siguiente.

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

### Pérdida de un nodo completo (E15 a E18)

| Hora | Qué pasó | Evidencia |
|---|---|---|
| 02:05 | Nagios con todo en orden (13 OK y un aviso HTTP 401 esperado) | E14 |
| hasta 02:10 | k3s-vm2 apagada de golpe desde Hyper-V, sin drenar. Nagios registró el primer fallo de la API de k3s-vm2 a las 02:09:35 aproximadamente | E15 |
| 02:10 | Nagios confirma CRITICAL (Socket timeout, intento 2 de 2, 02:10:37). Los otros nodos y los chequeos de la tienda siguen en OK | E16 |
| 02:12 | k3s-vm2 encendida de nuevo (tiempo activo de 7 segundos en la captura) | E17 |
| 02:12 a 02:13 | Nagios vuelve a mostrar la API de k3s-vm2 en OK (desde las 02:11:55 aproximadamente) y sin ningún CRITICAL | E18 |

Las horas salen de las capturas y de la columna "Duration" de Nagios; tienen precisión de segundos solo en lo que Nagios registra
(02:09:35 primer fallo, 02:10:37 CRITICAL confirmado, 02:11:55 de vuelta en OK). La hora exacta del apagado no se anotó con segundos.

| Medida | Compose (Nagios) | K3s (Nagios externo) |
|---|---|---|
| Detección (MTTD) | 8 min 54 s | Del orden de 1 minuto o menos (no se anotó la hora exacta del apagado): primer fallo a las 02:09:35 y CRITICAL confirmado (2 de 2 intentos) a las 02:10:37 |
| Recuperación visible (MTTR) | 7 min 36 s | Unos 2 a 3 minutos desde el apagado hasta Nagios en OK; casi todo es el tiempo que tardó la persona en encender la VM |
| Servicio de la tienda durante la falla | No aplica (un solo host) | Catálogo, HTTPS, salud de dependencias y Grafana en OK en todo momento (E16) |

Límite de la medición: durante la falla no se corrió la sonda `perf/probe.sh`, así que no hay conteo de peticiones perdidas; solo
se sabe que los chequeos de Nagios de la tienda siguieron en OK.

### Otras fallas

No hay resultados en esta entrega de la falla de pods (web, API, Traefik), del escritor de Galera, del primario de MongoDB, de
Redis, de un nodo de RabbitMQ, de los workers detenidos ni del drain de un nodo. Chaos Mesh está suspendido por memoria.

## Respaldo y restauración (E25)

- MongoDB: el Job `mongo-backup` terminó y dejó archivos `store_reviews-*.gz`.
- RabbitMQ: las definiciones se exportaron a `perf/results/rabbitmq-definitions.json`.
- MariaDB: se borró el producto ST-012 (el conteo bajó de 12 a 11). Falta la captura de la restauración con
  `ops/backup/mariadb-restore.yaml`, que debe devolver el conteo a 12.
