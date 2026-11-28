# Resultados de las pruebas de desempeno: Compose vs Kubernetes

La columna Compose viene del reporte de la practica anterior (`docs/REPORTE_PRUEBAS.md`, 24-25 de octubre de 2026,
una PC Ryzen 5 5600X con Docker Desktop). La columna K3s se llena con las salidas de `perf/` (guia, fase 8).
Cada prueba se corre una vez salvo que se indique; anota fecha, hora y el archivo de `perf/results/`.

## Rendimiento

| Prueba | Compose | K3s (3 nodos) | Archivo |
|---|---|---|---|
| Smoke (2 usuarios) | 968.58 req/s, p95 3 ms, 0 errores | | |
| Carga (50 usuarios, 10 min) | 1,288.17 req/s, 0 errores de 771,858 | | |
| Estres (rampa 10 a 400) | 2,249 a 2,961 req/s; p95 7 a 234 ms | | |
| Pico (5 a 300 usuarios) | p95 810 ms, 0 errores | | |
| Resistencia (30 usuarios, 20 min) | 1,538.48 req/s, **10.03 % de 502** | | |
| Efecto de cache | sin cache 5.0 ms, con cache 4.0 ms | | |

## Resiliencia (sonda `perf/probe.sh`, ~1 peticion/s)

| Falla | Compose | K3s | Archivo |
|---|---|---|---|
| Cae 1 pod/contenedor web | 0 a 3 peticiones perdidas | | |
| Cae 1 pod/contenedor de API | 0 a 3 peticiones perdidas | | |
| Cae el balanceador / Traefik | ~1 s (stop); 27-30 s (pause) | | |
| Cae el escritor de Galera | ~4 s | | |
| Cae el primario de MongoDB | servicio sigue | | |
| Cae Redis (maestro) | **~32 s sin respuesta** | | |
| Cae 1 nodo RabbitMQ | (no existia) | | |
| Workers detenidos 60 s | (no existia) | | |
| Drain de un nodo | (no existia) | | |
| Perdida de un nodo completo | no posible (un solo host) | | |

## Observabilidad

| Medida | Compose (Nagios) | K3s (Grafana + Nagios externo) |
|---|---|---|
| Tiempo de deteccion (MTTD) | 8 min 54 s | |
| Tiempo de recuperacion visible (MTTR) | 7 min 36 s | |
